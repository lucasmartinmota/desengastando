/// Direção de um movimento de investimento. Persistido como texto (`name`).
enum InvestmentFlow {
  /// Aplicar: o dinheiro sai do saldo e entra no investimento.
  deposit('Aplicar', pastLabel: 'Aporte'),

  /// Resgatar: o dinheiro sai do investimento e volta para o saldo.
  withdrawal('Resgatar', pastLabel: 'Resgate');

  const InvestmentFlow(this.label, {required this.pastLabel});

  /// Verbo, para botões ("Aplicar").
  final String label;

  /// Substantivo, para listas ("Aporte").
  final String pastLabel;
}
