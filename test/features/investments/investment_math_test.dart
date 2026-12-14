import 'package:desengastando/features/investments/domain/business_days.dart';
import 'package:desengastando/features/investments/domain/investment_kind.dart';
import 'package:desengastando/features/investments/domain/investment_math.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('BusinessDays', () {
    test('Páscoa e feriados móveis de 2026', () {
      expect(BusinessDays.easter(2026), DateTime.utc(2026, 4, 5));
      expect(BusinessDays.easter(2027), DateTime.utc(2027, 3, 28));
      final holidays = BusinessDays.holidays(2026);
      expect(holidays, contains(DateTime.utc(2026, 2, 16))); // Carnaval
      expect(holidays, contains(DateTime.utc(2026, 2, 17)));
      expect(holidays, contains(DateTime.utc(2026, 4, 3))); // Sexta Santa
      expect(holidays, contains(DateTime.utc(2026, 6, 4))); // Corpus Christi
      expect(holidays, contains(DateTime.utc(2026, 11, 20)));
      expect(
        BusinessDays.holidays(2023),
        isNot(contains(DateTime.utc(2023, 11, 20))),
      );
    });

    test('conta [início, fim): o dia do fim não entra', () {
      // 24/12/2026 (qui) a 31/12: 24, 28, 29, 30 (25 é Natal).
      expect(
        BusinessDays.between(DateTime(2026, 12, 24), DateTime(2026, 12, 31)),
        4,
      );
      expect(
        BusinessDays.between(DateTime(2026, 12, 14), DateTime(2026, 12, 14)),
        0,
      );
      expect(
        BusinessDays.between(DateTime(2026, 12, 15), DateTime(2026, 12, 14)),
        0,
      );
    });

    test('anos inteiros batem com a contagem dia a dia', () {
      // Referência calculada à parte, dia a dia, com a mesma regra.
      expect(BusinessDays.between(DateTime(2025), DateTime(2026)), 252);
      expect(BusinessDays.between(DateTime(2026), DateTime(2027)), 249);
      expect(BusinessDays.between(DateTime(2027), DateTime(2028)), 251);
    });

    test('ignora o horário', () {
      expect(
        BusinessDays.between(
          DateTime(2026, 12, 14, 23, 59),
          DateTime(2026, 12, 15, 0, 1),
        ),
        1,
      );
    });
  });

  group('growthFactor', () {
    const market = MarketSnapshot(
      cdiPercent: 13.65,
      selicPercent: 13.75,
      ipca12mPercent: 4.5,
    );

    double factor(InvestmentTerms terms, DateTime from, DateTime to) =>
        InvestmentMath.growthFactor(
          terms: terms,
          market: market,
          from: from,
          to: to,
        )!;

    test('100% do CDI em 252 dias úteis rende o CDI do ano', () {
      // 2025 tem exatamente 252 dias úteis.
      expect(
        factor(
          const InvestmentTerms(
            kind: InvestmentKind.cdi,
            rateHundredths: 10000,
          ),
          DateTime(2025),
          DateTime(2026),
        ),
        closeTo(1.1365, 1e-9),
      );
    });

    test('110% do CDI aplica o percentual sobre a taxa diária', () {
      expect(
        factor(
          const InvestmentTerms(
            kind: InvestmentKind.cdi,
            rateHundredths: 11000,
          ),
          DateTime(2025),
          DateTime(2026),
        ),
        closeTo(1.1511312197, 1e-9),
      );
    });

    test('prefixado e IPCA+ em base 252', () {
      expect(
        factor(
          const InvestmentTerms(
            kind: InvestmentKind.prefixed,
            rateHundredths: 1200,
          ),
          DateTime(2025),
          DateTime(2026),
        ),
        closeTo(1.12, 1e-9),
      );
      expect(
        factor(
          const InvestmentTerms(kind: InvestmentKind.ipca, rateHundredths: 600),
          DateTime(2025),
          DateTime(2026),
        ),
        closeTo(1.045 * 1.06, 1e-9),
      );
    });

    test('poupança: 0,5% por aniversário com Selic acima de 8,5%', () {
      const terms = InvestmentTerms(kind: InvestmentKind.savings);
      expect(
        factor(terms, DateTime(2026), DateTime(2026, 3)),
        closeTo(1.005 * 1.005, 1e-12),
      );
      // Antes do aniversário não rende.
      expect(factor(terms, DateTime(2026, 1, 10), DateTime(2026, 2, 9)), 1);
    });

    test('poupança com Selic baixa: 70% da Selic mensalizada', () {
      final monthly = InvestmentMath.savingsMonthlyRate(
        const MarketSnapshot(selicPercent: 7),
      )!;
      expect(monthly, closeTo(0.0039944, 1e-6)); // 1,049^(1/12) − 1
    });

    test('sem a taxa de mercado ou em "Outros", não há previsão', () {
      expect(
        InvestmentMath.growthFactor(
          terms: const InvestmentTerms(
            kind: InvestmentKind.cdi,
            rateHundredths: 10000,
          ),
          market: MarketSnapshot.empty,
          from: DateTime(2026),
          to: DateTime(2027),
        ),
        isNull,
      );
      expect(
        InvestmentMath.growthFactor(
          terms: const InvestmentTerms(kind: InvestmentKind.other),
          market: market,
          from: DateTime(2026),
          to: DateTime(2027),
        ),
        isNull,
      );
    });
  });

  test('aniversários da poupança (29 a 31 viram dia 1º)', () {
    int count(DateTime from, DateTime to) =>
        InvestmentMath.savingsAnniversaries(from, to);
    expect(count(DateTime(2026, 1, 10), DateTime(2026, 2, 10)), 1);
    expect(count(DateTime(2026, 1, 10), DateTime(2026, 2, 9)), 0);
    expect(count(DateTime(2026, 1, 30), DateTime(2026, 2, 28)), 0);
    expect(count(DateTime(2026, 1, 30), DateTime(2026, 3)), 1);
    expect(count(DateTime(2026, 1, 10), DateTime(2027, 1, 10)), 12);
  });

  test('tabela regressiva do IR', () {
    expect(InvestmentMath.incomeTaxRate(180), 0.225);
    expect(InvestmentMath.incomeTaxRate(181), 0.20);
    expect(InvestmentMath.incomeTaxRate(361), 0.175);
    expect(InvestmentMath.incomeTaxRate(721), 0.15);
  });

  group('valuate', () {
    const market = MarketSnapshot(cdiPercent: 13.65);
    const cdi100 = InvestmentTerms(
      kind: InvestmentKind.cdi,
      rateHundredths: 10000,
    );

    test('um aporte de um ano: bruto, IR de 17,5% e líquido', () {
      final v = InvestmentMath.valuate(
        terms: cdi100,
        market: market,
        flows: [CashFlow(DateTime(2025), 100000)],
        at: DateTime(2026),
      )!;
      expect(v.principalCents, 100000);
      expect(v.grossCents, 113650);
      // 365 dias corridos → 17,5% sobre R$ 136,50.
      expect(v.taxCents, 2389);
      expect(v.netCents, 113650 - 2389);
    });

    test('isento não paga IR', () {
      final v = InvestmentMath.valuate(
        terms: const InvestmentTerms(
          kind: InvestmentKind.cdi,
          rateHundredths: 10000,
          taxExempt: true,
        ),
        market: market,
        flows: [CashFlow(DateTime(2025), 100000)],
        at: DateTime(2026),
      )!;
      expect(v.taxCents, 0);
      expect(v.netCents, v.grossCents);
    });

    test('cada aporte rende do seu dia; futuros não contam', () {
      final v = InvestmentMath.valuate(
        terms: cdi100,
        market: market,
        flows: [
          CashFlow(DateTime(2025), 100000),
          CashFlow(DateTime(2026), 50000), // no dia: ainda não rendeu
          CashFlow(DateTime(2026, 6), 50000), // depois da data
        ],
        at: DateTime(2026),
      )!;
      expect(v.principalCents, 150000);
      expect(v.grossCents, 163650);
    });

    test('resgate abate do valor e reduz o IR', () {
      final semResgate = InvestmentMath.valuate(
        terms: cdi100,
        market: market,
        flows: [CashFlow(DateTime(2025), 100000)],
        at: DateTime(2026),
      )!;
      final comResgate = InvestmentMath.valuate(
        terms: cdi100,
        market: market,
        flows: [
          CashFlow(DateTime(2025), 100000),
          CashFlow(DateTime(2025, 7), -50000),
        ],
        at: DateTime(2026),
      )!;
      expect(comResgate.principalCents, 50000);
      expect(comResgate.grossCents, lessThan(semResgate.grossCents - 50000));
      expect(comResgate.taxCents, lessThan(semResgate.taxCents));
      expect(comResgate.taxCents, greaterThan(0));
    });

    test('sem taxa de mercado, não calcula', () {
      expect(
        InvestmentMath.valuate(
          terms: cdi100,
          market: MarketSnapshot.empty,
          flows: [CashFlow(DateTime(2025), 100000)],
          at: DateTime(2026),
        ),
        isNull,
      );
    });
  });
}
