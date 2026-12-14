import 'dart:async';

import 'package:desengastando/app/router.dart';
import 'package:desengastando/app/theme/app_colors.dart';
import 'package:desengastando/app/theme/app_theme.dart';
import 'package:desengastando/core/formatters/currency_formatter.dart';
import 'package:desengastando/core/widgets/empty_state.dart';
import 'package:desengastando/data/database/app_database.dart';
import 'package:desengastando/features/categories/presentation/category_icons.dart';
import 'package:desengastando/features/investments/data/investments_providers.dart';
import 'package:desengastando/features/investments/domain/investment_position.dart';
import 'package:desengastando/features/investments/domain/investment_rate.dart';
import 'package:desengastando/features/investments/presentation/form_parts.dart';
import 'package:desengastando/features/investments/presentation/investment_form_sheet.dart';
import 'package:desengastando/features/investments/presentation/rates_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Aba Investimentos: total estimado, taxas em uso e a lista por categoria.
class InvestmentsPage extends ConsumerStatefulWidget {
  const InvestmentsPage({super.key});

  @override
  ConsumerState<InvestmentsPage> createState() => _InvestmentsPageState();
}

class _InvestmentsPageState extends ConsumerState<InvestmentsPage> {
  @override
  void initState() {
    super.initState();
    // Em segundo plano: a tela já abre com as últimas taxas guardadas. As
    // próximas visitas à aba passam pelo AppShell.
    unawaited(ref.read(marketRatesServiceProvider).refresh());
  }

  Future<void> _forceRefresh() async {
    final messenger = ScaffoldMessenger.of(context);
    final failed = await ref
        .read(marketRatesServiceProvider)
        .refresh(force: true);
    if (!mounted) return;
    // A TR só existe no Banco Central e pesa pouco: não vale um aviso.
    final failedVisible = failed.where((key) => key.brasilApi != null);
    if (failedVisible.isEmpty) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text(
            'Não deu para atualizar as taxas. Valem as últimas guardadas.',
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final positions = ref.watch(positionsProvider);
    final hasAny = positions.value?.isNotEmpty ?? false;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Investimentos'),
        actions: [
          IconButton(
            tooltip: 'Categorias',
            icon: const Icon(Icons.category_outlined),
            onPressed: () => context.push(AppRoutes.categories),
          ),
        ],
      ),
      floatingActionButton: hasAny
          ? FloatingActionButton(
              heroTag: null,
              tooltip: 'Novo investimento',
              onPressed: () => InvestmentFormSheet.show(context),
              child: const Icon(Icons.add_rounded),
            )
          : null,
      body: positions.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) =>
            Center(child: Text('Erro ao carregar investimentos: $error')),
        data: (items) => items.isEmpty
            ? EmptyState(
                emoji: '🌱',
                title: 'Nenhum investimento ainda',
                message:
                    'Cadastre sua caixinha, CDB ou Tesouro e veja quanto '
                    'deve render.',
                action: FilledButton.icon(
                  onPressed: () => InvestmentFormSheet.show(context),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Novo investimento'),
                ),
              )
            : RefreshIndicator(
                onRefresh: _forceRefresh,
                child: _PortfolioList(positions: items),
              ),
      ),
    );
  }
}

class _PortfolioList extends StatelessWidget {
  const _PortfolioList({required this.positions});

  final List<InvestmentPosition> positions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final active = [
      for (final p in positions)
        if (!p.investment.archived) p,
    ];
    final archived = [
      for (final p in positions)
        if (p.investment.archived) p,
    ];
    // Já vêm na ordem das categorias.
    final groups = <int, (TransactionCategory, List<InvestmentPosition>)>{};
    for (final p in active) {
      (groups[p.category.id] ??= (p.category, [])).$2.add(p);
    }

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        16,
        8,
        16,
        96 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        _TotalCard(totals: PortfolioTotals.of(active)),
        const SizedBox(height: 12),
        const RatesCard(),
        for (final (category, items) in groups.values) ...[
          const SizedBox(height: 16),
          _CategoryCard(category: category, items: items),
        ],
        if (archived.isNotEmpty) ...[
          const SizedBox(height: 16),
          Card(
            clipBehavior: Clip.antiAlias,
            child: ExpansionTile(
              shape: const Border(),
              title: Text(
                archived.length == 1
                    ? '1 encerrado'
                    : '${archived.length} encerrados',
                style: theme.textTheme.titleSmall,
              ),
              children: [
                for (final p in archived)
                  Opacity(opacity: 0.6, child: _PositionTile(position: p)),
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        const MutedText(
          'Valores estimados com as taxas de hoje, sem IOF nem taxas da '
          'corretora. O extrato do banco é quem manda.',
        ),
      ],
    );
  }
}

class _TotalCard extends StatelessWidget {
  const _TotalCard({required this.totals});

  final PortfolioTotals totals;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.labelLarge?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    Widget stat(String label, String value, Color color) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: AppTheme.money(
                theme.textTheme.titleMedium,
              ).copyWith(color: color, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Total hoje (estimado)', style: muted),
            const SizedBox(height: 4),
            Text(
              CurrencyFormatter.format(totals.grossCents),
              key: const Key('portfolioTotal'),
              style: AppTheme.money(
                theme.textTheme.headlineMedium,
              ).copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 2),
            Text(
              '${CurrencyFormatter.format(totals.netCents)} líquido de IR',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                stat(
                  'Rendimento',
                  CurrencyFormatter.formatSigned(totals.gainCents),
                  totals.gainCents < 0
                      ? context.finance.expense
                      : context.finance.income,
                ),
                const SizedBox(width: 8),
                stat(
                  'Daqui a 12 meses',
                  CurrencyFormatter.format(totals.inOneYearCents),
                  context.finance.investment,
                ),
              ],
            ),
            if (totals.missingRates) ...[
              const SizedBox(height: 12),
              const MutedText(
                'Falta a taxa de mercado: alguns investimentos contam sem '
                'rendimento.',
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CategoryCard extends StatelessWidget {
  const _CategoryCard({required this.category, required this.items});

  final TransactionCategory category;
  final List<InvestmentPosition> items;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final total = PortfolioTotals.of(items).grossCents;
    final style = theme.textTheme.titleSmall?.copyWith(
      fontWeight: FontWeight.w700,
    );
    return Card(
      clipBehavior: Clip.antiAlias,
      // Cada investimento é um botão próprio para o leitor de tela.
      semanticContainer: false,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Row(
              children: [
                CategoryAvatar(category: category, radius: 16),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    category.name,
                    style: style,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  CurrencyFormatter.format(total),
                  style: AppTheme.money(style),
                ),
              ],
            ),
          ),
          for (final p in items) _PositionTile(position: p),
          const SizedBox(height: 4),
        ],
      ),
    );
  }
}

class _PositionTile extends StatelessWidget {
  const _PositionTile({required this.position});

  final InvestmentPosition position;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final investment = position.investment;
    final current = position.current;
    final gain = current?.grossGainCents ?? 0;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      title: Text(
        investment.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        [
          InvestmentRate.describe(investment.kind, investment.rateHundredths),
          if (position.isMatured) 'Vencido',
        ].join(' · '),
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            CurrencyFormatter.format(
              current?.grossCents ??
                  position.depositedCents - position.withdrawnCents,
            ),
            style: AppTheme.money(
              theme.textTheme.titleSmall,
            ).copyWith(fontWeight: FontWeight.w700),
          ),
          Text(
            current == null ? 'sem taxa' : CurrencyFormatter.formatSigned(gain),
            style: AppTheme.money(theme.textTheme.bodySmall).copyWith(
              color: gain == 0
                  ? theme.colorScheme.onSurfaceVariant
                  : gain < 0
                  ? context.finance.expense
                  : context.finance.income,
            ),
          ),
        ],
      ),
      onTap: () => context.push(AppRoutes.investment(investment.id)),
    );
  }
}
