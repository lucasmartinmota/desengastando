import 'dart:math' as math;

import 'package:desengastando/core/date/year_month.dart';
import 'package:desengastando/data/database/app_database.dart';
import 'package:desengastando/features/investments/domain/investment_flow.dart';
import 'package:desengastando/features/investments/domain/investment_math.dart';
import 'package:flutter/foundation.dart';

@immutable
class InvestmentWithCategory {
  const InvestmentWithCategory({
    required this.investment,
    required this.category,
  });

  final Investment investment;
  final TransactionCategory category;
}

/// Um investimento com seus movimentos e as taxas em uso: responde quanto
/// vale hoje e quanto deve valer numa data futura.
class InvestmentPosition {
  InvestmentPosition({
    required this.investment,
    required this.category,
    required this.movements,
    required this.market,
    DateTime? now,
  }) : today = (now ?? DateTime.now()).dateOnly;

  final Investment investment;
  final TransactionCategory category;

  /// Aportes e resgates, do mais recente para o mais antigo.
  final List<Transaction> movements;
  final MarketSnapshot market;
  final DateTime today;

  InvestmentTerms get terms => InvestmentTerms(
    kind: investment.kind,
    rateHundredths: investment.rateHundredths,
    taxExempt: investment.taxExempt,
  );

  int get depositedCents => _effectiveTotal(InvestmentFlow.deposit);
  int get withdrawnCents => _effectiveTotal(InvestmentFlow.withdrawal);

  int _effectiveTotal(InvestmentFlow flow) => movements
      .where((t) => t.paidAt != null && t.investmentFlow == flow)
      .fold(0, (sum, t) => sum + t.amountCents);

  bool get isMatured =>
      investment.maturity != null && !investment.maturity!.isAfter(today);

  /// Valor estimado hoje, só com o que já foi efetivado. Nulo quando falta
  /// a taxa de mercado.
  late final Valuation? current = investment.kind.isPredictable
      ? _valueAt(today, _effectiveFlows())
      : _manualValue();

  /// Valor estimado em [date], contando também os movimentos previstos
  /// (data futura, ainda não efetivados). Nulo sem taxa ou sem previsão.
  ///
  /// Um movimento atrasado e não efetivado fica de fora: não dá para saber
  /// se vai acontecer.
  Valuation? projectedAt(DateTime date) => investment.kind.isPredictable
      ? _valueAt(date.dateOnly, [
          ..._effectiveFlows(),
          for (final t in movements)
            if (t.paidAt == null && t.date.isAfter(today))
              _flow(t, t.date.dateOnly),
        ])
      : null;

  List<CashFlow> _effectiveFlows() => [
    for (final t in movements)
      if (t.paidAt != null) _flow(t, t.paidAt!.dateOnly),
  ];

  static CashFlow _flow(Transaction t, DateTime date) => CashFlow(
    date,
    t.investmentFlow == InvestmentFlow.withdrawal
        ? -t.amountCents
        : t.amountCents,
  );

  /// Depois do vencimento o dinheiro para de render: a conta congela nele,
  /// e os movimentos posteriores entram pelo valor de face.
  Valuation? _valueAt(DateTime date, List<CashFlow> flows) {
    final maturity = investment.maturity?.dateOnly;
    final end = maturity != null && maturity.isBefore(date) ? maturity : date;
    return InvestmentMath.valuate(
      terms: terms,
      market: market,
      at: end,
      flows: [
        for (final f in flows)
          if (!f.date.isAfter(date))
            f.date.isAfter(end) ? CashFlow(end, f.cents) : f,
      ],
    );
  }

  /// "Outros": o último valor informado mais o que entrou ou saiu depois.
  /// Sem valor informado, o total aplicado. Sem estimativa de IR.
  Valuation _manualValue() {
    final base = investment.manualValueCents;
    final at = investment.manualValueAt;
    final principal = depositedCents - withdrawnCents;
    var value = principal;
    if (base != null && at != null) {
      value = base;
      for (final t in movements) {
        final paidAt = t.paidAt;
        if (paidAt == null) continue;
        final day = paidAt.dateOnly;
        final after =
            day.isAfter(at.dateOnly) ||
            (day == at.dateOnly && t.createdAt.isAfter(at));
        if (after) value += _flow(t, day).cents;
      }
    }
    return Valuation(
      principalCents: principal,
      grossCents: math.max(0, value),
      taxCents: 0,
    );
  }
}

/// Soma das posições, para o topo da aba.
@immutable
class PortfolioTotals {
  const PortfolioTotals({
    required this.grossCents,
    required this.gainCents,
    required this.netCents,
    required this.inOneYearCents,
    required this.missingRates,
  });

  factory PortfolioTotals.of(List<InvestmentPosition> positions) {
    var gross = 0;
    var gain = 0;
    var net = 0;
    var inOneYear = 0;
    var missing = false;
    for (final p in positions) {
      final current = p.current;
      if (current == null) {
        // Sem taxa: conta pelo aplicado, para o total não ficar menor.
        final principal = math.max(0, p.depositedCents - p.withdrawnCents);
        gross += principal;
        net += principal;
        inOneYear += principal;
        missing = true;
        continue;
      }
      gross += current.grossCents;
      gain += current.grossGainCents;
      net += current.netCents;
      final later = p.projectedAt(
        DateTime(p.today.year + 1, p.today.month, p.today.day),
      );
      if (later == null && p.investment.kind.isPredictable) missing = true;
      inOneYear += (later ?? current).grossCents;
    }
    return PortfolioTotals(
      grossCents: gross,
      gainCents: gain,
      netCents: net,
      inOneYearCents: inOneYear,
      missingRates: missing,
    );
  }

  final int grossCents;
  final int gainCents;
  final int netCents;

  /// Estimativa bruta daqui a 12 meses, com os aportes já previstos.
  /// "Outros" entram pelo valor de hoje.
  final int inOneYearCents;

  /// Algum investimento ficou sem cálculo ou sem previsão por falta de
  /// taxa.
  final bool missingRates;
}
