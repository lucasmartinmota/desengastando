import 'package:desengastando/core/date/year_month.dart';

/// Regras de "paga / não paga" das despesas.
///
/// A data do lançamento é o vencimento. Receitas não são marcadas: entram
/// no saldo quando a data chega.
abstract final class PaidStatus {
  /// Início de amanhã: tudo com data antes disso é "de hoje para trás".
  static DateTime endOfToday({DateTime? now}) {
    final today = (now ?? DateTime.now()).dateOnly;
    return DateTime(today.year, today.month, today.day + 1);
  }

  /// Se uma despesa com vencimento em [date] já nasce paga: sim quando a
  /// data é hoje ou passou (gasto feito na hora), não quando é futura.
  static bool paidByDefault(DateTime date, {DateTime? now}) =>
      date.isBefore(endOfToday(now: now));

  /// Data de pagamento ao marcar como paga: a própria data, se ela já
  /// chegou (gasto registrado depois); senão agora (conta paga adiantada).
  static DateTime paidAtFor(DateTime date, {DateTime? now}) {
    final current = now ?? DateTime.now();
    return paidByDefault(date, now: current) ? date : current;
  }

  /// Dias desde o vencimento [date] (1 = venceu ontem). Conta em datas de
  /// calendário (UTC), sem o efeito de horário de verão.
  static int overdueDays(DateTime date, {DateTime? now}) {
    final today = (now ?? DateTime.now()).dateOnly;
    return DateTime.utc(
      today.year,
      today.month,
      today.day,
    ).difference(DateTime.utc(date.year, date.month, date.day)).inDays;
  }

  /// Despesa vencida: não paga e com o vencimento antes de hoje.
  static bool isOverdue({
    required DateTime date,
    required DateTime? paidAt,
    DateTime? now,
  }) => paidAt == null && date.isBefore((now ?? DateTime.now()).dateOnly);
}
