import 'package:desengastando/data/database/app_database.dart';
import 'package:desengastando/features/transactions/domain/transaction_type.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift_dev/api/migrations_native.dart';
import 'package:flutter_test/flutter_test.dart';

import '../generated_migrations/schema.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late SchemaVerifier verifier;

  setUpAll(() => verifier = SchemaVerifier(GeneratedHelper()));

  // O app sempre migra até a versão atual; versões antigas são o ponto de
  // partida (o celular pode estar em qualquer uma delas).
  group('schema após migrar bate com o esperado', () {
    for (final (from, to) in [(1, 5), (2, 5), (3, 5), (4, 5)]) {
      test('v$from → v$to', () async {
        final connection = await verifier.startAt(from);
        final db = AppDatabase(connection);
        addTearDown(db.close);
        await verifier.migrateAndValidate(db, to);
      });
    }
  });

  test('v1 → v5 preserva os lançamentos', () async {
    final schema = await verifier.schemaAt(1);
    schema.rawDatabase
      ..execute(
        'INSERT INTO categories (id, name, icon_key, color, type, archived, '
        "sort_order) VALUES (1, 'Salário', 'payments', 0, 'income', 0, 0)",
      )
      ..execute(
        'INSERT INTO transactions (id, amount_cents, date, category_id, '
        'created_at) VALUES (7, 350000, 1793588400, 1, 1793588400)',
      );

    final db = AppDatabase(schema.newConnection());
    addTearDown(db.close);
    await verifier.migrateAndValidate(db, 5);

    final transaction = (await db.select(db.transactions).get()).single;
    expect(transaction.id, 7);
    expect(transaction.amountCents, 350000);
    expect(transaction.recurrenceId, isNull);
    expect(transaction.installmentPlanId, isNull);
  });

  test('v2 → v5 preserva fixos e seus lançamentos', () async {
    final schema = await verifier.schemaAt(2);
    schema.rawDatabase
      ..execute(
        'INSERT INTO categories (id, name, icon_key, color, type, archived, '
        "sort_order) VALUES (1, 'Salário', 'payments', 0, 'income', 0, 0)",
      )
      ..execute(
        'INSERT INTO recurrences (id, amount_cents, category_id, '
        'day_of_month, active, last_generated_month, created_at) '
        'VALUES (3, 350000, 1, 5, 1, 202611, 1793588400)',
      )
      ..execute(
        'INSERT INTO transactions (id, amount_cents, date, category_id, '
        'created_at, recurrence_id) '
        'VALUES (9, 350000, 1793588400, 1, 1793588400, 3)',
      );

    final db = AppDatabase(schema.newConnection());
    addTearDown(db.close);
    await verifier.migrateAndValidate(db, 5);

    final recurrence = (await db.select(db.recurrences).get()).single;
    expect(recurrence.dayOfMonth, 5);
    expect(recurrence.lastGeneratedMonth, 202611);
    final transaction = (await db.select(db.transactions).get()).single;
    expect(transaction.recurrenceId, 3);
    expect(transaction.installmentNumber, isNull);
  });

  test('v3 → v5: despesas até hoje ficam pagas, futuras e receitas não '
      '(o celular hoje)', () async {
    // 02/11/2026 e 01/01/2100, em segundos (formato do Drift).
    const past = 1793588400;
    const future = 4102444800;
    final schema = await verifier.schemaAt(3);
    schema.rawDatabase
      ..execute(
        'INSERT INTO categories (id, name, icon_key, color, type, archived, '
        "sort_order) VALUES (1, 'Salário', 'payments', 0, 'income', 0, 0), "
        "(2, 'Moradia', 'home', 0, 'expense', 0, 0)",
      )
      ..execute(
        'INSERT INTO installment_plans (id, count, total_cents, created_at) '
        'VALUES (4, 2, 20000, $past)',
      )
      ..execute(
        'INSERT INTO transactions (id, amount_cents, date, category_id, '
        'created_at, installment_plan_id, installment_number) VALUES '
        '(1, 350000, $past, 1, $past, NULL, NULL), '
        '(2, 150000, $past, 2, $past, NULL, NULL), '
        '(3, 10000, $past, 2, $past, 4, 1), '
        '(4, 10000, $future, 2, $past, 4, 2)',
      );

    final db = AppDatabase(schema.newConnection());
    addTearDown(db.close);
    await verifier.migrateAndValidate(db, 5);

    final byId = {
      for (final t in await db.select(db.transactions).get()) t.id: t,
    };
    final pastDate = DateTime.fromMillisecondsSinceEpoch(past * 1000);
    expect(byId.length, 4);
    expect(byId[1]!.paidAt, isNull, reason: 'receita não é marcada');
    expect(byId[2]!.paidAt, pastDate, reason: 'despesa passada: paga');
    expect(byId[3]!.paidAt, pastDate, reason: 'parcela passada: paga');
    expect(byId[4]!.paidAt, isNull, reason: 'parcela futura: não paga');
    expect(byId[4]!.installmentNumber, 2);
    expect(byId[2]!.amountCents, 150000);
  });

  test('v4 → v5 preserva tudo e cria as categorias de investimento '
      '(o celular hoje)', () async {
    const date = 1793588400;
    final schema = await verifier.schemaAt(4);
    schema.rawDatabase
      ..execute(
        'INSERT INTO categories (id, name, icon_key, color, type, archived, '
        "sort_order) VALUES (2, 'Moradia', 'home', 0, 'expense', 0, 0)",
      )
      ..execute(
        'INSERT INTO recurrences (id, amount_cents, category_id, '
        'day_of_month, active, last_generated_month, created_at) '
        'VALUES (3, 150000, 2, 10, 1, 202612, $date)',
      )
      ..execute(
        'INSERT INTO transactions (id, amount_cents, date, category_id, '
        'created_at, recurrence_id, paid_at) '
        'VALUES (9, 150000, $date, 2, $date, 3, $date)',
      );

    final db = AppDatabase(schema.newConnection());
    addTearDown(db.close);
    await verifier.migrateAndValidate(db, 5);

    final transaction = (await db.select(db.transactions).get()).single;
    expect(transaction.paidAt, isNotNull);
    expect(transaction.recurrenceId, 3);
    expect(transaction.investmentId, isNull);
    expect(transaction.investmentFlow, isNull);
    final recurrence = (await db.select(db.recurrences).get()).single;
    expect(recurrence.investmentId, isNull);

    final investmentCategories = await (db.select(
      db.categories,
    )..where((c) => c.type.equalsValue(TransactionType.investment))).get();
    expect(investmentCategories.map((c) => c.name), [
      'Reserva de emergência',
      'Aposentadoria',
      'Viagem',
    ]);
    expect(await db.select(db.investments).get(), isEmpty);
  });
}
