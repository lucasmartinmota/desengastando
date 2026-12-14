import 'dart:math' as math;

import 'package:desengastando/features/investments/domain/business_days.dart';
import 'package:desengastando/features/investments/domain/investment_kind.dart';
import 'package:flutter/foundation.dart';

/// Taxas de mercado usadas nas projeções, em % (CDI, Selic e IPCA ao ano;
/// TR ao mês). Nulo = indisponível.
@immutable
class MarketSnapshot {
  const MarketSnapshot({
    this.cdiPercent,
    this.selicPercent,
    this.ipca12mPercent,
    this.trMonthlyPercent,
  });

  static const empty = MarketSnapshot();

  final double? cdiPercent;
  final double? selicPercent;
  final double? ipca12mPercent;
  final double? trMonthlyPercent;
}

/// Como o investimento rende: tipo, taxa e isenção de IR.
@immutable
class InvestmentTerms {
  const InvestmentTerms({
    required this.kind,
    this.rateHundredths,
    this.taxExempt = false,
  });

  final InvestmentKind kind;

  /// Centésimos de ponto percentual (110% do CDI = 11000; 13,5% = 1350).
  final int? rateHundredths;
  final bool taxExempt;

  double? get _rate => rateHundredths == null ? null : rateHundredths! / 10000;
}

/// Um movimento que conta para o cálculo: positivo = aporte, negativo =
/// resgate.
@immutable
class CashFlow {
  const CashFlow(this.date, this.cents);

  final DateTime date;
  final int cents;
}

/// Resultado da valorização numa data, em centavos.
@immutable
class Valuation {
  const Valuation({
    required this.principalCents,
    required this.grossCents,
    required this.taxCents,
  });

  /// Aportes menos resgates.
  final int principalCents;

  /// Valor bruto estimado.
  final int grossCents;

  /// IR estimado sobre o rendimento (zero se isento ou sem ganho).
  final int taxCents;

  int get grossGainCents => grossCents - principalCents;
  int get netCents => grossCents - taxCents;
  int get netGainCents => netCents - principalCents;
}

/// Contas de renda fixa. Tudo é estimativa: usa as taxas de hoje para todo
/// o período, ignora IOF (resgates com menos de 30 dias) e taxa de custódia.
abstract final class InvestmentMath {
  static const businessDaysPerYear = 252;

  /// Fator de crescimento de um real aplicado em [from] até [to]. Nulo se o
  /// tipo não tem previsão ou falta a taxa de mercado de que ele depende.
  static double? growthFactor({
    required InvestmentTerms terms,
    required MarketSnapshot market,
    required DateTime from,
    required DateTime to,
  }) {
    if (!to.isAfter(from)) return 1;
    final rate = terms._rate;
    switch (terms.kind) {
      case InvestmentKind.cdi:
        final cdi = market.cdiPercent;
        if (cdi == null || rate == null) return null;
        // Taxa DI diária, multiplicada pelo percentual contratado.
        final daily =
            math.pow(1 + cdi / 100, 1 / businessDaysPerYear).toDouble() - 1;
        final days = BusinessDays.between(from, to);
        return math.pow(1 + rate * daily, days).toDouble();
      case InvestmentKind.prefixed:
        if (rate == null) return null;
        return _annual(rate, from, to);
      case InvestmentKind.ipca:
        final ipca = market.ipca12mPercent;
        if (ipca == null || rate == null) return null;
        return _annual((1 + ipca / 100) * (1 + rate) - 1, from, to);
      case InvestmentKind.savings:
        final monthly = savingsMonthlyRate(market);
        if (monthly == null) return null;
        return math.pow(1 + monthly, savingsAnniversaries(from, to)).toDouble();
      case InvestmentKind.other:
        return null;
    }
  }

  static double _annual(double annualRate, DateTime from, DateTime to) => math
      .pow(
        1 + annualRate,
        BusinessDays.between(from, to) / businessDaysPerYear,
      )
      .toDouble();

  /// Rendimento mensal da poupança (regra de 2012): Selic acima de 8,5% ao
  /// ano → 0,5% ao mês; senão, 70% da Selic, mensalizada. Mais a TR.
  static double? savingsMonthlyRate(MarketSnapshot market) {
    final selic = market.selicPercent;
    if (selic == null) return null;
    final base = selic > 8.5
        ? 0.005
        : math.pow(1 + 0.7 * selic / 100, 1 / 12).toDouble() - 1;
    final tr = (market.trMonthlyPercent ?? 0) / 100;
    return (1 + base) * (1 + tr) - 1;
  }

  /// Quantos "aniversários" (créditos mensais) a poupança tem entre
  /// [from] e [to]. Depósitos nos dias 29, 30 e 31 fazem aniversário no
  /// dia 1º do mês seguinte.
  static int savingsAnniversaries(DateTime from, DateTime to) {
    final base = from.day > 28
        ? DateTime(from.year, from.month + 1)
        : DateTime(from.year, from.month, from.day);
    final end = DateTime(to.year, to.month, to.day);
    var months = (end.year - base.year) * 12 + end.month - base.month;
    if (end.day < base.day) months--;
    return math.max(0, months);
  }

  /// Alíquota do IR pela tabela regressiva, por dias corridos aplicados.
  static double incomeTaxRate(int days) {
    if (days <= 180) return 0.225;
    if (days <= 360) return 0.20;
    if (days <= 720) return 0.175;
    return 0.15;
  }

  /// Valor em [at], somando cada movimento até essa data com o rendimento
  /// do seu próprio período. Nulo se não dá para calcular (sem taxa).
  ///
  /// O IR é estimado por aporte (cada um com o prazo dele) e vale só para
  /// a parte que ainda está aplicada: o dos resgates já foi descontado.
  static Valuation? valuate({
    required InvestmentTerms terms,
    required MarketSnapshot market,
    required List<CashFlow> flows,
    required DateTime at,
  }) {
    var principal = 0;
    var gross = 0.0;
    var depositsGross = 0.0;
    var depositTax = 0.0;
    for (final flow in flows) {
      if (flow.date.isAfter(at)) continue;
      final factor = growthFactor(
        terms: terms,
        market: market,
        from: flow.date,
        to: at,
      );
      if (factor == null) return null;
      principal += flow.cents;
      gross += flow.cents * factor;
      if (flow.cents > 0) {
        final gain = flow.cents * (factor - 1);
        depositsGross += flow.cents * factor;
        final days = DateTime.utc(at.year, at.month, at.day)
            .difference(
              DateTime.utc(flow.date.year, flow.date.month, flow.date.day),
            )
            .inDays;
        depositTax += gain * incomeTaxRate(days);
      }
    }
    // Resgate maior que a estimativa (rendeu mais que o previsto): sobra
    // zero, não um valor negativo.
    final grossCents = math.max(0, gross.round());
    var tax = 0;
    if (!terms.taxExempt && depositsGross > 0) {
      final remaining = (gross / depositsGross).clamp(0.0, 1.0);
      tax = (depositTax * remaining).round();
    }
    return Valuation(
      principalCents: principal,
      grossCents: grossCents,
      taxCents: tax,
    );
  }
}
