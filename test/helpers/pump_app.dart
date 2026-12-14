import 'package:desengastando/app/app.dart';
import 'package:desengastando/data/database/app_database.dart';
import 'package:desengastando/data/database/database_provider.dart';
import 'package:desengastando/features/investments/data/investments_providers.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Sobe o app inteiro com um banco em memória e devolve o banco.
///
/// [seed] permite inserir dados antes da primeira renderização e
/// [overrides] troca providers (ex.: arquivos do backup). Sem
/// [httpClient], as taxas de mercado respondem como fora do ar.
///
/// `closeStreamsSynchronously` evita timers pendentes do Drift ao final
/// de testes de widget.
Future<AppDatabase> pumpApp(
  WidgetTester tester, {
  Future<void> Function(AppDatabase db)? seed,
  List<Override> overrides = const [],
  http.Client? httpClient,
}) async {
  final db = AppDatabase(
    DatabaseConnection(
      NativeDatabase.memory(),
      closeStreamsSynchronously: true,
    ),
  );
  // Popular antes de montar o app: sem listeners ainda, o banco pode rodar
  // em tempo real (dentro do FakeAsync as escritas ficariam esperando).
  if (seed != null) await tester.runAsync(() => seed(db));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        httpClientProvider.overrideWithValue(
          httpClient ?? MockClient((_) async => http.Response('', 503)),
        ),
        ...overrides,
      ],
      child: const DesengastandoApp(),
    ),
  );
  await tester.pumpAndSettle();
  return db;
}

/// Desmonta o app e fecha o banco; chame no fim de cada teste de widget.
Future<void> disposeApp(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(const SizedBox());
  await db.close();
}
