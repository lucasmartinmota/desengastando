import 'package:desengastando/core/date/year_month.dart';
import 'package:desengastando/data/database/app_database.dart';
import 'package:desengastando/features/investments/domain/investment_flow.dart';
import 'package:desengastando/features/investments/domain/investment_kind.dart';
import 'package:desengastando/features/transactions/domain/transaction_type.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late List<TransactionCategory> categories;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    categories = await db.categoriesDao
        .watchCategories(type: TransactionType.investment)
        .first;
  });
  tearDown(() => db.close());

  Future<int> create({int initialCents = 0, DateTime? date}) =>
      db.investmentsDao.createInvestment(
        InvestmentsCompanion.insert(
          name: 'Caixinha',
          categoryId: categories.first.id,
          kind: InvestmentKind.cdi,
          rateHundredths: const Value(10000),
        ),
        initialCents: initialCents,
        initialDate: date,
      );

  Future<int> addFixed(int id, DateTime now) => db.recurrencesDao.addRepeating(
    TransactionsCompanion.insert(
      amountCents: 20000,
      date: now,
      categoryId: categories.first.id,
      paidAt: Value(now),
      investmentId: Value(id),
      investmentFlow: const Value(InvestmentFlow.deposit),
    ),
    now: now,
  );

  test('valor inicial vira aporte efetivado e sai do saldo do mês', () async {
    final date = DateTime(2026, 12);
    await create(initialCents: 100000, date: date);
    final [movement] = await db.investmentsDao.watchMovements().first;
    expect(movement.paidAt, date);
    expect(movement.investmentFlow, InvestmentFlow.deposit);
    final summary = await db.transactionsDao
        .watchMonthSummary(const YearMonth(2026, 12))
        .first;
    expect(summary.currentBalanceCents, -100000);
    final [item] = await db.transactionsDao
        .watchByMonth(const YearMonth(2026, 12))
        .first;
    expect(item.title, 'Caixinha');
  });

  test('aporte fixo gera os próximos meses no mesmo investimento', () async {
    final id = await create();
    final now = DateTime(2026, 12, 14);
    await addFixed(id, now);
    final movements = await db.investmentsDao.watchMovements().first;
    expect(movements.length, greaterThan(10));
    expect(movements.every((t) => t.investmentId == id), isTrue);
    expect(
      movements.every((t) => t.investmentFlow == InvestmentFlow.deposit),
      isTrue,
    );
    // Só o primeiro nasce efetivado.
    expect(movements.where((t) => t.paidAt != null), hasLength(1));
  });

  test('trocar a categoria leva os movimentos e os fixos juntos', () async {
    final id = await create();
    await addFixed(id, DateTime(2026, 12, 14));
    final investment = await db.investmentsDao.getInvestment(id);
    final other = categories[1].id;
    await db.investmentsDao.updateInvestment(
      investment.copyWith(categoryId: other),
    );
    final movements = await db.investmentsDao.watchMovements().first;
    expect(movements.every((t) => t.categoryId == other), isTrue);
    final [fixed] = await db.recurrencesDao.watchAll().first;
    expect(fixed.category.id, other);
    expect(fixed.investmentName, 'Caixinha');
  });

  test('encerrar pausa o aporte fixo e guarda o histórico', () async {
    final id = await create();
    await addFixed(id, DateTime.now().dateOnly);
    await db.investmentsDao.setArchived(id, archived: true);
    final [fixed] = await db.recurrencesDao.watchAll().first;
    expect(fixed.recurrence.active, isFalse);
    expect(await db.investmentsDao.watchMovements().first, hasLength(1));
  });

  test('excluir apaga os movimentos e o fixo', () async {
    final id = await create(initialCents: 5000);
    await addFixed(id, DateTime(2026, 12, 14));
    await db.investmentsDao.deleteInvestment(id);
    expect(await db.investmentsDao.watchMovements().first, isEmpty);
    expect(await db.recurrencesDao.watchAll().first, isEmpty);
  });
}
