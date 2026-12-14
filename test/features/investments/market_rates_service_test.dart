import 'dart:convert';
import 'dart:io';

import 'package:desengastando/data/database/app_database.dart';
import 'package:desengastando/features/investments/data/market_rates_dao.dart';
import 'package:desengastando/features/investments/data/market_rates_service.dart';
import 'package:desengastando/features/investments/domain/rate_key.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  late AppDatabase db;
  late List<Uri> requests;
  var now = DateTime(2026, 12, 14, 11);

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    requests = [];
    now = DateTime(2026, 12, 14, 11);
  });
  tearDown(() => db.close());

  MarketRatesService service(http.Response Function(Uri uri) respond) =>
      MarketRatesService(
        client: MockClient((request) async {
          requests.add(request.url);
          return respond(request.url);
        }),
        dao: db.marketRatesDao,
        clock: () => now,
      );

  http.Response bcb(String value) => http.Response(
    jsonEncode([
      {'data': '11/12/2026', 'valor': value},
    ]),
    200,
  );

  Future<MarketRate> stored(RateKey key) async =>
      (await db.marketRatesDao.getAll()).singleWhere((r) => r.key == key.name);

  test('usa o Banco Central e guarda valor, data e origem', () async {
    final failed = await service((_) => bcb('13.65')).refresh();
    expect(failed, isEmpty);
    expect(requests, hasLength(RateKey.values.length));
    expect(requests.every((u) => u.host == 'api.bcb.gov.br'), isTrue);
    final cdi = await stored(RateKey.cdi);
    expect(cdi.annualPercent, 13.65);
    expect(cdi.referenceDate, DateTime(2026, 12, 11));
    expect(cdi.fetchedAt, now);
    expect(cdi.source, 'bcb');
  });

  test('cai para a BrasilAPI quando o Banco Central falha', () async {
    final failed = await service(
      (uri) => uri.host == 'api.bcb.gov.br'
          ? http.Response(
              '<html>Requisição inválida</html>',
              200,
              headers: {
                'content-type': 'text/html; charset=utf-8',
              },
            )
          : http.Response('{"nome":"CDI","valor":13.65}', 200),
    ).refresh();
    // A BrasilAPI não tem a TR.
    expect(failed, {RateKey.tr});
    final cdi = await stored(RateKey.cdi);
    expect(cdi.annualPercent, 13.65);
    expect(cdi.source, 'brasilapi');
    expect(cdi.referenceDate, isNull);
  });

  test('sem internet, mantém o último valor', () async {
    await service((_) => bcb('13.65')).refresh();
    now = now.add(const Duration(days: 2));
    final failed = await service(
      (_) => throw const SocketException('sem rede'),
    ).refresh();
    expect(failed, RateKey.values.toSet());
    expect((await stored(RateKey.cdi)).annualPercent, 13.65);
  });

  test('só busca de novo depois de 12 horas, ou se for forçado', () async {
    final api = service((_) => bcb('13.65'));
    await api.refresh();
    requests.clear();
    now = now.add(const Duration(hours: 11));
    await api.refresh();
    expect(requests, isEmpty);
    await api.refresh(force: true);
    expect(requests, hasLength(RateKey.values.length));
    requests.clear();
    now = now.add(const Duration(hours: 12));
    await api.refresh();
    expect(requests, hasLength(RateKey.values.length));
  });

  test('a taxa digitada vale até ser limpa, mesmo após nova busca', () async {
    final dao = db.marketRatesDao;
    await dao.setManual(RateKey.cdi, 10);
    await service((_) => bcb('13.65')).refresh();
    expect(snapshotFrom(await dao.getAll()).cdiPercent, 10);
    expect((await stored(RateKey.cdi)).annualPercent, 13.65);
    await dao.setManual(RateKey.cdi, null);
    expect(snapshotFrom(await dao.getAll()).cdiPercent, 13.65);
  });
}
