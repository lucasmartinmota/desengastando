import 'package:desengastando/core/date/year_month.dart';
import 'package:desengastando/data/database/app_database.dart';
import 'package:desengastando/features/dashboard/presentation/category_ranking.dart';
import 'package:desengastando/features/dashboard/presentation/monthly_expenses_chart.dart';
import 'package:desengastando/features/transactions/domain/transaction_type.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/pump_app.dart';

/// Este mês: Moradia 75,00 + Mercado 25,00. Mês anterior: Mercado 80,00.
Future<void> _seed(AppDatabase db) async {
  final cats = {
    for (final c
        in await db.categoriesDao
            .watchCategories(type: TransactionType.expense)
            .first)
      c.name: c.id,
  };
  final now = YearMonth.now();
  Future<void> add(String category, int cents, DateTime date) =>
      db.transactionsDao.addTransaction(
        TransactionsCompanion.insert(
          amountCents: cents,
          date: date,
          categoryId: cats[category]!,
          // Pagas: o card de vencidas não entra na frente do ranking.
          paidAt: Value(date),
        ),
      );

  await add('Moradia', 7500, now.start);
  await add('Mercado', 2500, now.start);
  await add('Mercado', 8000, now.previous.start);
}

void main() {
  testWidgets('mostra ranking, comparação e gráfico do mês', (tester) async {
    final db = await pumpApp(tester, seed: _seed);

    expect(find.byType(CategoryRanking), findsOneWidget);
    expect(find.text('75%'), findsOneWidget);
    expect(find.text('25%'), findsOneWidget);
    // 100,00 este mês vs 80,00 no anterior = +25%
    expect(find.textContaining('25% a mais de gastos que em'), findsOneWidget);

    await tester.scrollUntilVisible(find.byType(MonthlyExpensesChart), 200);
    expect(find.text('Despesas nos últimos 6 meses'), findsOneWidget);

    await disposeApp(tester, db);
  });

  testWidgets('mês vazio mostra o estado vazio', (tester) async {
    final db = await pumpApp(tester);
    expect(find.text('Nada por aqui ainda'), findsOneWidget);
    expect(find.byType(CategoryRanking), findsNothing);
    expect(find.byType(MonthlyExpensesChart), findsNothing);
    await disposeApp(tester, db);
  });

  testWidgets('saldo atual desconta só o que foi pago', (tester) async {
    // Mês passado: tudo já "chegou"; uma conta paga e outra não.
    final db = await pumpApp(
      tester,
      seed: (db) async {
        final month = YearMonth.now().previous;
        final cats = {
          for (final c in await db.categoriesDao.watchCategories().first)
            c.name: c.id,
        };
        await db.transactionsDao.addTransaction(
          TransactionsCompanion.insert(
            amountCents: 500000,
            date: month.start,
            categoryId: cats['Salário']!,
          ),
        );
        await db.transactionsDao.addTransaction(
          TransactionsCompanion.insert(
            amountCents: 150000,
            date: month.start,
            categoryId: cats['Moradia']!,
            paidAt: Value(month.start),
          ),
        );
        await db.transactionsDao.addTransaction(
          TransactionsCompanion.insert(
            amountCents: 30000,
            date: month.start,
            categoryId: cats['Mercado']!,
          ),
        );
      },
    );
    await tester.tap(find.byTooltip('Mês anterior'));
    await tester.pumpAndSettle();

    String text(String key) =>
        tester.widget<Text>(find.byKey(Key(key))).data ?? '';
    const nbsp = ' ';
    expect(text('currentBalance'), 'R\$${nbsp}3.500,00');
    expect(text('toPay'), 'Falta pagar R\$${nbsp}300,00');
    expect(
      find.descendant(
        of: find.byKey(const Key('forecast')),
        matching: find.text('R\$${nbsp}3.200,00'),
      ),
      findsOneWidget,
    );

    await disposeApp(tester, db);
  });

  testWidgets('conta vencida aparece no resumo e some ao marcar paga', (
    tester,
  ) async {
    final db = await pumpApp(
      tester,
      seed: (db) async {
        final cats = {
          for (final c
              in await db.categoriesDao
                  .watchCategories(type: TransactionType.expense)
                  .first)
            c.name: c.id,
        };
        await db.transactionsDao.addTransaction(
          TransactionsCompanion.insert(
            amountCents: 12000,
            date: YearMonth.now().previous.start,
            categoryId: cats['Moradia']!,
            description: const Value('Conta de luz'),
          ),
        );
      },
    );

    final section = find.byKey(const Key('overdueSection'));
    expect(section, findsOneWidget);
    expect(find.text('1 conta vencida'), findsOneWidget);
    expect(
      find.descendant(of: section, matching: find.textContaining('Vencida há')),
      findsOneWidget,
    );

    // Na tela baixa do teste, o FAB cobre a linha: rola antes de tocar.
    await tester.drag(find.byType(ListView), const Offset(0, -150));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: section,
        matching: find.byTooltip('Marcar como paga'),
      ),
    );
    await tester.pumpAndSettle();
    expect(section, findsNothing);

    await tester.tap(find.text('Desfazer'));
    await tester.pumpAndSettle();
    expect(section, findsOneWidget);

    await disposeApp(tester, db);
  });
}
