import 'package:desengastando/core/date/year_month.dart';
import 'package:desengastando/data/database/app_database.dart';
import 'package:desengastando/data/database/tables.dart';
import 'package:desengastando/features/investments/domain/investment_flow.dart';
import 'package:desengastando/features/investments/domain/investment_position.dart';
import 'package:desengastando/features/transactions/domain/paid_status.dart';
import 'package:drift/drift.dart';

part 'investments_dao.g.dart';

/// Investimentos. Os aportes e resgates são lançamentos comuns
/// (`transactions`) ligados por `investmentId`, para entrarem no mês.
@DriftAccessor(tables: [Investments, Categories, Transactions, Recurrences])
class InvestmentsDao extends DatabaseAccessor<AppDatabase>
    with _$InvestmentsDaoMixin {
  InvestmentsDao(super.attachedDatabase);

  /// Todos, com a categoria: na ordem das categorias e depois pelo nome.
  Stream<List<InvestmentWithCategory>> watchAll() {
    final query =
        select(investments).join([
          innerJoin(
            categories,
            categories.id.equalsExp(investments.categoryId),
          ),
        ])..orderBy([
          OrderingTerm.asc(categories.sortOrder),
          OrderingTerm.asc(categories.id),
          OrderingTerm.asc(investments.name),
        ]);
    return query.watch().map(
      (rows) => [
        for (final row in rows)
          InvestmentWithCategory(
            investment: row.readTable(investments),
            category: row.readTable(categories),
          ),
      ],
    );
  }

  Future<Investment> getInvestment(int id) =>
      (select(investments)..where((i) => i.id.equals(id))).getSingle();

  /// Aportes e resgates de todos os investimentos, do mais recente para o
  /// mais antigo.
  Stream<List<Transaction>> watchMovements() =>
      (select(transactions)
            ..where((t) => t.investmentId.isNotNull())
            ..orderBy([
              (t) => OrderingTerm.desc(t.date),
              (t) => OrderingTerm.desc(t.id),
            ]))
          .watch();

  /// Cria o investimento. Com [initialCents], já registra o primeiro
  /// aporte, efetivado, em [initialDate] (padrão: hoje).
  Future<int> createInvestment(
    InvestmentsCompanion entry, {
    int initialCents = 0,
    DateTime? initialDate,
  }) => transaction(() async {
    final id = await into(investments).insert(entry);
    if (initialCents > 0) {
      final date = (initialDate ?? DateTime.now()).dateOnly;
      await into(transactions).insert(
        TransactionsCompanion.insert(
          amountCents: initialCents,
          date: date,
          categoryId: entry.categoryId.value,
          paidAt: Value(PaidStatus.paidAtFor(date)),
          investmentId: Value(id),
          investmentFlow: const Value(InvestmentFlow.deposit),
        ),
      );
    }
    return id;
  });

  /// Grava as mudanças. Os movimentos e os aportes fixos acompanham a
  /// categoria do investimento.
  Future<void> updateInvestment(Investment investment) => transaction(
    () async {
      await update(investments).replace(investment);
      await (update(
        transactions,
      )..where((t) => t.investmentId.equals(investment.id))).write(
        TransactionsCompanion(categoryId: Value(investment.categoryId)),
      );
      await (update(
        recurrences,
      )..where((r) => r.investmentId.equals(investment.id))).write(
        RecurrencesCompanion(categoryId: Value(investment.categoryId)),
      );
    },
  );

  /// Valor atual informado à mão (tipo "Outros").
  Future<void> setManualValue(int id, int cents, {DateTime? now}) =>
      (update(investments)..where((i) => i.id.equals(id))).write(
        InvestmentsCompanion(
          manualValueCents: Value(cents),
          manualValueAt: Value(now ?? DateTime.now()),
        ),
      );

  /// Encerra ou reativa. Encerrar pausa os aportes fixos dele, que senão
  /// continuariam sendo lançados.
  Future<void> setArchived(int id, {required bool archived}) =>
      transaction(() async {
        await (update(investments)..where((i) => i.id.equals(id))).write(
          InvestmentsCompanion(archived: Value(archived)),
        );
        if (!archived) return;
        final fixed =
            await (select(recurrences)..where(
                  (r) => r.investmentId.equals(id) & r.active.equals(true),
                ))
                .get();
        for (final r in fixed) {
          await attachedDatabase.recurrencesDao.setActive(r.id, active: false);
        }
      });

  /// Apaga o investimento com todos os aportes, resgates e fixos dele
  /// (cascata no banco).
  Future<void> deleteInvestment(int id) =>
      (delete(investments)..where((i) => i.id.equals(id))).go();
}
