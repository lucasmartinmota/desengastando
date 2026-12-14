import 'package:desengastando/core/date/year_month.dart';
import 'package:desengastando/data/database/app_database.dart';
import 'package:desengastando/features/investments/domain/investment_flow.dart';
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
    this.investmentName,
  });

  final Transaction transaction;
  final TransactionCategory category;

  /// Total de parcelas, quando é parcela de uma compra parcelada.
  final int? installmentCount;

  /// Nome do investimento, quando é um aporte ou resgate.
  final String? investmentName;

  /// O que identifica o lançamento numa lista: a descrição, o investimento
  /// ou, sem nenhum dos dois, a categoria.
  String get title => switch (transaction.description) {
    final text? when text.isNotEmpty => text,
    _ => investmentName ?? category.name,
  };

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
  bool get isInvestment => category.type == TransactionType.investment;

  /// Tem o check de pago/efetivado: despesas e movimentos de investimento.
  /// Receitas não são marcadas: contam pela data.
  bool get isCheckable => isExpense || isInvestment;

  /// Despesa paga ou movimento de investimento efetivado.
  bool get isPaid => transaction.paidAt != null;

  /// Aporte (sai do saldo) ou resgate (volta); nulo fora de investimentos.
  InvestmentFlow? get investmentFlow =>
      isInvestment ? transaction.investmentFlow : null;

  /// Despesa não paga com o vencimento antes de hoje.
  bool isOverdue({DateTime? now}) =>
      isExpense &&
      PaidStatus.isOverdue(
        date: transaction.date,
        paidAt: transaction.paidAt,
        now: now,
      );

  /// Valor com sinal, do ponto de vista do saldo: negativo para despesa e
  /// aporte, positivo para receita e resgate.
  int get signedCents => switch (category.type) {
    TransactionType.expense => -transaction.amountCents,
    TransactionType.income => transaction.amountCents,
    TransactionType.investment =>
      transaction.investmentFlow == InvestmentFlow.withdrawal
          ? transaction.amountCents
          : -transaction.amountCents,
  };
}

/// Totais de um mês, em centavos.
///
/// Quando tudo estiver recebido, pago e efetivado, saldo atual e previsto
/// se encontram.
@immutable
class MonthSummary {
  const MonthSummary({
    required this.incomeCents,
    required this.expenseCents,
    required this.receivedIncomeCents,
    required this.paidExpenseCents,
    this.depositCents = 0,
    this.withdrawalCents = 0,
    this.effectiveDepositCents = 0,
    this.effectiveWithdrawalCents = 0,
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

  /// Aportes do mês (efetivados ou não) e os já efetivados.
  final int depositCents;
  final int effectiveDepositCents;

  /// Resgates do mês (efetivados ou não) e os já efetivados.
  final int withdrawalCents;
  final int effectiveWithdrawalCents;

  /// Quanto foi para investimentos no mês, líquido de resgates.
  int get netInvestedCents => depositCents - withdrawalCents;

  /// Quanto sobra no fim do mês, com tudo recebido, pago e efetivado.
  int get forecastCents => incomeCents - expenseCents - netInvestedCents;

  /// O que já entrou menos o que já saiu (contas pagas e aportes
  /// efetivados; resgates efetivados voltam).
  int get currentBalanceCents =>
      receivedIncomeCents -
      paidExpenseCents -
      effectiveDepositCents +
      effectiveWithdrawalCents;

  /// Despesas do mês ainda não pagas.
  int get toPayCents => expenseCents - paidExpenseCents;

  @override
  bool operator ==(Object other) =>
      other is MonthSummary &&
      other.incomeCents == incomeCents &&
      other.expenseCents == expenseCents &&
      other.receivedIncomeCents == receivedIncomeCents &&
      other.paidExpenseCents == paidExpenseCents &&
      other.depositCents == depositCents &&
      other.withdrawalCents == withdrawalCents &&
      other.effectiveDepositCents == effectiveDepositCents &&
      other.effectiveWithdrawalCents == effectiveWithdrawalCents;

  @override
  int get hashCode => Object.hash(
    incomeCents,
    expenseCents,
    receivedIncomeCents,
    paidExpenseCents,
    depositCents,
    withdrawalCents,
    effectiveDepositCents,
    effectiveWithdrawalCents,
  );

  @override
  String toString() =>
      'MonthSummary(income: $incomeCents ($receivedIncomeCents recebidas), '
      'expense: $expenseCents ($paidExpenseCents pagas), '
      'deposits: $depositCents ($effectiveDepositCents efetivados), '
      'withdrawals: $withdrawalCents ($effectiveWithdrawalCents efetivados))';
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
