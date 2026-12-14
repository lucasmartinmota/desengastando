// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'market_rates_dao.dart';

// ignore_for_file: type=lint
mixin _$MarketRatesDaoMixin on DatabaseAccessor<AppDatabase> {
  $MarketRatesTable get marketRates => attachedDatabase.marketRates;
  MarketRatesDaoManager get managers => MarketRatesDaoManager(this);
}

class MarketRatesDaoManager {
  final _$MarketRatesDaoMixin _db;
  MarketRatesDaoManager(this._db);
  $$MarketRatesTableTableManager get marketRates =>
      $$MarketRatesTableTableManager(_db.attachedDatabase, _db.marketRates);
}
