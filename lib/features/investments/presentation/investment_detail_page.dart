import 'package:desengastando/app/theme/app_colors.dart';
import 'package:desengastando/app/theme/app_theme.dart';
import 'package:desengastando/core/formatters/cents_input_formatter.dart';
import 'package:desengastando/core/formatters/currency_formatter.dart';
import 'package:desengastando/core/formatters/date_labels.dart';
import 'package:desengastando/features/categories/presentation/category_icons.dart';
import 'package:desengastando/features/investments/data/investments_providers.dart';
import 'package:desengastando/features/investments/domain/investment_flow.dart';
import 'package:desengastando/features/investments/domain/investment_math.dart';
import 'package:desengastando/features/investments/domain/investment_position.dart';
import 'package:desengastando/features/investments/domain/investment_rate.dart';
import 'package:desengastando/features/investments/presentation/form_parts.dart';
import 'package:desengastando/features/investments/presentation/investment_form_sheet.dart';
import 'package:desengastando/features/investments/presentation/projection_chart.dart';
import 'package:desengastando/features/transactions/data/transactions_providers.dart';
import 'package:desengastando/features/transactions/domain/transaction_models.dart';
import 'package:desengastando/features/transactions/presentation/toggle_paid_with_undo.dart';
import 'package:desengastando/features/transactions/presentation/transaction_form_sheet.dart';
import 'package:desengastando/features/transactions/presentation/transaction_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum _Action { archive, delete }

/// Um investimento: quanto vale, quanto deve valer e os movimentos dele.
class InvestmentDetailPage extends ConsumerWidget {
  const InvestmentDetailPage({required this.id, super.key});

  final int id;

  Future<void> _toggleArchived(
    BuildContext context,
    WidgetRef ref,
    InvestmentPosition position,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final archive = !position.investment.archived;
    await ref.read(investmentsDaoProvider).setArchived(id, archived: archive);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            archive
                ? 'Encerrado. Os aportes fixos dele foram pausados.'
                : 'Reativado. Se tinha aporte fixo, reative em Lançamentos '
                      'fixos.',
          ),
        ),
      );
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    InvestmentPosition position,
  ) async {
    final count = position.movements.length;
    final navigator = Navigator.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Excluir "${position.investment.name}"?'),
        content: Text(
          count == 0
              ? 'Não dá para desfazer.'
              : 'Apaga também ${count == 1 ? 'o movimento' : 'os $count '
                              'movimentos'} dele, e o saldo dos meses muda. Para '
                    'só tirar da lista e manter o histórico, use Encerrar. '
                    'Não dá para desfazer.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Excluir'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final dao = ref.read(investmentsDaoProvider);
    navigator.pop();
    await dao.deleteInvestment(id);
  }

  Future<void> _updateValue(
    BuildContext context,
    WidgetRef ref,
    InvestmentPosition position,
  ) async {
    final cents = await showDialog<int>(
      context: context,
      builder: (_) =>
          _ValueDialog(initialCents: position.current?.grossCents ?? 0),
    );
    if (cents == null || !context.mounted) return;
    await ref.read(investmentsDaoProvider).setManualValue(id, cents);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final positions = ref.watch(positionsProvider);
    final position = positions.value
        ?.where((p) => p.investment.id == id)
        .firstOrNull;
    if (position == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: positions.isLoading
              ? const CircularProgressIndicator()
              : const Text('Investimento não encontrado'),
        ),
      );
    }
    final investment = position.investment;

    return Scaffold(
      appBar: AppBar(
        title: Text(investment.name, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: 'Editar',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () =>
                InvestmentFormSheet.show(context, initial: investment),
          ),
          PopupMenuButton<_Action>(
            tooltip: 'Mais opções',
            onSelected: (action) => switch (action) {
              _Action.archive => _toggleArchived(context, ref, position),
              _Action.delete => _delete(context, ref, position),
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: _Action.archive,
                child: Text(investment.archived ? 'Reativar' : 'Encerrar'),
              ),
              const PopupMenuItem(
                value: _Action.delete,
                child: Text('Excluir'),
              ),
            ],
          ),
        ],
      ),
      bottomNavigationBar: investment.archived
          ? null
          : SafeArea(
              minimum: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Row(
                children: [
                  for (final flow in InvestmentFlow.values) ...[
                    if (flow != InvestmentFlow.values.first)
                      const SizedBox(width: 12),
                    Expanded(
                      child: _FlowButton(
                        flow: flow,
                        onPressed: () => TransactionFormSheet.show(
                          context,
                          investment: investment,
                          flow: flow,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          8,
          16,
          24 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          _ValueCard(
            position: position,
            onUpdateValue: investment.kind.isPredictable
                ? null
                : () => _updateValue(context, ref, position),
          ),
          if (investment.kind.isPredictable &&
              !position.isMatured &&
              position.current != null &&
              position.movements.isNotEmpty) ...[
            const SizedBox(height: 16),
            _ProjectionCard(position: position),
          ],
          const SizedBox(height: 16),
          _MovementsCard(position: position),
        ],
      ),
    );
  }
}

class _FlowButton extends StatelessWidget {
  const _FlowButton({required this.flow, required this.onPressed});

  final InvestmentFlow flow;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    const size = Size.fromHeight(52);
    return switch (flow) {
      InvestmentFlow.deposit => FilledButton.icon(
        onPressed: onPressed,
        style: FilledButton.styleFrom(minimumSize: size),
        icon: const Icon(Icons.add_rounded),
        label: Text(flow.label),
      ),
      InvestmentFlow.withdrawal => OutlinedButton.icon(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(minimumSize: size),
        icon: const Icon(Icons.arrow_outward_rounded),
        label: Text(flow.label),
      ),
    };
  }
}

class _ValueCard extends StatelessWidget {
  const _ValueCard({required this.position, this.onUpdateValue});

  final InvestmentPosition position;

  /// Só em "Outros".
  final VoidCallback? onUpdateValue;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final investment = position.investment;
    final current = position.current;
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final maturity = investment.maturity;
    final maturityLabel = maturity == null
        ? null
        : '${position.isMatured ? 'venceu' : 'vence'} '
              '${DateLabels.day(maturity).toLowerCase()}';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CategoryAvatar(category: position.category),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        InvestmentRate.describe(
                          investment.kind,
                          investment.rateHundredths,
                        ),
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        [
                          position.category.name,
                          if (investment.taxExempt) 'isento de IR',
                          ?maturityLabel,
                          if (investment.archived) 'encerrado',
                        ].join(' · '),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (current == null) ...[
              Text('Sem a taxa de mercado', style: theme.textTheme.titleMedium),
              const SizedBox(height: 4),
              const MutedText(
                'Conecte à internet ou digite a taxa na aba Investimentos '
                'para ver quanto ele vale.',
              ),
            ] else ...[
              Text(
                investment.kind.isPredictable
                    ? 'Vale hoje (estimado)'
                    : 'Vale hoje',
                style: muted,
              ),
              Text(
                CurrencyFormatter.format(current.grossCents),
                key: const Key('currentValue'),
                style: AppTheme.money(
                  theme.textTheme.headlineMedium,
                ).copyWith(fontWeight: FontWeight.w800),
              ),
              if (current.taxCents > 0)
                Text(
                  '${CurrencyFormatter.format(current.netCents)} líquido de IR',
                  style: muted,
                ),
            ],
            const SizedBox(height: 12),
            _Line('Aportes', CurrencyFormatter.format(position.depositedCents)),
            if (position.withdrawnCents > 0)
              _Line(
                'Resgates',
                CurrencyFormatter.format(position.withdrawnCents),
              ),
            if (current != null) ...[
              _Line(
                'Rendimento',
                CurrencyFormatter.formatSigned(current.grossGainCents),
                color: current.grossGainCents < 0
                    ? context.finance.expense
                    : context.finance.income,
              ),
              if (current.taxCents > 0)
                _Line(
                  'IR se resgatar hoje',
                  CurrencyFormatter.formatSigned(-current.taxCents),
                ),
            ],
            if (onUpdateValue != null) ...[
              const SizedBox(height: 12),
              FilledButton.tonalIcon(
                onPressed: onUpdateValue,
                icon: const Icon(Icons.edit_rounded),
                label: const Text('Atualizar valor'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.value, {this.color});

  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Text(
            value,
            style: AppTheme.money(
              theme.textTheme.bodyMedium,
            ).copyWith(fontWeight: FontWeight.w700, color: color),
          ),
        ],
      ),
    );
  }
}

class _ProjectionCard extends StatelessWidget {
  const _ProjectionCard({required this.position});

  final InvestmentPosition position;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final today = position.today;
    final maturity = position.investment.maturity;
    DateTime inMonths(int n) =>
        DateTime(today.year, today.month + n, today.day);

    final steps = <(String, DateTime)>[
      for (final (label, date) in [
        ('1 mês', inMonths(1)),
        ('6 meses', inMonths(6)),
        ('12 meses', inMonths(12)),
      ])
        if (maturity == null || date.isBefore(maturity)) (label, date),
      if (maturity != null) ('Vencimento', maturity),
    ];
    final hasPlanned = position.movements.any(
      (t) =>
          t.paidAt == null &&
          t.date.isAfter(today) &&
          !t.date.isAfter(steps.last.$2),
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Previsão',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            if (position.projectedAt(steps.last.$2) == null) ...[
              const SizedBox(height: 8),
              const MutedText(
                'Falta a taxa de mercado. Conecte à internet ou digite a '
                'taxa na aba Investimentos.',
              ),
            ] else ...[
              const SizedBox(height: 16),
              ProjectionChart(position: position, end: steps.last.$2),
              const SizedBox(height: 12),
              for (final (label, date) in steps)
                if (position.projectedAt(date) case final value?)
                  _ProjectionRow(
                    label: label,
                    date: date,
                    value: value,
                  ),
              const SizedBox(height: 8),
              MutedText(
                'Estimativa com as taxas de hoje'
                '${hasPlanned ? ', contando os aportes já previstos' : ''}. '
                'Não considera IOF nem taxas da corretora.',
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ProjectionRow extends StatelessWidget {
  const _ProjectionRow({
    required this.label,
    required this.date,
    required this.value,
  });

  final String label;
  final DateTime date;
  final Valuation value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: theme.textTheme.bodyLarge),
                MutedText(DateLabels.day(date)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  CurrencyFormatter.format(value.grossCents),
                  style: AppTheme.money(
                    theme.textTheme.bodyLarge,
                  ).copyWith(fontWeight: FontWeight.w700),
                ),
                if (value.taxCents > 0)
                  MutedText(
                    '${CurrencyFormatter.format(value.netCents)} líquido',
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MovementsCard extends ConsumerWidget {
  const _MovementsCard({required this.position});

  final InvestmentPosition position;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final movements = position.movements;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text(
              'Aportes e resgates',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (movements.isEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: MutedText(
                'Nada ainda. Toque em Aplicar para registrar o primeiro '
                'aporte.',
              ),
            ),
          for (final t in movements)
            if (TransactionWithCategory(
                  transaction: t,
                  category: position.category,
                  investmentName: position.investment.name,
                )
                case final item)
              TransactionTile(
                item: item,
                insideInvestment: true,
                onTap: () => TransactionFormSheet.show(context, initial: item),
                onTogglePaid: (paid) => togglePaidWithUndo(
                  messenger: ScaffoldMessenger.of(context),
                  dao: ref.read(transactionsDaoProvider),
                  transaction: t,
                  paid: paid,
                ),
              ),
        ],
      ),
    );
  }
}

class _ValueDialog extends StatefulWidget {
  const _ValueDialog({required this.initialCents});

  final int initialCents;

  @override
  State<_ValueDialog> createState() => _ValueDialogState();
}

class _ValueDialogState extends State<_ValueDialog> {
  late final _amount = TextEditingController(
    text: CentsInputFormatter.format(widget.initialCents),
  );

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Quanto vale hoje?'),
    content: TextField(
      key: const Key('manualValueField'),
      controller: _amount,
      autofocus: true,
      keyboardType: TextInputType.number,
      inputFormatters: [CentsInputFormatter()],
      decoration: const InputDecoration(prefixText: r'R$ ', hintText: '0,00'),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancelar'),
      ),
      FilledButton(
        onPressed: () =>
            Navigator.pop(context, CentsInputFormatter.parse(_amount.text)),
        child: const Text('Salvar'),
      ),
    ],
  );
}
