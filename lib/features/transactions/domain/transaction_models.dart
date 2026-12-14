import 'package:desengastando/core/date/year_month.dart';
import 'package:desengastando/data/database/app_database.dart';
import 'package:desengastando/features/transactions/domain/paid_status.dart';
import 'package:desengastando/features/transactions/domain/transaction_type.dart';
import 'package:flutter/foundation.dart';

/// Transação com sua categoria, pronta para a listagem.
@immutable
class TransactionWithCategory {
  const TransactionWithCategory({
    required this.transaction,
    required this.category,
    this.installmentCount,
  });

  final Transaction transaction;
  final TransactionCategory category;

  /// Total de parcelas, quando é parcela de uma compra parcelada.
  final int? installmentCount;

  /// `3/10` para a 3ª de 10 parcelas; `null` se não for parcela.
  String? get installmentLabel {
    final number = transaction.installmentNumber;
    final count = installmentCount;
    return number == null || count == null ? null : '$number/$count';
  }

  /// Data ainda não chegou (fixo ou parcela lançado com antecedência).
  bool isScheduled({DateTime? today}) =>
      transaction.date.isAfter((today ?? DateTime.now()).dateOnly);

  bool get isExpense => category.type == TransactionType.expense;

  /// Despesa já paga. Receitas não são marcadas: contam pela data.
  bool get isPaid => transaction.paidAt != null;

  /// Despesa não paga com o vencimento antes de hoje.
  bool isOverdue({DateTime? now}) =>
      isExpense &&
      PaidStatus.isOverdue(
        date: transaction.date,
        paidAt: transaction.paidAt,
        now: now,
      );

  /// Valor com sinal: negativo para despesa, positivo para receita.
  int get signedCents => category.type == TransactionType.expense
      ? -transaction.amountCents
      : transaction.amountCents;
}

/// Totais de um mês, em centavos.
///
/// Saldo atual − falta pagar = previsto: quando tudo estiver pago, os dois
/// se encontram.
@immutable
class MonthSummary {
  const MonthSummary({
    required this.incomeCents,
    required this.expenseCents,
    required this.receivedIncomeCents,
    required this.paidExpenseCents,
  });

  static const empty = MonthSummary(
    incomeCents: 0,
    expenseCents: 0,
    receivedIncomeCents: 0,
    paidExpenseCents: 0,
  );

  /// Todas as receitas do mês.
  final int incomeCents;

  /// Todas as despesas do mês, pagas ou não.
  final int expenseCents;

  /// Receitas cuja data já chegou.
  final int receivedIncomeCents;

  /// Despesas marcadas como pagas.
  final int paidExpenseCents;

  /// Quanto sobra no fim do mês, com tudo recebido e pago.
  int get forecastCents => incomeCents - expenseCents;

  /// O que já entrou menos o que já foi pago.
  int get currentBalanceCents => receivedIncomeCents - paidExpenseCents;

  /// Despesas do mês ainda não pagas.
  int get toPayCents => expenseCents - paidExpenseCents;

  @override
  bool operator ==(Object other) =>
      other is MonthSummary &&
      other.incomeCents == incomeCents &&
      other.expenseCents == expenseCents &&
      other.receivedIncomeCents == receivedIncomeCents &&
      other.paidExpenseCents == paidExpenseCents;

  @override
  int get hashCode => Object.hash(
    incomeCents,
    expenseCents,
    receivedIncomeCents,
    paidExpenseCents,
  );

  @override
  String toString() =>
      'MonthSummary(income: $incomeCents ($receivedIncomeCents recebidas), '
      'expense: $expenseCents ($paidExpenseCents pagas))';
}

/// Total gasto em uma categoria num período.
@immutable
class CategoryTotal {
  const CategoryTotal({required this.category, required this.totalCents});

  final TransactionCategory category;
  final int totalCents;
}

/// Total de despesas de um mês, em centavos.
@immutable
class MonthTotal {
  const MonthTotal({required this.month, required this.totalCents});

  final YearMonth month;
  final int totalCents;

  @override
  bool operator ==(Object other) =>
      other is MonthTotal &&
      other.month == month &&
      other.totalCents == totalCents;

  @override
  int get hashCode => Object.hash(month, totalCents);

  @override
  String toString() => 'MonthTotal($month, $totalCents)';
}
