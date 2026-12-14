import 'package:desengastando/data/database/app_database.dart';
import 'package:desengastando/features/investments/domain/investment_flow.dart';
import 'package:desengastando/features/investments/domain/investment_kind.dart';
import 'package:desengastando/features/transactions/domain/transaction_type.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../../helpers/pump_app.dart';

void main() {
  void usePhone(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
  }

  final online = MockClient(
    (request) async => request.url.host == 'brasilapi.com.br'
        ? http.Response('{"nome":"x","valor":13.65}', 200)
        : http.Response('', 503),
  );

  Future<void> seed(
    AppDatabase db, {
    bool effective = true,
    int daysAgo = 0,
  }) async {
    final category =
        (await db.categoriesDao
                .watchCategories(type: TransactionType.investment)
                .first)
            .first;
    final id = await db.investmentsDao.createInvestment(
      InvestmentsCompanion.insert(
        name: 'Caixinha',
        categoryId: category.id,
        kind: InvestmentKind.cdi,
        rateHundredths: const Value(11000),
      ),
    );
    final now = DateTime.now();
    final date = DateTime(now.year, now.month, now.day - daysAgo);
    await db.transactionsDao.addTransaction(
      TransactionsCompanion.insert(
        amountCents: 100000,
        date: date,
        categoryId: category.id,
        paidAt: Value(effective ? date : null),
        investmentId: Value(id),
        investmentFlow: const Value(InvestmentFlow.deposit),
      ),
    );
  }

  String text(WidgetTester tester, String key) =>
      tester.widget<Text>(find.byKey(Key(key))).data!.replaceAll('\u00a0', ' ');

  testWidgets('cria um investimento de CDI com a taxa buscada', (tester) async {
    usePhone(tester);
    final db = await pumpApp(tester, httpClient: online);
    await tester.tap(find.text('Investimentos').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Novo investimento'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('investmentNameField')),
      'Caixinha da viagem',
    );
    await tester.tap(find.text('Viagem'));
    await tester.enterText(
      find.byKey(const Key('investmentRateField')),
      '110',
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('CDI hoje: 13,65%'), findsOneWidget);
    expect(find.textContaining('viram cerca de'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('investmentInitialField')));
    await tester.enterText(
      find.byKey(const Key('investmentInitialField')),
      '100000',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Criar investimento'));
    await tester.pumpAndSettle();

    expect(find.text('Caixinha da viagem'), findsOneWidget);
    expect(find.text('110% do CDI'), findsOneWidget);
    expect(text(tester, 'portfolioTotal'), r'R$ 1.000,00');

    await tester.tap(find.text('Caixinha da viagem'));
    await tester.pumpAndSettle();
    expect(find.text('Previsão'), findsOneWidget);
    expect(find.text('12 meses'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await disposeApp(tester, db);
  });

  testWidgets('aporte só sai do saldo quando é efetivado', (tester) async {
    usePhone(tester);
    final db = await pumpApp(
      tester,
      seed: (db) => seed(db, effective: false),
    );
    expect(text(tester, 'currentBalance'), r'R$ 0,00');
    await tester.tap(find.text('Lançamentos'));
    await tester.pumpAndSettle();
    expect(find.text('Caixinha'), findsOneWidget);
    await tester.tap(find.byTooltip('Marcar como efetivado'));
    await tester.pumpAndSettle();
    expect(find.text('Marcado como efetivado'), findsOneWidget);
    await tester.tap(find.text('Resumo'));
    await tester.pumpAndSettle();
    expect(text(tester, 'currentBalance'), r'−R$ 1.000,00');
    await disposeApp(tester, db);
  });

  testWidgets('resgate pela tela do investimento volta ao saldo', (
    tester,
  ) async {
    usePhone(tester);
    final db = await pumpApp(tester, seed: seed, httpClient: online);
    await tester.tap(find.text('Investimentos').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Caixinha'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Resgatar'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('amountField')), '40000');
    await tester.pumpAndSettle();
    expect(find.text('Já volta para o saldo atual.'), findsOneWidget);
    expect(find.text('Parcelado'), findsNothing);
    await tester.tap(find.text('Adicionar'));
    await tester.pumpAndSettle();
    expect(text(tester, 'currentValue'), r'R$ 600,00');
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Resumo'));
    await tester.pumpAndSettle();
    expect(text(tester, 'currentBalance'), r'−R$ 600,00');
    await disposeApp(tester, db);
  });

  testWidgets('sem internet, aceita o CDI digitado', (tester) async {
    usePhone(tester);
    final db = await pumpApp(tester, seed: (db) => seed(db, daysAgo: 60));
    await tester.tap(find.text('Investimentos').last);
    await tester.pumpAndSettle();
    expect(find.text('sem taxa'), findsOneWidget);
    await tester.tap(find.text('Sem as taxas de mercado'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('rate-cdi')), '12,5');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();
    expect(find.text('CDI 12,50%'), findsOneWidget);
    expect(find.text('CDI digitado por você'), findsOneWidget);
    expect(find.text('sem taxa'), findsNothing);
    await disposeApp(tester, db);
  });

  testWidgets('telas cabem com fonte grande', (tester) async {
    usePhone(tester);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final db = await pumpApp(tester, seed: seed, httpClient: online);
    await tester.tap(find.text('Investimentos').last);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).last, const Offset(0, -300));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Caixinha'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aplicar'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await disposeApp(tester, db);
  });
}
