import 'package:desengastando/data/database/app_database.dart';
import 'package:desengastando/data/database/tables.dart';
import 'package:desengastando/features/investments/domain/investment_math.dart';
import 'package:desengastando/features/investments/domain/rate_key.dart';
import 'package:drift/drift.dart';

part 'market_rates_dao.g.dart';

/// Cache local das taxas de mercado. A taxa digitada à mão tem prioridade
/// sobre a buscada até ser limpa.
@DriftAccessor(tables: [MarketRates])
class MarketRatesDao extends DatabaseAccessor<AppDatabase>
    with _$MarketRatesDaoMixin {
  MarketRatesDao(super.attachedDatabase);

  Stream<List<MarketRate>> watchAll() => select(marketRates).watch();

  Future<List<MarketRate>> getAll() => select(marketRates).get();

  /// Grava um valor buscado, sem mexer no digitado à mão.
  Future<void> saveFetched({
    required RateKey key,
    required double percent,
    required DateTime? referenceDate,
    required DateTime fetchedAt,
    required String source,
  }) => into(marketRates).insertOnConflictUpdate(
    // Campos ausentes (manualPercent) não são alterados no update.
    MarketRatesCompanion.insert(
      key: key.name,
      annualPercent: Value(percent),
      referenceDate: Value(referenceDate),
      fetchedAt: Value(fetchedAt),
      source: Value(source),
    ),
  );

  /// Define (ou limpa, com `null`) a taxa digitada pelo usuário.
  Future<void> setManual(RateKey key, double? percent) =>
      into(marketRates).insertOnConflictUpdate(
        MarketRatesCompanion.insert(
          key: key.name,
          manualPercent: Value(percent),
        ),
      );
}

extension MarketRateX on MarketRate {
  /// Valor que vale para as contas: o digitado ou, sem ele, o buscado.
  double? get effectivePercent => manualPercent ?? annualPercent;

  bool get isManual => manualPercent != null;
}

/// Taxas em uso, na forma que o cálculo consome.
MarketSnapshot snapshotFrom(List<MarketRate> rates) {
  final byKey = {for (final r in rates) r.key: r.effectivePercent};
  return MarketSnapshot(
    cdiPercent: byKey[RateKey.cdi.name],
    selicPercent: byKey[RateKey.selic.name],
    ipca12mPercent: byKey[RateKey.ipca12m.name],
    trMonthlyPercent: byKey[RateKey.tr.name],
  );
}
