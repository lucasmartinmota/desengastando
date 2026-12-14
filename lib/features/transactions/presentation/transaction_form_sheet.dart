import 'package:desengastando/app/theme/app_colors.dart';
import 'package:desengastando/app/theme/app_theme.dart';
import 'package:desengastando/core/date/year_month.dart';
import 'package:desengastando/core/formatters/cents_input_formatter.dart';
import 'package:desengastando/core/formatters/currency_formatter.dart';
import 'package:desengastando/core/formatters/date_labels.dart';
import 'package:desengastando/data/database/app_database.dart';
import 'package:desengastando/features/budgets/data/budgets_providers.dart';
import 'package:desengastando/features/budgets/domain/budget_progress.dart';
import 'package:desengastando/features/categories/data/categories_providers.dart';
import 'package:desengastando/features/categories/presentation/category_form_sheet.dart';
import 'package:desengastando/features/categories/presentation/category_icons.dart';
import 'package:desengastando/features/investments/domain/investment_flow.dart';
import 'package:desengastando/features/investments/presentation/investment_picker.dart';
import 'package:desengastando/features/recurrences/data/recurrences_providers.dart';
import 'package:desengastando/features/transactions/data/transactions_providers.dart';
import 'package:desengastando/features/transactions/domain/installments.dart';
import 'package:desengastando/features/transactions/domain/paid_status.dart';
import 'package:desengastando/features/transactions/domain/payment_method.dart';
import 'package:desengastando/features/transactions/domain/transaction_models.dart';
import 'package:desengastando/features/transactions/domain/transaction_type.dart';
import 'package:desengastando/features/transactions/presentation/delete_with_undo.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Como o lançamento novo se repete.
enum _Mode { single, fixed, installments }

/// Formulário de lançamento em bottom sheet: criar (sem [initial]) ou editar.
///
/// Pensado para registro rápido: o valor já abre focado, "Hoje" vem
/// selecionado e só valor + categoria são obrigatórios.
class TransactionFormSheet extends ConsumerStatefulWidget {
  const TransactionFormSheet({
    this.initial,
    this.investment,
    this.flow = InvestmentFlow.deposit,
    super.key,
  });

  final TransactionWithCategory? initial;

  /// Ao criar a partir de um investimento: já abre com ele escolhido.
  final Investment? investment;
  final InvestmentFlow flow;

  static Future<void> show(
    BuildContext context, {
    TransactionWithCategory? initial,
    Investment? investment,
    InvestmentFlow flow = InvestmentFlow.deposit,
  }) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    // Cobre a barra de abas (o navigator da aba fica abaixo dela).
    useRootNavigator: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => TransactionFormSheet(
      initial: initial,
      investment: investment,
      flow: flow,
    ),
  );

  @override
  ConsumerState<TransactionFormSheet> createState() =>
      _TransactionFormSheetState();
}

class _TransactionFormSheetState extends ConsumerState<TransactionFormSheet> {
  late TransactionType _type;
  late final TextEditingController _amount;
  late final TextEditingController _description;
  int? _categoryId;
  int? _investmentId;
  late InvestmentFlow _flow;
  late DateTime _date;
  PaymentMethod? _paymentMethod;
  _Mode _mode = _Mode.single;
  int _installmentCount = 2;

  /// "Já paguei" escolhido à mão; nulo = segue a data (hoje ou antes:
  /// paga; futura: não paga).
  bool? _paidChoice;

  /// No parcelado: o valor digitado é o total (true) ou o de cada parcela.
  bool _amountIsTotal = true;
  bool _saving = false;

  bool get _isEditing => widget.initial != null;
  bool get _paid => _paidChoice ?? PaidStatus.paidByDefault(_date);
  int get _cents => CentsInputFormatter.parse(_amount.text);
  bool get _isInvestment => _type == TransactionType.investment;
  bool get _canSave =>
      _cents > 0 &&
      _categoryId != null &&
      (!_isInvestment || _investmentId != null) &&
      !_saving;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    _type =
        initial?.category.type ??
        (widget.investment == null
            ? TransactionType.expense
            : TransactionType.investment);
    _amount = TextEditingController(
      text: CentsInputFormatter.format(initial?.transaction.amountCents ?? 0),
    )..addListener(() => setState(() {}));
    _description = TextEditingController(
      text: initial?.transaction.description ?? '',
    );
    _categoryId = initial?.category.id ?? widget.investment?.categoryId;
    _investmentId = initial?.transaction.investmentId ?? widget.investment?.id;
    _flow = initial?.transaction.investmentFlow ?? widget.flow;
    _date = (initial?.transaction.date ?? DateTime.now()).dateOnly;
    _paymentMethod = initial?.transaction.paymentMethod;
    if (initial != null) _paidChoice = initial.isPaid;
  }

  /// Data de pagamento (ou de efetivação) a gravar: receitas não usam; ao
  /// editar o que já estava pago, mantém a data original.
  DateTime? get _paidAt {
    if (_type == TransactionType.income || !_paid) return null;
    final initial = widget.initial?.transaction;
    // Investimento rende a partir da efetivação: mudou a data, muda ela.
    if (_isInvestment && initial?.date.dateOnly != _date) {
      return PaidStatus.paidAtFor(_date);
    }
    return initial?.paidAt ?? PaidStatus.paidAtFor(_date);
  }

  @override
  void dispose() {
    _amount.dispose();
    _description.dispose();
    super.dispose();
  }

  /// Inclui a categoria original ao editar, mesmo que tenha sido arquivada.
  List<TransactionCategory> _withInitial(List<TransactionCategory> active) {
    final category = widget.initial?.category;
    if (category == null ||
        category.type != _type ||
        active.any((c) => c.id == category.id)) {
      return active;
    }
    return [category, ...active];
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final dao = ref.read(transactionsDaoProvider);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final onSnackBar = Theme.of(context).colorScheme.onInverseSurface;
    final text = _description.text.trim();
    final description = Value(text.isEmpty ? null : text);

    // Orçamento antes e depois do lançamento: só avisa se ele subiu de faixa.
    final budgets = ref.read(budgetsDaoProvider);
    final categoryId = _categoryId!;
    final month = YearMonth.fromDate(_date);
    final isExpense = _type == TransactionType.expense;

    try {
      final before = isExpense
          ? await budgets.getProgress(categoryId, month)
          : null;
      final initial = widget.initial;
      if (initial == null) {
        final entry = TransactionsCompanion.insert(
          amountCents: _cents,
          date: _date,
          categoryId: categoryId,
          description: description,
          paymentMethod: Value(_isInvestment ? null : _paymentMethod),
          paidAt: Value(_paidAt),
          investmentId: Value(_isInvestment ? _investmentId : null),
          investmentFlow: Value(_isInvestment ? _flow : null),
        );
        switch (_mode) {
          case _Mode.single:
            await dao.addTransaction(entry);
          case _Mode.fixed:
            await ref.read(recurrencesDaoProvider).addRepeating(entry);
          case _Mode.installments:
            await dao.addInstallments(
              entry,
              count: _installmentCount,
              totalCents: _installmentsTotal,
            );
        }
      } else {
        await dao.updateTransaction(
          initial.transaction.copyWith(
            amountCents: _cents,
            date: _date,
            categoryId: categoryId,
            description: description,
            paymentMethod: Value(_isInvestment ? null : _paymentMethod),
            paidAt: Value(_paidAt),
            investmentId: Value(_isInvestment ? _investmentId : null),
            investmentFlow: Value(_isInvestment ? _flow : null),
          ),
        );
      }
      final alert = before == null
          ? null
          : budgetAlert(
              before: before,
              after: await budgets.getProgress(categoryId, month),
            );
      navigator.pop();
      if (alert != null) {
        messenger.showSnackBar(
          SnackBar(
            content: Row(
              children: [
                Icon(Icons.warning_amber_rounded, color: onSnackBar),
                const SizedBox(width: 12),
                Expanded(child: Text(alert)),
              ],
            ),
          ),
        );
      }
    } on Exception {
      if (mounted) setState(() => _saving = false);
      messenger.showSnackBar(
        const SnackBar(content: Text('Não foi possível salvar o lançamento')),
      );
    }
  }

  String get _paidHint {
    if (_isInvestment) {
      return switch ((_flow, _paid)) {
        (InvestmentFlow.deposit, true) => 'Já sai do saldo atual.',
        (InvestmentFlow.withdrawal, true) => 'Já volta para o saldo atual.',
        (_, false) => 'Não mexe no saldo até você marcar.',
      };
    }
    if (_paid) {
      return _mode == _Mode.installments && !_isEditing
          ? 'Vale para a 1ª parcela; as próximas ficam a pagar.'
          : 'Já sai do saldo atual.';
    }
    return PaidStatus.isOverdue(date: _date, paidAt: null)
        ? 'Fica como vencida até você marcar.'
        : 'Fica em "Falta pagar" até você marcar.';
  }

  int get _installmentsTotal =>
      _amountIsTotal ? _cents : _cents * _installmentCount;

  /// "10x de R$ 120,00 · última em ago. de 2027"
  String get _installmentsSummary {
    final amounts = Installments.split(_installmentsTotal, _installmentCount);
    final last = Installments.dates(_date, _installmentCount).last;
    final each = amounts.toSet().length == 1
        ? CurrencyFormatter.format(amounts.last)
        : '${CurrencyFormatter.format(amounts.first)} + '
              '${_installmentCount - 1}x de '
              '${CurrencyFormatter.format(amounts.last)}';
    final lastLabel = DateLabels.month(YearMonth.fromDate(last)).toLowerCase();
    return amounts.toSet().length == 1
        ? '${_installmentCount}x de $each · última em $lastLabel'
        : '$each · última em $lastLabel';
  }

  Future<void> _delete() async {
    final transaction = widget.initial!.transaction;
    final planId = transaction.installmentPlanId;
    final number = transaction.installmentNumber;
    if (planId != null && number != null) {
      return _deleteInstallment(planId, number);
    }
    final navigator = Navigator.of(context);
    await deleteTransactionWithUndo(
      messenger: ScaffoldMessenger.of(context),
      dao: ref.read(transactionsDaoProvider),
      transaction: widget.initial!.transaction,
    );
    navigator.pop();
  }

  /// Parcela: apagar só ela ou ela e as próximas (compra devolvida/quitada).
  Future<void> _deleteInstallment(int planId, int number) async {
    final plan = await ref
        .read(transactionsDaoProvider)
        .getInstallmentPlan(planId);
    if (!mounted) return;
    final count = plan?.count;
    final choice = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          count == null
              ? 'Excluir parcela?'
              : 'Excluir parcela $number de $count?',
        ),
        content: const Text(
          'Se a compra foi devolvida ou quitada, dá para apagar também as '
          'parcelas seguintes.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Só esta'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Esta e as próximas'),
          ),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final dao = ref.read(transactionsDaoProvider);
    if (choice) {
      final removed = await dao.deleteInstallmentsFrom(planId, number);
      navigator.pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            removed == 1 ? '1 parcela excluída' : '$removed parcelas excluídas',
          ),
        ),
      );
    } else {
      await deleteTransactionWithUndo(
        messenger: messenger,
        dao: dao,
        transaction: widget.initial!.transaction,
      );
      navigator.pop();
    }
  }

  /// Cria uma categoria sem sair do lançamento e já a deixa selecionada.
  Future<void> _createCategory() async {
    final id = await CategoryFormSheet.show(context, type: _type);
    if (id != null && mounted) setState(() => _categoryId = id);
  }

  Future<void> _pickDate() async {
    final today = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(today.year + 1, 12, 31),
    );
    if (picked != null) setState(() => _date = picked.dateOnly);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final amountStyle = AppTheme.money(theme.textTheme.headlineMedium).copyWith(
      fontWeight: FontWeight.w800,
      color: _type.colorOf(context),
    );
    final categories = ref.watch(activeCategoriesProvider(_type));

    // Campos rolam; o botão fica fixo no rodapé, sempre alcançável mesmo
    // com o teclado aberto (registro rápido sem precisar rolar).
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
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _isEditing ? 'Editar lançamento' : 'Novo lançamento',
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (_isEditing)
                        IconButton(
                          tooltip: 'Excluir',
                          color: context.finance.expense,
                          icon: const Icon(Icons.delete_outline_rounded),
                          onPressed: _delete,
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  SegmentedButton<TransactionType>(
                    // Três nomes longos: sem o ✓ para caber numa linha.
                    showSelectedIcon: false,
                    segments: [
                      for (final type in TransactionType.values)
                        // Parcela não vira investimento.
                        if (type != TransactionType.investment ||
                            widget.initial?.transaction.installmentPlanId ==
                                null)
                          ButtonSegment(
                            value: type,
                            label: Text(
                              type.label,
                              maxLines: 1,
                              softWrap: false,
                            ),
                          ),
                    ],
                    selected: {_type},
                    onSelectionChanged: (selection) => setState(() {
                      _type = selection.first;
                      _categoryId = null;
                      _investmentId = null;
                      if (_isInvestment && _mode == _Mode.installments) {
                        _mode = _Mode.single;
                      }
                    }),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    key: const Key('amountField'),
                    controller: _amount,
                    autofocus: !_isEditing,
                    keyboardType: TextInputType.number,
                    inputFormatters: [CentsInputFormatter()],
                    style: amountStyle,
                    decoration: InputDecoration(
                      prefixText: r'R$ ',
                      prefixStyle: amountStyle,
                      hintText: '0,00',
                      hintStyle: amountStyle.copyWith(
                        color: theme.colorScheme.outlineVariant,
                      ),
                      filled: false,
                      border: InputBorder.none,
                    ),
                  ),
                  if (_isInvestment)
                    InvestmentPicker(
                      selectedId: _investmentId,
                      flow: _flow,
                      onFlowChanged: (flow) => setState(() => _flow = flow),
                      onSelected: (investment) => setState(() {
                        _investmentId = investment.id;
                        _categoryId = investment.categoryId;
                      }),
                    )
                  else ...[
                    const _SectionLabel('Categoria'),
                    categories.when(
                      data: (items) => Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final category in _withInitial(items))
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
                      loading: () => const LinearProgressIndicator(),
                      error: (error, _) =>
                          Text('Erro ao carregar categorias: $error'),
                    ),
                  ],
                  const _SectionLabel('Data'),
                  _DateChips(
                    date: _date,
                    onSelected: (date) => setState(() => _date = date),
                    onPickOther: _pickDate,
                  ),
                  if (_type != TransactionType.income)
                    SwitchListTile(
                      key: const Key('paidSwitch'),
                      contentPadding: EdgeInsets.zero,
                      title: Text(_isInvestment ? 'Efetivado' : 'Já paguei'),
                      subtitle: Text(_paidHint),
                      value: _paid,
                      onChanged: (value) => setState(() => _paidChoice = value),
                    ),
                  if (!_isEditing) ...[
                    const _SectionLabel('Repetição'),
                    SegmentedButton<_Mode>(
                      key: const Key('modeSelector'),
                      showSelectedIcon: false,
                      segments: [
                        const ButtonSegment(
                          value: _Mode.single,
                          label: Text('Único'),
                        ),
                        const ButtonSegment(
                          value: _Mode.fixed,
                          icon: Icon(Icons.event_repeat_rounded),
                          label: Text('Fixo'),
                        ),
                        if (!_isInvestment)
                          const ButtonSegment(
                            value: _Mode.installments,
                            icon: Icon(Icons.credit_card_rounded),
                            label: Text('Parcelado'),
                          ),
                      ],
                      selected: {_mode},
                      onSelectionChanged: (selection) =>
                          setState(() => _mode = selection.first),
                    ),
                    const SizedBox(height: 8),
                    if (_mode == _Mode.fixed)
                      _Hint(
                        'Lançado todo dia ${_date.day}, já nos próximos '
                        '12 meses. Gerencie em Lançamentos fixos.',
                      )
                    else if (_mode == _Mode.installments) ...[
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<int>(
                              key: const Key('installmentCountField'),
                              initialValue: _installmentCount,
                              decoration: const InputDecoration(
                                labelText: 'Parcelas',
                              ),
                              items: [
                                for (
                                  var n = Installments.minCount;
                                  n <= Installments.maxCount;
                                  n++
                                )
                                  DropdownMenuItem(
                                    value: n,
                                    child: Text('${n}x'),
                                  ),
                              ],
                              onChanged: (n) => setState(
                                () =>
                                    _installmentCount = n ?? _installmentCount,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          SegmentedButton<bool>(
                            showSelectedIcon: false,
                            segments: const [
                              ButtonSegment(value: true, label: Text('Total')),
                              ButtonSegment(
                                value: false,
                                label: Text('Parcela'),
                              ),
                            ],
                            selected: {_amountIsTotal},
                            onSelectionChanged: (selection) => setState(
                              () => _amountIsTotal = selection.first,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      _Hint(
                        _cents == 0
                            ? (_amountIsTotal
                                  ? 'Digite o valor total da compra.'
                                  : 'Digite o valor de cada parcela.')
                            : _installmentsSummary,
                      ),
                    ],
                  ] else if (widget.initial!.installmentLabel case final label?)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: _Hint(
                        'Parcela $label: mudanças aqui valem só para esta '
                        'parcela.',
                        icon: Icons.credit_card_rounded,
                      ),
                    )
                  else if (widget.initial!.transaction.recurrenceId != null)
                    const Padding(
                      padding: EdgeInsets.only(top: 12),
                      child: _Hint(
                        'Lançamento fixo: mudanças aqui valem só para este '
                        'mês. Para mudar todos, use Lançamentos fixos.',
                        icon: Icons.event_repeat_rounded,
                      ),
                    ),
                  if (!_isInvestment) ...[
                    const _SectionLabel('Forma de pagamento (opcional)'),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final method in PaymentMethod.values)
                          ChoiceChip(
                            label: Text(method.label),
                            selected: _paymentMethod == method,
                            onSelected: (selected) => setState(
                              () => _paymentMethod = selected ? method : null,
                            ),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 20),
                  TextField(
                    controller: _description,
                    maxLength: 120,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      labelText: 'Descrição (opcional)',
                      counterText: '',
                    ),
                  ),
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
              child: Text(_isEditing ? 'Salvar alterações' : 'Adicionar'),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: Text(
        text,
        style: theme.textTheme.labelLarge?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _DateChips extends StatelessWidget {
  const _DateChips({
    required this.date,
    required this.onSelected,
    required this.onPickOther,
  });

  final DateTime date;
  final ValueChanged<DateTime> onSelected;
  final VoidCallback onPickOther;

  @override
  Widget build(BuildContext context) {
    final today = DateTime.now().dateOnly;
    final yesterday = DateTime(today.year, today.month, today.day - 1);
    final isOther = date != today && date != yesterday;

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        ChoiceChip(
          label: const Text('Hoje'),
          selected: date == today,
          onSelected: (_) => onSelected(today),
        ),
        ChoiceChip(
          label: const Text('Ontem'),
          selected: date == yesterday,
          onSelected: (_) => onSelected(yesterday),
        ),
        ChoiceChip(
          showCheckmark: false,
          avatar: const Icon(Icons.calendar_today_rounded, size: 18),
          label: Text(isOther ? DateLabels.day(date) : 'Outra data'),
          selected: isOther,
          onSelected: (_) => onPickOther(),
        ),
      ],
    );
  }
}

/// Texto de apoio discreto, com ícone opcional.
class _Hint extends StatelessWidget {
  const _Hint(this.text, {this.icon});

  final String text;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    final label = Text(
      text,
      style: theme.textTheme.bodySmall?.copyWith(color: color),
    );
    if (icon == null) return label;
    return Row(
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 8),
        Expanded(child: label),
      ],
    );
  }
}
