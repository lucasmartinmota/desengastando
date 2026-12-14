import 'package:desengastando/features/investments/domain/investment_kind.dart';
import 'package:intl/intl.dart';

/// Texto das taxas. Guardadas em centésimos de ponto percentual.
abstract final class InvestmentRate {
  static final _format = NumberFormat('#,##0.##', 'pt_BR');
  static final _two = NumberFormat('#,##0.00', 'pt_BR');

  /// `110% do CDI`, `13,5% a.a.`, `IPCA + 6% a.a.`.
  static String describe(InvestmentKind kind, int? hundredths) {
    final rate = _format.format((hundredths ?? 0) / 100);
    return switch (kind) {
      InvestmentKind.cdi => '$rate% do CDI',
      InvestmentKind.prefixed => '$rate% a.a.',
      InvestmentKind.ipca => 'IPCA + $rate% a.a.',
      InvestmentKind.savings => 'Poupança',
      InvestmentKind.other => 'Sem previsão',
    };
  }

  /// Texto para o campo de edição (`13,5`); vazio se não houver taxa.
  static String toInput(int? hundredths) =>
      hundredths == null ? '' : _format.format(hundredths / 100);

  /// `13,65%`
  static String percent(double value) => '${_two.format(value)}%';

  /// Lê `13,65`, `13.65` ou `110`; nulo se não for um número.
  static double? parsePercent(String text) =>
      double.tryParse(text.trim().replaceAll(',', '.'));

  /// Como [parsePercent], em centésimos.
  static int? parse(String text) {
    final value = parsePercent(text);
    return value == null ? null : (value * 100).round();
  }
}
