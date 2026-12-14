/// Natureza de uma categoria (e, por consequência, das transações nela).
///
/// Persistido como texto (`name`): renomear um valor exige migração.
enum TransactionType {
  expense('Despesa', 'Despesas'),
  income('Receita', 'Receitas'),

  /// Aporte ou resgate de um investimento (`transactions.investmentId`).
  investment('Investimento', 'Investimentos');

  const TransactionType(this.label, this.pluralLabel);

  final String label;
  final String pluralLabel;
}
