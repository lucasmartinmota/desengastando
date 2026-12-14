/// Como um investimento rende. Persistido como texto (`name`): renomear um
/// valor exige migração.
enum InvestmentKind {
  /// Pós-fixado: um percentual do CDI (caixinhas, CDB, LCI/LCA).
  cdi('% do CDI', rateLabel: 'Percentual do CDI'),

  /// Prefixado: taxa anual fixa (CDB pré, Tesouro Prefixado).
  prefixed('Prefixado', rateLabel: 'Taxa ao ano'),

  /// IPCA + taxa fixa (Tesouro IPCA+, CDB IPCA).
  ipca('IPCA +', rateLabel: 'Taxa acima do IPCA'),

  /// Poupança: regra oficial a partir da Selic (e da TR).
  savings('Poupança'),

  /// Sem previsão (ações, fundos, cripto): valor atualizado à mão.
  other('Outros');

  const InvestmentKind(this.label, {this.rateLabel});

  final String label;

  /// Nome do campo de taxa; nulo quando o tipo não pede taxa.
  final String? rateLabel;

  bool get hasRate => rateLabel != null;

  /// Tem projeção (todos menos "Outros").
  bool get isPredictable => this != other;
}
