import 'dart:convert';

import 'package:desengastando/data/database/app_database.dart';
import 'package:desengastando/features/investments/data/market_rates_dao.dart';
import 'package:desengastando/features/investments/domain/rate_key.dart';
import 'package:http/http.dart' as http;

/// Um valor de taxa vindo da internet.
class FetchedRate {
  const FetchedRate({
    required this.percent,
    required this.source,
    this.referenceDate,
  });

  final double percent;

  /// `bcb` ou `brasilapi`.
  final String source;

  /// Data a que a taxa se refere (só o Banco Central informa).
  final DateTime? referenceDate;
}

/// Busca as taxas no Banco Central (SGS) e, quando ele falha, na BrasilAPI.
/// Os pedidos não levam nenhum dado do usuário. Sem internet, vale o
/// último valor guardado.
class MarketRatesService {
  MarketRatesService({
    required this._client,
    required this._dao,
    this._clock = DateTime.now,
  });

  final http.Client _client;
  final MarketRatesDao _dao;
  final DateTime Function() _clock;

  static const timeout = Duration(seconds: 10);

  /// Idade a partir da qual vale buscar de novo.
  static const maxAge = Duration(hours: 12);

  /// Busca o que está velho (ou tudo, com [force]) e devolve as taxas que
  /// falharam nas duas fontes. Nelas, o valor antigo continua valendo.
  ///
  /// Chamadas simultâneas compartilham a mesma busca.
  Future<Set<RateKey>> refresh({bool force = false}) =>
      _running ??= _refresh(force: force).whenComplete(() => _running = null);

  Future<Set<RateKey>>? _running;

  Future<Set<RateKey>> _refresh({required bool force}) async {
    final now = _clock();
    final stored = {for (final r in await _dao.getAll()) r.key: r};
    final failed = <RateKey>{};
    await Future.wait([
      for (final key in RateKey.values)
        if (force || _isStale(stored[key.name], now))
          _update(key, now).then((ok) {
            if (!ok) failed.add(key);
          }),
    ]);
    return failed;
  }

  Future<bool> _update(RateKey key, DateTime now) async {
    final rate = await fetch(key);
    if (rate == null) return false;
    await _dao.saveFetched(
      key: key,
      percent: rate.percent,
      referenceDate: rate.referenceDate,
      fetchedAt: now,
      source: rate.source,
    );
    return true;
  }

  static bool _isStale(MarketRate? rate, DateTime now) {
    final fetchedAt = rate?.fetchedAt;
    return fetchedAt == null || now.difference(fetchedAt) >= maxAge;
  }

  /// A taxa mais recente, do Banco Central ou da BrasilAPI; nula se as
  /// duas falharem.
  Future<FetchedRate?> fetch(RateKey key) async =>
      await _tryBcb(key) ?? await _tryBrasilApi(key);

  // Qualquer falha (rede, HTML no lugar do JSON, formato inesperado) tem o
  // mesmo tratamento: tentar a próxima fonte. Por isso o catch amplo.
  Future<FetchedRate?> _tryBcb(RateKey key) async {
    try {
      final body = await _getJson(
        Uri.https(
          'api.bcb.gov.br',
          '/dados/serie/bcdata.sgs.${key.bcbSeries}/dados/ultimos/1',
          {'formato': 'json'},
        ),
      );
      final last = (body! as List).last as Map<String, dynamic>;
      return FetchedRate(
        percent: double.parse(last['valor'] as String),
        referenceDate: _parseBrDate(last['data'] as String),
        source: 'bcb',
      );
    } on Object {
      return null;
    }
  }

  Future<FetchedRate?> _tryBrasilApi(RateKey key) async {
    final name = key.brasilApi;
    if (name == null) return null;
    try {
      final body = await _getJson(
        Uri.https('brasilapi.com.br', '/api/taxas/v1/$name'),
      );
      final json = body! as Map<String, dynamic>;
      return FetchedRate(
        percent: (json['valor'] as num).toDouble(),
        source: 'brasilapi',
      );
    } on Object {
      return null;
    }
  }

  Future<Object?> _getJson(Uri uri) async {
    final response = await _client
        .get(uri, headers: const {'Accept': 'application/json'})
        .timeout(timeout);
    if (response.statusCode != 200) {
      throw http.ClientException('HTTP ${response.statusCode}', uri);
    }
    return jsonDecode(utf8.decode(response.bodyBytes));
  }

  /// `12/12/2026` → 12 de dezembro de 2026.
  static DateTime _parseBrDate(String text) {
    final [day, month, year] = text.split('/').map(int.parse).toList();
    return DateTime(year, month, day);
  }
}
