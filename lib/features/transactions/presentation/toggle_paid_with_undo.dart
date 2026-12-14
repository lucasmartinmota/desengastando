import 'package:desengastando/data/database/app_database.dart';
import 'package:desengastando/features/transactions/data/transactions_dao.dart';
import 'package:desengastando/features/transactions/domain/paid_status.dart';
import 'package:flutter/material.dart';

/// Marca a despesa como paga (ou não paga) e oferece "Desfazer", que volta
/// a data de pagamento anterior.
Future<void> togglePaidWithUndo({
  required ScaffoldMessengerState messenger,
  required TransactionsDao dao,
  required Transaction transaction,
  required bool paid,
}) async {
  final previous = transaction.paidAt;
  await dao.setPaid(
    transaction.id,
    paid ? PaidStatus.paidAtFor(transaction.date) : null,
  );
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(paid ? 'Marcada como paga' : 'Marcada como não paga'),
        behavior: SnackBarBehavior.floating,
        persist: false,
        action: SnackBarAction(
          label: 'Desfazer',
          onPressed: () => dao.setPaid(transaction.id, previous),
        ),
      ),
    );
}
