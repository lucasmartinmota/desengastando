import 'package:desengastando/core/date/year_month.dart';
import 'package:desengastando/core/formatters/cents_input_formatter.dart';
import 'package:desengastando/core/formatters/currency_formatter.dart';
import 'package:desengastando/core/formatters/date_labels.dart';
import 'package:desengastando/data/database/app_database.dart';
import 'package:desengastando/features/categories/data/categories_providers.dart';
import 'package:desengastando/features/categories/presentation/category_form_sheet.dart';
import 'package:desengastando/features/categories/presentation/category_icons.dart';
import 'package:desengastando/features/investments/data/investments_providers.dart';
import 'package:desengastando/features/investments/domain/investment_kind.dart';
import 'package:desengastando/features/investments/domain/investment_math.dart';
import 'package:desengastando/features/investments/domain/investment_rate.dart';
import 'package:desengastando/features/investments/presentation/form_parts.dart';
import 'package:desengastando/features/transactions/domain/transaction_type.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Cria (sem [initial]) ou edita um investimento. Ao criar, devolve o id.
class InvestmentFormSheet extends ConsumerStatefulWidget {
  const InvestmentFormSheet({this.initial, this.askInitial = true, super.key});

  final Investment? initial;

  /// Pergunta quanto já está aplicado. Desligado quando a tela é aberta de
  /// dentro de um lançamento, que já vai ser o aporte.
  final bool askInitial;

  static Future<int?> show(
    BuildContext context, {
    Investment? initial,
    bool askInitial = true,
  }) => showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) =>
        InvestmentFormSheet(initial: initial, askInitial: askInitial),
  );

  @override
  ConsumerState<InvestmentFormSheet> createState() =>
      _InvestmentFormSheetState();
}

class _InvestmentFormSheetState extends ConsumerState<InvestmentFormSheet> {
  late final TextEditingController _name;
  late final TextEditingController _rate;
  late final TextEditingController _amount;
  late InvestmentKind _kind;
  late bool _taxExempt;
  int? _categoryId;
  DateTime? _maturity;
  DateTime _since = DateTime.now().dateOnly;
  bool _saving = false;

  bool get _isEditing => widget.initial != null;
  int get _cents => CentsInputFormatter.parse(_amount.text);
  int? get _rateHundredths =>
      _kind.hasRate ? InvestmentRate.parse(_rate.text) : null;

  /// Até 1.000%: acima disso é erro de digitação.
  bool get _rateOk {
    if (!_kind.hasRate) return true;
    final rate = _rateHundredths;
    return rate != null && rate > 0 && rate <= 100000;
  }

  bool get _canSave =>
      _name.text.trim().isNotEmpty &&
      _categoryId != null &&
      _rateOk &&
      !_saving;

  /// A poupança é isenta por lei; "Outros" não tem estimativa de IR.
  bool get _effectiveExempt => switch (_kind) {
    InvestmentKind.savings => true,
    InvestmentKind.other => false,
    _ => _taxExempt,
  };

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    void refresh() => setState(() {});
    _name = TextEditingController(text: initial?.name ?? '')
      ..addListener(refresh);
    _rate = TextEditingController(
      text: initial == null
          ? '100'
          : InvestmentRate.toInput(initial.rateHundredths),
    )..addListener(refresh);
    _amount = TextEditingController()..addListener(refresh);
    _kind = initial?.kind ?? InvestmentKind.cdi;
    _taxExempt = initial?.taxExempt ?? false;
    _categoryId = initial?.categoryId;
    _maturity = initial?.maturity;
  }

  @override
  void dispose() {
    _name.dispose();
    _rate.dispose();
    _amount.dispose();
    super.dispose();
  }

  void _selectKind(InvestmentKind kind) {
    if (kind == _kind) return;
    setState(() => _kind = kind);
    // Cada tipo tem uma escala própria: 110 (% do CDI) não serve de taxa
    // prefixada.
    _rate.text = kind == InvestmentKind.cdi ? '100' : '';
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final dao = ref.read(investmentsDaoProvider);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final maturity = _kind.isPredictable ? _maturity : null;
    try {
      final initial = widget.initial;
      if (initial == null) {
        final id = await dao.createInvestment(
          InvestmentsCompanion.insert(
            name: _name.text.trim(),
            categoryId: _categoryId!,
            kind: _kind,
            rateHundredths: Value(_rateHundredths),
            taxExempt: Value(_effectiveExempt),
            maturity: Value(maturity),
          ),
          initialCents: _cents,
          initialDate: _since,
        );
        navigator.pop(id);
      } else {
        await dao.updateInvestment(
          initial.copyWith(
            name: _name.text.trim(),
            categoryId: _categoryId,
            kind: _kind,
            rateHundredths: Value(_rateHundredths),
            taxExempt: _effectiveExempt,
            maturity: Value(maturity),
          ),
        );
        navigator.pop(initial.id);
      }
    } on Exception {
      if (mounted) setState(() => _saving = false);
      messenger.showSnackBar(
        const SnackBar(content: Text('Não foi possível salvar')),
      );
    }
  }

  Future<void> _createCategory() async {
    final id = await CategoryFormSheet.show(
      context,
      type: TransactionType.investment,
    );
    if (id != null && mounted) setState(() => _categoryId = id);
  }

  Future<void> _pickMaturity() async {
    final today = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _maturity ?? DateTime(today.year + 1, today.month),
      firstDate: DateTime(2000),
      lastDate: DateTime(today.year + 50, 12, 31),
    );
    if (picked != null) setState(() => _maturity = picked.dateOnly);
  }

  Future<void> _pickSince() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _since,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
    );
    if (picked != null) setState(() => _since = picked.dateOnly);
  }

  /// "R$ 1.000,00 viram cerca de R$ 1.136,50 em 12 meses."
  String? _preview(MarketSnapshot market) {
    if (!_kind.isPredictable || !_rateOk) return null;
    final today = DateTime.now().dateOnly;
    final cents = _cents > 0 ? _cents : 100000;
    final value = InvestmentMath.valuate(
      terms: InvestmentTerms(
        kind: _kind,
        rateHundredths: _rateHundredths,
        taxExempt: _effectiveExempt,
      ),
      market: market,
      flows: [CashFlow(today, cents)],
      at: DateTime(today.year + 1, today.month, today.day),
    );
    if (value == null) {
      return 'Sem a taxa de mercado ainda: conecte à internet ou informe-a '
          'na aba Investimentos para ver a previsão.';
    }
    final net = _effectiveExempt
        ? 'isento de IR'
        : '${CurrencyFormatter.format(value.netCents)} já sem o IR';
    return '${CurrencyFormatter.format(cents)} viram cerca de '
        '${CurrencyFormatter.format(value.grossCents)} em 12 meses ($net), '
        'com as taxas de hoje.';
  }

  String? _marketHint(MarketSnapshot market) => switch (_kind) {
    InvestmentKind.cdi when market.cdiPercent != null =>
      'CDI hoje: ${InvestmentRate.percent(market.cdiPercent!)} a.a.',
    InvestmentKind.ipca when market.ipca12mPercent != null =>
      'IPCA dos últimos 12 meses: '
          '${InvestmentRate.percent(market.ipca12mPercent!)}',
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final market = ref.watch(marketSnapshotProvider);
    final categories =
        ref.watch(allCategoriesProvider(TransactionType.investment)).value ??
        const <TransactionCategory>[];
    final preview = _preview(market);

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    _isEditing ? 'Editar investimento' : 'Novo investimento',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    key: const Key('investmentNameField'),
                    controller: _name,
                    autofocus: !_isEditing,
                    maxLength: 60,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      labelText: 'Nome (ex.: Caixinha da viagem)',
                      counterText: '',
                    ),
                  ),
                  const FormSectionLabel('Categoria'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final category in categories)
                        if (!category.archived ||
                            category.id == widget.initial?.categoryId)
                          ChoiceChip(
                            showCheckmark: false,
                            avatar: Icon(
                              CategoryIcons.of(category.iconKey),
                              color: Color(category.color),
                              size: 18,
                            ),
                            label: Text(category.name),
                            selected: category.id == _categoryId,
                            onSelected: (_) =>
                                setState(() => _categoryId = category.id),
                          ),
                      ActionChip(
                        avatar: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Nova'),
                        tooltip: 'Nova categoria',
                        onPressed: _createCategory,
                      ),
                    ],
                  ),
                  const FormSectionLabel('Como rende'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final kind in InvestmentKind.values)
                        ChoiceChip(
                          label: Text(kind.label),
                          selected: kind == _kind,
                          onSelected: (_) => _selectKind(kind),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  MutedText(switch (_kind) {
                    InvestmentKind.cdi =>
                      'Caixinhas, CDB, LCI e LCA que pagam uma parte do CDI.',
                    InvestmentKind.prefixed =>
                      'Taxa combinada na hora: CDB pré, Tesouro Prefixado.',
                    InvestmentKind.ipca =>
                      'Inflação mais uma taxa fixa: Tesouro IPCA+.',
                    InvestmentKind.savings =>
                      'Rende uma vez por mês, no aniversário do depósito.',
                    InvestmentKind.other =>
                      'Ações, fundos, cripto... Sem previsão: você atualiza '
                          'o valor quando quiser.',
                  }),
                  if (_kind.hasRate) ...[
                    const SizedBox(height: 16),
                    TextField(
                      key: const Key('investmentRateField'),
                      controller: _rate,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp('[0-9.,]')),
                      ],
                      decoration: InputDecoration(
                        labelText: _kind.rateLabel,
                        suffixText: _kind == InvestmentKind.cdi
                            ? '% do CDI'
                            : '% a.a.',
                        helperText: _marketHint(market),
                        errorText: _rate.text.isNotEmpty && !_rateOk
                            ? 'Confira a taxa'
                            : null,
                      ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Isento de imposto de renda'),
                      subtitle: const Text('LCI, LCA, CRI, CRA...'),
                      value: _taxExempt,
                      onChanged: (value) => setState(() => _taxExempt = value),
                    ),
                  ],
                  if (_kind.hasRate) ...[
                    const FormSectionLabel('Vencimento (opcional)'),
                    Wrap(
                      spacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('Sem vencimento'),
                          selected: _maturity == null,
                          onSelected: (_) => setState(() => _maturity = null),
                        ),
                        ChoiceChip(
                          showCheckmark: false,
                          avatar: const Icon(
                            Icons.calendar_today_rounded,
                            size: 18,
                          ),
                          label: Text(
                            _maturity == null
                                ? 'Escolher data'
                                : DateLabels.day(_maturity!),
                          ),
                          selected: _maturity != null,
                          onSelected: (_) => _pickMaturity(),
                        ),
                      ],
                    ),
                  ],
                  if (!_isEditing && widget.askInitial) ...[
                    const FormSectionLabel('Já tem dinheiro nele? (opcional)'),
                    TextField(
                      key: const Key('investmentInitialField'),
                      controller: _amount,
                      keyboardType: TextInputType.number,
                      inputFormatters: [CentsInputFormatter()],
                      decoration: const InputDecoration(
                        labelText: 'Valor aplicado',
                        prefixText: r'R$ ',
                      ),
                    ),
                    if (_cents > 0) ...[
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: ActionChip(
                          avatar: const Icon(
                            Icons.calendar_today_rounded,
                            size: 18,
                          ),
                          label: Text(
                            'Aplicado em: ${DateLabels.day(_since)}',
                          ),
                          onPressed: _pickSince,
                        ),
                      ),
                      const SizedBox(height: 4),
                      MutedText(
                        'Conta como saída em '
                        '${DateLabels.month(YearMonth.fromDate(_since)).toLowerCase()}'
                        '. Se o dinheiro já estava lá, use a data em que você '
                        'aplicou.',
                      ),
                    ],
                  ],
                  if (preview != null) ...[
                    const SizedBox(height: 16),
                    _PreviewBox(preview),
                  ],
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: FilledButton(
              onPressed: _canSave ? _save : null,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
              ),
              child: Text(
                _isEditing ? 'Salvar alterações' : 'Criar investimento',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PreviewBox extends StatelessWidget {
  const _PreviewBox(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Icon(Icons.auto_graph_rounded, color: scheme.primary),
            const SizedBox(width: 12),
            Expanded(child: Text(text)),
          ],
        ),
      ),
    );
  }
}
