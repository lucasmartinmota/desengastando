import 'package:desengastando/data/database/app_database.dart';
import 'package:desengastando/features/categories/presentation/category_icons.dart';
import 'package:desengastando/features/investments/data/investments_providers.dart';
import 'package:desengastando/features/investments/domain/investment_flow.dart';
import 'package:desengastando/features/investments/presentation/form_parts.dart';
import 'package:desengastando/features/investments/presentation/investment_form_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Aplicar ou resgatar, e em qual investimento. Usado nos formulários de
/// lançamento e de lançamento fixo.
class InvestmentPicker extends ConsumerWidget {
  const InvestmentPicker({
    required this.selectedId,
    required this.flow,
    required this.onSelected,
    required this.onFlowChanged,
    super.key,
  });

  final int? selectedId;
  final InvestmentFlow flow;
  final ValueChanged<Investment> onSelected;
  final ValueChanged<InvestmentFlow> onFlowChanged;

  Future<void> _create(BuildContext context, WidgetRef ref) async {
    final dao = ref.read(investmentsDaoProvider);
    final id = await InvestmentFormSheet.show(context, askInitial: false);
    if (id == null) return;
    final created = await dao.getInvestment(id);
    if (context.mounted) onSelected(created);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final investments = ref.watch(investmentsProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const FormSectionLabel('O que você vai fazer'),
        SegmentedButton<InvestmentFlow>(
          key: const Key('flowSelector'),
          showSelectedIcon: false,
          segments: [
            for (final flow in InvestmentFlow.values)
              ButtonSegment(value: flow, label: Text(flow.label)),
          ],
          selected: {flow},
          onSelectionChanged: (selection) => onFlowChanged(selection.first),
        ),
        const FormSectionLabel('Qual investimento'),
        investments.when(
          data: (items) => Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final item in items)
                // O encerrado só aparece se for o do próprio lançamento.
                if (!item.investment.archived ||
                    item.investment.id == selectedId)
                  ChoiceChip(
                    showCheckmark: false,
                    avatar: Icon(
                      CategoryIcons.of(item.category.iconKey),
                      color: Color(item.category.color),
                      size: 18,
                    ),
                    label: Text(item.investment.name),
                    selected: item.investment.id == selectedId,
                    onSelected: (_) => onSelected(item.investment),
                  ),
              ActionChip(
                avatar: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Novo'),
                tooltip: 'Novo investimento',
                onPressed: () => _create(context, ref),
              ),
            ],
          ),
          loading: () => const LinearProgressIndicator(),
          error: (error, _) => Text('Erro ao carregar investimentos: $error'),
        ),
      ],
    );
  }
}
