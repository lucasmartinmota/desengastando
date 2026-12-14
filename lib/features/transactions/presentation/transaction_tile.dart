import 'package:desengastando/app/theme/app_colors.dart';
import 'package:desengastando/app/theme/app_theme.dart';
import 'package:desengastando/core/formatters/currency_formatter.dart';
import 'package:desengastando/features/categories/presentation/category_icons.dart';
import 'package:desengastando/features/transactions/domain/paid_status.dart';
import 'package:desengastando/features/transactions/domain/transaction_models.dart';
import 'package:flutter/material.dart';

class TransactionTile extends StatelessWidget {
  const TransactionTile({
    required this.item,
    required this.onTap,
    this.onTogglePaid,
    super.key,
  });

  final TransactionWithCategory item;
  final VoidCallback onTap;

  /// Marca/desmarca a despesa como paga (recebe o novo estado). Sem ele,
  /// ou em receitas, o botão de check não aparece.
  final ValueChanged<bool>? onTogglePaid;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final transaction = item.transaction;
    final category = item.category;

    final description = transaction.description;
    final hasDescription = description != null && description.isNotEmpty;
    final subtitle = [
      if (hasDescription) category.name,
      if (item.installmentLabel case final label?) 'Parcela $label',
      if (transaction.paymentMethod case final method?) method.label,
      if (item.isScheduled()) 'Previsto',
    ].join(' · ');
    final kindIcon = transaction.installmentPlanId != null
        ? Icons.credit_card_rounded
        : transaction.recurrenceId != null
        ? Icons.event_repeat_rounded
        : null;
    final kindLabel = transaction.installmentPlanId != null
        ? 'Parcelado'
        : 'Fixo';

    final overdueLabel = item.isOverdue()
        ? switch (PaidStatus.overdueDays(transaction.date)) {
            1 => 'Vencida ontem',
            final days => 'Vencida há $days dias',
          }
        : null;

    final signed = item.signedCents;
    final amountColor = signed < 0
        ? context.finance.expense
        : context.finance.income;

    return ListTile(
      onTap: onTap,
      leading: CategoryAvatar(category: category),
      title: Text(
        hasDescription ? description : category.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: subtitle.isEmpty && kindIcon == null && overdueLabel == null
          ? null
          : Text.rich(
              TextSpan(
                children: [
                  if (overdueLabel != null)
                    TextSpan(
                      text: subtitle.isEmpty && kindIcon == null
                          ? overdueLabel
                          : '$overdueLabel · ',
                      style: TextStyle(
                        color: context.finance.expense,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  if (kindIcon != null) ...[
                    WidgetSpan(
                      alignment: PlaceholderAlignment.middle,
                      child: Icon(
                        kindIcon,
                        size: 14,
                        color: theme.colorScheme.onSurfaceVariant,
                        semanticLabel: kindLabel,
                      ),
                    ),
                    TextSpan(text: subtitle.isEmpty ? ' $kindLabel' : ' '),
                  ],
                  TextSpan(text: subtitle),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            CurrencyFormatter.formatSigned(signed),
            style: AppTheme.money(
              theme.textTheme.titleSmall,
            ).copyWith(color: amountColor, fontWeight: FontWeight.w700),
          ),
          if (onTogglePaid != null && item.isExpense)
            _PaidButton(
              paid: item.isPaid,
              onPressed: () => onTogglePaid!(!item.isPaid),
            ),
        ],
      ),
    );
  }
}

class _PaidButton extends StatelessWidget {
  const _PaidButton({required this.paid, required this.onPressed});

  final bool paid;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: paid ? 'Desmarcar pagamento' : 'Marcar como paga',
      onPressed: onPressed,
      icon: paid
          ? Icon(Icons.check_circle_rounded, color: scheme.primary)
          : Icon(
              Icons.radio_button_unchecked_rounded,
              color: scheme.outline,
            ),
    );
  }
}
