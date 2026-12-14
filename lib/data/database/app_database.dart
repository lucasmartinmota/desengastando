import 'package:desengastando/data/database/default_categories.dart';
import 'package:desengastando/data/database/tables.dart';
import 'package:desengastando/features/budgets/data/budgets_dao.dart';
import 'package:desengastando/features/categories/data/categories_dao.dart';
import 'package:desengastando/features/recurrences/data/recurrences_dao.dart';
import 'package:desengastando/features/transactions/data/transactions_dao.dart';
import 'package:desengastando/features/transactions/domain/paid_status.dart';
import 'package:desengastando/features/transactions/domain/payment_method.dart';
import 'package:desengastando/features/transactions/domain/transaction_type.dart';
import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:path_provider/path_provider.dart';

export 'package:drift/drift.dart' show Value;

part 'app_database.g.dart';

@DriftDatabase(
  tables: [Categories, Transactions, Budgets, Recurrences, InstallmentPlans],
  daos: [CategoriesDao, TransactionsDao, BudgetsDao, RecurrencesDao],
)
class AppDatabase extends _$AppDatabase {
  /// Sem [executor], abre o arquivo SQLite do app. Testes passam um banco
  /// em memória.
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _open());

  static QueryExecutor _open() => driftDatabase(
    name: 'desengastando',
    // Fora de Documents para não aparecer no app Arquivos do iOS.
    native: const DriftNativeOptions(
      databaseDirectory: getApplicationSupportDirectory,
    ),
  );

  /// v2: lançamentos fixos (tabela `recurrences` e
  /// `transactions.recurrence_id`).
  /// v3: compras parceladas (tabela `installment_plans`,
  /// `transactions.installment_plan_id` e `installment_number`).
  /// v4: despesas pagas ou não (`transactions.paid_at`).
  @override
  int get schemaVersion => 4;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await batch((b) => b.insertAll(categories, defaultCategories));
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.createTable(recurrences);
        await m.addColumn(transactions, transactions.recurrenceId);
      }
      if (from < 3) {
        await m.createTable(installmentPlans);
        await m.addColumn(transactions, transactions.installmentPlanId);
        await m.addColumn(transactions, transactions.installmentNumber);
      }
      if (from < 4) {
        await m.addColumn(transactions, transactions.paidAt);
        // Até a v3 toda despesa já abatia do saldo: as de hoje para trás
        // ficam pagas (na própria data) e só as futuras, não pagas.
        final expenseIds = selectOnly(categories)
          ..addColumns([categories.id])
          ..where(categories.type.equalsValue(TransactionType.expense));
        await (update(transactions)..where(
              (t) =>
                  t.categoryId.isInQuery(expenseIds) &
                  t.date.isSmallerThanValue(PaidStatus.endOfToday()),
            ))
            .write(TransactionsCompanion.custom(paidAt: transactions.date));
      }
    },
    beforeOpen: (details) async {
      // SQLite vem com chaves estrangeiras desligadas por padrão.
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );
}
