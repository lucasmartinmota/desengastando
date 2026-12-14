import 'package:desengastando/data/database/app_database.dart';
import 'package:desengastando/features/transactions/data/transactions_dao.dart';
import 'package:desengastando/features/transactions/domain/paid_status.dart';
import 'package:flutter/material.dart';

/// Marca como pago ou efetivado (ou desmarca) e oferece "Desfazer", que volta
/// a data de pagamento anterior.
Future<void> togglePaidWithUndo({
  required ScaffoldMessengerState messenger,
  required TransactionsDao dao,
  required Transaction transaction,
  required bool paid,
}) async {
  final previous = transaction.paidAt;
  final message = switch ((transaction.investmentId != null, paid)) {
    (false, true) => 'Marcada como paga',
    (false, false) => 'Marcada como não paga',
    (true, true) => 'Marcado como efetivado',
    (true, false) => 'Marcado como não efetivado',
  };
  await dao.setPaid(
    transaction.id,
    paid ? PaidStatus.paidAtFor(transaction.date) : null,
  );
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        persist: false,
        action: SnackBarAction(
          label: 'Desfazer',
          onPressed: () => dao.setPaid(transaction.id, previous),
        ),
      ),
    );
}
