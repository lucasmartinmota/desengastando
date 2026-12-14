import 'package:desengastando/data/database/app_database.dart';
import 'package:desengastando/data/database/database_provider.dart';
import 'package:desengastando/features/investments/data/investments_dao.dart';
import 'package:desengastando/features/investments/data/market_rates_dao.dart';
import 'package:desengastando/features/investments/data/market_rates_service.dart';
import 'package:desengastando/features/investments/domain/investment_math.dart';
import 'package:desengastando/features/investments/domain/investment_position.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

// À mão, como em budgets_providers: os tipos do Drift não são resolvidos
// pelo riverpod_generator na mesma passada.

final marketRatesDaoProvider = Provider<MarketRatesDao>(
  (ref) => ref.watch(appDatabaseProvider).marketRatesDao,
);

/// Cliente HTTP das taxas; os testes trocam por um falso.
final httpClientProvider = Provider<http.Client>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return client;
});

final marketRatesServiceProvider = Provider<MarketRatesService>(
  (ref) => MarketRatesService(
    client: ref.watch(httpClientProvider),
    dao: ref.watch(marketRatesDaoProvider),
  ),
);

/// Taxas guardadas (com origem e data), para mostrar e editar.
final StreamProvider<List<MarketRate>> marketRatesProvider =
    StreamProvider.autoDispose<List<MarketRate>>(
      (ref) => ref.watch(marketRatesDaoProvider).watchAll(),
    );

/// Taxas em uso nos cálculos.
final Provider<MarketSnapshot> marketSnapshotProvider =
    Provider.autoDispose<MarketSnapshot>(
      (ref) => snapshotFrom(ref.watch(marketRatesProvider).value ?? const []),
    );

final investmentsDaoProvider = Provider<InvestmentsDao>(
  (ref) => ref.watch(appDatabaseProvider).investmentsDao,
);

/// Todos os investimentos, inclusive os encerrados.
final StreamProvider<List<InvestmentWithCategory>> investmentsProvider =
    StreamProvider.autoDispose<List<InvestmentWithCategory>>(
      (ref) => ref.watch(investmentsDaoProvider).watchAll(),
    );

final StreamProvider<List<Transaction>> investmentMovementsProvider =
    StreamProvider.autoDispose<List<Transaction>>(
      (ref) => ref.watch(investmentsDaoProvider).watchMovements(),
    );

/// Cada investimento com seus movimentos e as taxas em uso. Fica carregando
/// até as três fontes responderem, para não piscar valores pela metade.
final Provider<AsyncValue<List<InvestmentPosition>>> positionsProvider =
    Provider.autoDispose<AsyncValue<List<InvestmentPosition>>>((ref) {
      final investments = ref.watch(investmentsProvider);
      final movements = ref.watch(investmentMovementsProvider);
      final rates = ref.watch(marketRatesProvider);
      for (final source in [investments, movements, rates]) {
        if (source case AsyncError(:final error, :final stackTrace)) {
          return AsyncError(error, stackTrace);
        }
        if (!source.hasValue) return const AsyncLoading();
      }
      final byInvestment = <int, List<Transaction>>{};
      for (final t in movements.requireValue) {
        (byInvestment[t.investmentId!] ??= []).add(t);
      }
      final market = snapshotFrom(rates.requireValue);
      return AsyncData([
        for (final item in investments.requireValue)
          InvestmentPosition(
            investment: item.investment,
            category: item.category,
            movements: byInvestment[item.investment.id] ?? const [],
            market: market,
          ),
      ]);
    });
