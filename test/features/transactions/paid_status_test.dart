import 'package:desengastando/features/transactions/domain/paid_status.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 14, 15, 30);

  test('nasce paga quando a data é hoje ou passou', () {
    expect(PaidStatus.paidByDefault(DateTime(2026, 12, 13), now: now), isTrue);
    expect(PaidStatus.paidByDefault(DateTime(2026, 12, 14), now: now), isTrue);
    expect(
      PaidStatus.paidByDefault(DateTime(2026, 12, 15), now: now),
      isFalse,
    );
  });

  test('vencida só depois do dia do vencimento, e se não paga', () {
    bool overdue(DateTime date, {DateTime? paidAt}) =>
        PaidStatus.isOverdue(date: date, paidAt: paidAt, now: now);

    expect(overdue(DateTime(2026, 12, 13)), isTrue);
    expect(overdue(DateTime(2026, 12, 14)), isFalse, reason: 'vence hoje');
    expect(overdue(DateTime(2026, 12, 20)), isFalse);
    expect(
      overdue(DateTime(2026, 12, 13), paidAt: DateTime(2026, 12, 13)),
      isFalse,
    );
  });

  test('data de pagamento: a do lançamento, ou agora se adiantada', () {
    expect(
      PaidStatus.paidAtFor(DateTime(2026, 12, 10), now: now),
      DateTime(2026, 12, 10),
    );
    expect(PaidStatus.paidAtFor(DateTime(2026, 12, 20), now: now), now);
  });

  test('dias de atraso contam datas, não horas', () {
    expect(PaidStatus.overdueDays(DateTime(2026, 12, 13), now: now), 1);
    expect(PaidStatus.overdueDays(DateTime(2026, 11, 14), now: now), 30);
    expect(PaidStatus.overdueDays(DateTime(2026, 12, 14), now: now), 0);
  });
}
