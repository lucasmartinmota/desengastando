import 'package:desengastando/core/date/year_month.dart';
import 'package:desengastando/data/database/app_database.dart';
import 'package:desengastando/data/database/tables.dart';
import 'package:desengastando/features/investments/domain/investment_flow.dart';
import 'package:desengastando/features/transactions/domain/installments.dart';
import 'package:desengastando/features/transactions/domain/paid_status.dart';
import 'package:desengastando/features/transactions/domain/transaction_models.dart';
import 'package:desengastando/features/transactions/domain/transaction_type.dart';
import 'package:drift/drift.dart';

part 'transactions_dao.g.dart';

@DriftAccessor(
  tables: [Transactions, Categories, InstallmentPlans, Investments],
)
class TransactionsDao extends DatabaseAccessor<AppDatabase>
    with _$TransactionsDaoMixin {
  TransactionsDao(super.attachedDatabase);

  Expression<bool> _inMonth(YearMonth month) =>
      transactions.date.isBiggerOrEqualValue(month.start) &
      transactions.date.isSmallerThanValue(month.end);

  /// Transações com categoria, total de parcelas e investimento, filtradas por [where].
  JoinedSelectStatement<HasResultSet, dynamic> _withCategory(
    Expression<bool> where, {
    required OrderingMode order,
  }) =>
      select(transactions).join([
          innerJoin(
            categories,
            categories.id.equalsExp(transactions.categoryId),
          ),
          leftOuterJoin(
            installmentPlans,
            installmentPlans.id.equalsExp(transactions.installmentPlanId),
          ),
          leftOuterJoin(
            investments,
            investments.id.equalsExp(transactions.investmentId),
          ),
        ])
        ..where(where)
        ..orderBy([
          OrderingTerm(expression: transactions.date, mode: order),
          OrderingTerm(expression: transactions.id, mode: order),
        ]);

  List<TransactionWithCategory> _readWithCategory(List<TypedResult> rows) => [
    for (final row in rows)
      TransactionWithCategory(
        transaction: row.readTable(transactions),
        category: row.readTable(categories),
        installmentCount: row.readTableOrNull(installmentPlans)?.count,
        investmentName: row.readTableOrNull(investments)?.name,
      ),
  ];

  /// Lançamentos do mês, do mais recente para o mais antigo.
  Stream<List<TransactionWithCategory>> watchByMonth(YearMonth month) =>
      _withCategory(
        _inMonth(month),
        order: OrderingMode.desc,
      ).watch().map(_readWithCategory);

  /// Despesas não pagas com vencimento antes de hoje, de qualquer mês, da
  /// mais antiga para a mais recente. "Hoje" é fixado ao assinar: quem
  /// observa assina de novo quando o app volta para a frente.
  Stream<List<TransactionWithCategory>> watchOverdue({DateTime? now}) =>
      _withCategory(
        categories.type.equalsValue(TransactionType.expense) &
            transactions.paidAt.isNull() &
            transactions.date.isSmallerThanValue(
              (now ?? DateTime.now()).dateOnly,
            ),
        order: OrderingMode.asc,
      ).watch().map(_readWithCategory);

  /// Lançamentos com data em [[start], [end]) (fim exclusivo), do mais
  /// antigo para o mais recente, na ordem de um extrato.
  Future<List<TransactionWithCategory>> getInPeriod(
    DateTime start,
    DateTime end,
  ) => _withCategory(
    transactions.date.isBiggerOrEqualValue(start) &
        transactions.date.isSmallerThanValue(end),
    order: OrderingMode.asc,
  ).get().then(_readWithCategory);

  /// Totais do mês: receitas (todas e as já chegadas) e despesas (todas e
  /// as pagas). "Chegada" é avaliada em [now] (padrão: agora, a cada
  /// emissão).
  Stream<MonthSummary> watchMonthSummary(YearMonth month, {DateTime? now}) {
    final query =
        selectOnly(transactions).join([
            innerJoin(
              categories,
              categories.id.equalsExp(transactions.categoryId),
              useColumns: false,
            ),
          ])
          ..addColumns([
            categories.type,
            transactions.date,
            transactions.amountCents,
            transactions.paidAt,
            transactions.investmentFlow,
          ])
          ..where(_inMonth(month));

    return query.watch().map((rows) {
      final endOfToday = PaidStatus.endOfToday(now: now);
      var income = 0;
      var received = 0;
      var expense = 0;
      var paid = 0;
      var deposit = 0;
      var effectiveDeposit = 0;
      var withdrawal = 0;
      var effectiveWithdrawal = 0;
      for (final row in rows) {
        final cents = row.read(transactions.amountCents)!;
        final effective = row.read(transactions.paidAt) != null;
        switch (row.readWithConverter(categories.type)) {
          case TransactionType.income:
            income += cents;
            if (row.read(transactions.date)!.isBefore(endOfToday)) {
              received += cents;
            }
          case TransactionType.expense:
            expense += cents;
            if (effective) paid += cents;
          case TransactionType.investment:
            if (row.readWithConverter(transactions.investmentFlow) ==
                InvestmentFlow.withdrawal) {
              withdrawal += cents;
              if (effective) effectiveWithdrawal += cents;
            } else {
              deposit += cents;
              if (effective) effectiveDeposit += cents;
            }
          case null:
            break;
        }
      }
      return MonthSummary(
        incomeCents: income,
        expenseCents: expense,
        receivedIncomeCents: received,
        paidExpenseCents: paid,
        depositCents: deposit,
        withdrawalCents: withdrawal,
        effectiveDepositCents: effectiveDeposit,
        effectiveWithdrawalCents: effectiveWithdrawal,
      );
    });
  }

  /// Gastos do mês agrupados por categoria, do maior para o menor.
  Stream<List<CategoryTotal>> watchExpensesByCategory(YearMonth month) {
    final total = transactions.amountCents.sum();
    final query =
        select(categories).join([
            innerJoin(
              transactions,
              transactions.categoryId.equalsExp(categories.id),
              useColumns: false,
            ),
          ])
          ..addColumns([total])
          ..where(
            categories.type.equalsValue(TransactionType.expense) &
                _inMonth(month),
          )
          ..groupBy([categories.id])
          ..orderBy([OrderingTerm.desc(total)]);

    return query.watch().map(
      (rows) => [
        for (final row in rows)
          CategoryTotal(
            category: row.readTable(categories),
            totalCents: row.read(total) ?? 0,
          ),
      ],
    );
  }

  /// Despesas por mês nos [months] meses terminando em [last] (inclusive),
  /// do mais antigo ao mais recente, com zero nos meses sem gastos.
  ///
  /// O agrupamento é feito em Dart, com a data local: o `strftime` do SQLite
  /// trabalha em UTC e jogaria gastos da meia-noite para o mês errado em
  /// fusos positivos.
  Stream<List<MonthTotal>> watchMonthlyExpenses({
    required YearMonth last,
    int months = 6,
  }) {
    final range = [
      for (var m = last, i = 0; i < months; m = m.previous, i++) m,
    ].reversed.toList();

    final query =
        selectOnly(transactions).join([
            innerJoin(
              categories,
              categories.id.equalsExp(transactions.categoryId),
              useColumns: false,
            ),
          ])
          ..addColumns([transactions.date, transactions.amountCents])
          ..where(
            categories.type.equalsValue(TransactionType.expense) &
                transactions.date.isBiggerOrEqualValue(range.first.start) &
                transactions.date.isSmallerThanValue(last.end),
          );

    return query.watch().map((rows) {
      final totals = {for (final m in range) m: 0};
      for (final row in rows) {
        final month = YearMonth.fromDate(row.read(transactions.date)!);
        totals.update(
          month,
          (sum) => sum + row.read(transactions.amountCents)!,
          ifAbsent: () => 0,
        );
      }
      return [
        for (final m in range) MonthTotal(month: m, totalCents: totals[m]!),
      ];
    });
  }

  Future<int> addTransaction(TransactionsCompanion entry) =>
      into(transactions).insert(entry);

  Future<bool> updateTransaction(Transaction transaction) =>
      update(transactions).replace(transaction);

  /// Reinsere um lançamento excluído com o mesmo id (para o "Desfazer").
  Future<int> restoreTransaction(Transaction transaction) =>
      into(transactions).insert(transaction);

  /// Compra parcelada: cria as [count] parcelas de uma vez, uma por mês a
  /// partir da data de [first], dividindo [totalCents] entre elas.
  /// Devolve o id do parcelamento.
  Future<int> addInstallments(
    TransactionsCompanion first, {
    required int count,
    required int totalCents,
  }) => transaction(() async {
    final planId = await into(installmentPlans).insert(
      InstallmentPlansCompanion.insert(count: count, totalCents: totalCents),
    );
    final amounts = Installments.split(totalCents, count);
    final dates = Installments.dates(first.date.value, count);
    await batch((b) {
      b.insertAll(transactions, [
        for (var i = 0; i < count; i++)
          first.copyWith(
            amountCents: Value(amounts[i]),
            date: Value(dates[i]),
            installmentPlanId: Value(planId),
            installmentNumber: Value(i + 1),
            // Só a 1ª pode nascer paga; as seguintes vencem nos próximos
            // meses.
            paidAt: i == 0 ? first.paidAt : const Value(null),
          ),
      ]);
    });
    return planId;
  });

  Future<InstallmentPlan?> getInstallmentPlan(int id) => (select(
    installmentPlans,
  )..where((p) => p.id.equals(id))).getSingleOrNull();

  /// Apaga a parcela [fromNumber] e as seguintes do parcelamento (ex.:
  /// compra devolvida ou quitada antes). Se não sobrar nenhuma, o
  /// parcelamento também é removido.
  Future<int> deleteInstallmentsFrom(int planId, int fromNumber) =>
      transaction(() async {
        final removed =
            await (delete(transactions)..where(
                  (t) =>
                      t.installmentPlanId.equals(planId) &
                      t.installmentNumber.isBiggerOrEqualValue(fromNumber),
                ))
                .go();
        final left =
            await (select(transactions)
                  ..where((t) => t.installmentPlanId.equals(planId))
                  ..limit(1))
                .get();
        if (left.isEmpty) {
          await (delete(
            installmentPlans,
          )..where((p) => p.id.equals(planId))).go();
        }
        return removed;
      });

  /// Marca a despesa como paga em [paidAt], ou como não paga (`null`).
  Future<int> setPaid(int id, DateTime? paidAt) =>
      (update(transactions)..where((t) => t.id.equals(id))).write(
        TransactionsCompanion(paidAt: Value(paidAt)),
      );

  Future<int> deleteTransaction(int id) =>
      (delete(transactions)..where((t) => t.id.equals(id))).go();
}
