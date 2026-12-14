import 'package:desengastando/data/database/app_database.dart';
import 'package:desengastando/features/investments/domain/investment_flow.dart';
import 'package:desengastando/features/investments/domain/investment_kind.dart';
import 'package:desengastando/features/investments/domain/investment_math.dart';
import 'package:desengastando/features/investments/domain/investment_position.dart';
import 'package:desengastando/features/investments/domain/investment_rate.dart';
import 'package:desengastando/features/transactions/domain/transaction_type.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final today = DateTime(2026, 12, 14);
  const market = MarketSnapshot(
    cdiPercent: 13.65,
    selicPercent: 13.75,
    ipca12mPercent: 4.82,
  );
  const category = TransactionCategory(
    id: 1,
    name: 'Reserva',
    iconKey: 'shield',
    color: 0xFF000000,
    type: TransactionType.investment,
    sortOrder: 0,
    archived: false,
  );
  var nextId = 0;

  Transaction move(
    DateTime date,
    int cents, {
    InvestmentFlow flow = InvestmentFlow.deposit,
    bool effective = true,
    DateTime? createdAt,
  }) => Transaction(
    id: ++nextId,
    amountCents: cents,
    date: date,
    categoryId: 1,
    createdAt: createdAt ?? date,
    paidAt: effective ? date : null,
    investmentId: 1,
    investmentFlow: flow,
  );

  InvestmentPosition position(
    List<Transaction> movements, {
    InvestmentKind kind = InvestmentKind.prefixed,
    int? rate = 1000,
    DateTime? maturity,
    int? manualCents,
    DateTime? manualAt,
    MarketSnapshot rates = market,
  }) => InvestmentPosition(
    investment: Investment(
      id: 1,
      name: 'Teste',
      categoryId: 1,
      kind: kind,
      rateHundredths: rate,
      taxExempt: false,
      maturity: maturity,
      manualValueCents: manualCents,
      manualValueAt: manualAt,
      archived: false,
      createdAt: DateTime(2026),
    ),
    category: category,
    movements: movements,
    market: rates,
    now: today,
  );

  test('hoje só conta o efetivado; a projeção soma o previsto', () {
    final p = position([
      move(today, 100000),
      move(DateTime(2027, 1, 14), 50000, effective: false),
      // Atrasado e não efetivado: fora dos dois.
      move(DateTime(2026, 11, 14), 70000, effective: false),
    ]);
    expect(p.current!.grossCents, 100000);
    expect(p.depositedCents, 100000);
    expect(p.projectedAt(DateTime(2027, 1, 14))!.principalCents, 150000);
    expect(p.projectedAt(DateTime(2027, 1, 13))!.principalCents, 100000);
  });

  test('para de render no vencimento e o resgate depois zera', () {
    final maturity = DateTime(2026, 6, 15);
    final open = position([
      move(DateTime(2025, 6, 13), 100000),
    ], maturity: maturity);
    final atMaturity = open.projectedAt(maturity)!.grossCents;
    expect(open.isMatured, isTrue);
    expect(atMaturity, greaterThan(109000));
    expect(open.current!.grossCents, atMaturity);

    final closed = position([
      move(
        DateTime(2026, 7),
        atMaturity,
        flow: InvestmentFlow.withdrawal,
      ),
      move(DateTime(2025, 6, 13), 100000),
    ], maturity: maturity);
    expect(closed.current!.grossCents, 0);
    expect(closed.current!.taxCents, 0);
    expect(closed.current!.grossGainCents, atMaturity - 100000);
  });

  test('resgate maior que a estimativa não deixa valor negativo', () {
    final p = position([
      move(today, 120000, flow: InvestmentFlow.withdrawal),
      move(DateTime(2026, 11, 13), 100000),
    ]);
    expect(p.current!.grossCents, 0);
    expect(p.current!.grossGainCents, 20000);
  });

  test('"Outros" parte do valor informado e soma o que veio depois', () {
    final p = position(
      [
        move(DateTime(2026, 12, 10), 5000),
        move(DateTime(2026, 11), 100000),
      ],
      kind: InvestmentKind.other,
      rate: null,
      manualCents: 130000,
      manualAt: DateTime(2026, 12, 5, 10),
    );
    expect(p.current!.grossCents, 135000);
    expect(p.current!.grossGainCents, 30000);
    expect(p.projectedAt(DateTime(2027)), isNull);
  });

  test('sem taxa, o total usa o valor aplicado e avisa', () {
    final p = position(
      [move(DateTime(2026, 11), 100000)],
      kind: InvestmentKind.cdi,
      rate: 11000,
      rates: MarketSnapshot.empty,
    );
    expect(p.current, isNull);
    final totals = PortfolioTotals.of([p]);
    expect(totals.grossCents, 100000);
    expect(totals.missingRates, isTrue);
  });

  test('taxas: texto e leitura', () {
    expect(InvestmentRate.describe(InvestmentKind.cdi, 11000), '110% do CDI');
    expect(
      InvestmentRate.describe(InvestmentKind.prefixed, 1350),
      '13,5% a.a.',
    );
    expect(InvestmentRate.describe(InvestmentKind.ipca, 600), 'IPCA + 6% a.a.');
    expect(InvestmentRate.parse('13,65'), 1365);
    expect(InvestmentRate.parse('102.5'), 10250);
    expect(InvestmentRate.parse('1,2,3'), isNull);
    expect(InvestmentRate.parse(''), isNull);
  });
}
