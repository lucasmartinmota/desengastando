import 'dart:math' as math;

import 'package:desengastando/app/theme/app_colors.dart';
import 'package:desengastando/core/formatters/currency_formatter.dart';
import 'package:desengastando/core/formatters/date_labels.dart';
import 'package:desengastando/features/dashboard/presentation/monthly_expenses_chart.dart'
    show niceStep;
import 'package:desengastando/features/investments/domain/investment_position.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// Linha do valor bruto estimado, de hoje até [end]. Segurar e arrastar
/// mostra o valor em cada data.
class ProjectionChart extends StatelessWidget {
  const ProjectionChart({required this.position, required this.end, super.key});

  final InvestmentPosition position;
  final DateTime end;

  static const _points = 12;
  static final _axisDate = DateFormat('MMM/yy', 'pt_BR');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = context.finance.investment;
    final axisStyle = theme.textTheme.labelSmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final start = position.today;
    final days = DateTime.utc(
      end.year,
      end.month,
      end.day,
    ).difference(DateTime.utc(start.year, start.month, start.day)).inDays;
    final series = <(DateTime, int)>[
      for (var i = 0; i <= _points; i++)
        if (DateTime(start.year, start.month, start.day + days * i ~/ _points)
            case final date)
          if (position.projectedAt(date) case final value?)
            (date, value.grossCents),
    ];
    if (series.length < 2) return const SizedBox.shrink();

    final values = [for (final (_, cents) in series) cents / 100];
    final low = values.reduce(math.min);
    final high = values.reduce(math.max);
    // O eixo não começa no zero: numa linha, o que importa é a subida, que
    // sumiria num eixo cheio.
    final step = niceStep(math.max(high - low, high * 0.01) / 3);
    final minY = math.max<double>(0, (low / step).floor() * step);
    final maxY = math.max(minY + step, (high / step).ceil() * step);

    return Semantics(
      label:
          'Projeção: ${CurrencyFormatter.format(series.first.$2)} hoje, '
          '${CurrencyFormatter.format(series.last.$2)} em '
          '${DateLabels.day(series.last.$1)}',
      excludeSemantics: true,
      child: AspectRatio(
        aspectRatio: 1.8,
        child: LineChart(
          LineChartData(
            minY: minY,
            maxY: maxY,
            minX: 0,
            maxX: (series.length - 1).toDouble(),
            borderData: FlBorderData(show: false),
            gridData: FlGridData(
              drawVerticalLine: false,
              horizontalInterval: step,
              getDrawingHorizontalLine: (_) => FlLine(
                color: scheme.outlineVariant.withValues(alpha: 0.5),
                strokeWidth: 1,
              ),
            ),
            titlesData: FlTitlesData(
              topTitles: const AxisTitles(),
              rightTitles: const AxisTitles(),
              leftTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 56,
                  interval: step,
                  getTitlesWidget: (value, meta) => SideTitleWidget(
                    meta: meta,
                    child: Text(
                      NumberFormat.decimalPattern('pt_BR').format(value),
                      maxLines: 1,
                      softWrap: false,
                      style: axisStyle,
                    ),
                  ),
                ),
              ),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 24,
                  interval: 4,
                  getTitlesWidget: (value, meta) => SideTitleWidget(
                    meta: meta,
                    fitInside: SideTitleFitInsideData.fromTitleMeta(meta),
                    child: Text(
                      value == 0
                          ? 'hoje'
                          : _axisDate
                                .format(series[value.toInt()].$1)
                                .replaceAll('.', ''),
                      style: axisStyle,
                    ),
                  ),
                ),
              ),
            ),
            lineTouchData: LineTouchData(
              touchTooltipData: LineTouchTooltipData(
                fitInsideHorizontally: true,
                fitInsideVertically: true,
                getTooltipColor: (_) => scheme.inverseSurface,
                tooltipBorderRadius: BorderRadius.circular(8),
                getTooltipItems: (spots) => [
                  for (final spot in spots)
                    LineTooltipItem(
                      '${DateLabels.day(series[spot.spotIndex].$1)}\n',
                      theme.textTheme.labelSmall!.copyWith(
                        color: scheme.onInverseSurface,
                      ),
                      children: [
                        TextSpan(
                          text: CurrencyFormatter.format(
                            series[spot.spotIndex].$2,
                          ),
                          style: theme.textTheme.labelLarge!.copyWith(
                            color: scheme.onInverseSurface,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            lineBarsData: [
              LineChartBarData(
                spots: [
                  for (final (i, value) in values.indexed)
                    FlSpot(i.toDouble(), value),
                ],
                color: color,
                barWidth: 2.5,
                isStrokeCapRound: true,
                dotData: FlDotData(
                  checkToShowDot: (spot, _) => spot.x == series.length - 1,
                ),
                belowBarData: BarAreaData(
                  show: true,
                  color: color.withValues(alpha: 0.12),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
