import 'package:desengastando/data/database/app_database.dart';
import 'package:desengastando/features/investments/domain/investment_flow.dart';
import 'package:desengastando/features/recurrences/domain/recurrence_schedule.dart';
import 'package:desengastando/features/transactions/domain/transaction_type.dart';
import 'package:flutter/foundation.dart';

@immutable
class RecurrenceWithCategory {
  const RecurrenceWithCategory({
    required this.recurrence,
    required this.category,
    this.investmentName,
  });

  final Recurrence recurrence;
  final TransactionCategory category;

  /// Nome do investimento, quando é um aporte ou resgate fixo.
  final String? investmentName;

  String get title => switch (recurrence.description) {
    final text? when text.isNotEmpty => text,
    _ => investmentName ?? category.name,
  };

  /// Valor com sinal, do ponto de vista do saldo.
  int get signedCents => switch (category.type) {
    TransactionType.income => recurrence.amountCents,
    TransactionType.investment
        when recurrence.investmentFlow == InvestmentFlow.withdrawal =>
      recurrence.amountCents,
    _ => -recurrence.amountCents,
  };

  /// Data do próximo lançamento, a partir de hoje.
  DateTime nextDate({DateTime? today}) => RecurrenceSchedule.nextDate(
    recurrence.dayOfMonth,
    today ?? DateTime.now(),
  );

  @override
  bool operator ==(Object other) =>
      other is RecurrenceWithCategory &&
      other.recurrence == recurrence &&
      other.category == category &&
      other.investmentName == investmentName;

  @override
  int get hashCode => Object.hash(recurrence, category, investmentName);
}
