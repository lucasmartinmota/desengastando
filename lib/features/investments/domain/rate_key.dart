/// Taxas de mercado que o app busca. `name` é a chave na tabela
/// `market_rates`: renomear um valor perde o cache dele.
enum RateKey {
  /// CDI anualizado, base 252 (% ao ano).
  cdi('CDI', bcbSeries: 4389, brasilApi: 'cdi'),

  /// Meta da Selic definida pelo Copom (% ao ano).
  selic('Selic', bcbSeries: 432, brasilApi: 'selic'),

  /// IPCA acumulado em 12 meses (%).
  ipca12m('IPCA 12 meses', bcbSeries: 13522, brasilApi: 'ipca'),

  /// Taxa Referencial (% ao mês). A BrasilAPI não tem.
  tr('TR', bcbSeries: 226);

  const RateKey(this.label, {required this.bcbSeries, this.brasilApi});

  final String label;

  /// Código da série no SGS do Banco Central.
  final int bcbSeries;

  /// Nome na BrasilAPI (reserva), se houver.
  final String? brasilApi;
}
