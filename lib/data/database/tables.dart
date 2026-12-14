// Padrão do Drift: `check(coluna...)` referencia o próprio getter; o gerador
// lê essa expressão estaticamente, ela nunca é executada em recursão.
// ignore_for_file: recursive_getters

import 'package:desengastando/features/investments/domain/investment_flow.dart';
import 'package:desengastando/features/investments/domain/investment_kind.dart';
import 'package:desengastando/features/transactions/domain/payment_method.dart';
import 'package:desengastando/features/transactions/domain/transaction_type.dart';
import 'package:drift/drift.dart';

/// Categorias de despesa ou receita.
///
/// O tipo vive só aqui: uma transação herda o tipo da sua categoria,
/// o que impede combinações inválidas (ex.: "despesa" em "Salário").
@DataClassName('TransactionCategory')
class Categories extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().withLength(min: 1, max: 40)();

  /// Chave do ícone (ex.: `restaurant`), resolvida para `IconData` na UI.
  TextColumn get iconKey => text()();

  /// Cor em ARGB 32 bits.
  IntColumn get color => integer()();
  TextColumn get type => textEnum<TransactionType>()();
  BoolColumn get archived => boolean().withDefault(const Constant(false))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  @override
  List<Set<Column>> get uniqueKeys => [
    {name, type},
  ];
}

@DataClassName('Transaction')
class Transactions extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// Valor sempre positivo, em centavos. O sinal vem do tipo da categoria.
  IntColumn get amountCents =>
      integer().check(amountCents.isBiggerThanValue(0))();
  DateTimeColumn get date => dateTime()();

  /// `restrict`: não dá para apagar categoria com lançamentos (arquive-a).
  IntColumn get categoryId =>
      integer().references(Categories, #id, onDelete: KeyAction.restrict)();
  TextColumn get description => text().withLength(max: 120).nullable()();
  TextColumn get paymentMethod => textEnum<PaymentMethod>().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  /// Lançamento fixo que gerou este (nulo nos lançados à mão). Apagar a
  /// recorrência mantém os lançamentos já feitos.
  IntColumn get recurrenceId => integer().nullable().references(
    Recurrences,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// Compra parcelada a que esta parcela pertence (nulo se não for).
  IntColumn get installmentPlanId => integer().nullable().references(
    InstallmentPlans,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// Número desta parcela (1 = primeira), quando parcelada.
  IntColumn get installmentNumber => integer().nullable()();

  /// Quando a despesa foi paga (ou o movimento de investimento foi
  /// efetivado); nula = ainda não. Despesa não paga não abate do saldo
  /// atual e, passada a data, fica vencida. Receitas não usam: contam pela
  /// data.
  DateTimeColumn get paidAt => dateTime().nullable()();

  /// Investimento deste aporte/resgate (só em categorias de investimento).
  /// Excluir o investimento exclui os movimentos dele.
  IntColumn get investmentId => integer().nullable().references(
    Investments,
    #id,
    onDelete: KeyAction.cascade,
  )();

  /// Aplicar ou resgatar; nulo fora de investimentos.
  TextColumn get investmentFlow => textEnum<InvestmentFlow>().nullable()();
}

/// Compra parcelada: agrupa as parcelas, que são [Transactions] normais,
/// uma por mês.
class InstallmentPlans extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// Quantidade total de parcelas.
  IntColumn get count => integer().check(count.isBiggerOrEqualValue(2))();
  IntColumn get totalCents =>
      integer().check(totalCents.isBiggerThanValue(0))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

/// Lançamento fixo mensal (salário, aluguel, assinaturas...). Cada mês vira
/// um [Transactions] normal quando a data chega.
class Recurrences extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get amountCents =>
      integer().check(amountCents.isBiggerThanValue(0))();
  IntColumn get categoryId =>
      integer().references(Categories, #id, onDelete: KeyAction.restrict)();
  TextColumn get description => text().withLength(max: 120).nullable()();
  TextColumn get paymentMethod => textEnum<PaymentMethod>().nullable()();

  /// Dia do mês (1–31); em meses mais curtos vale o último dia.
  IntColumn get dayOfMonth =>
      integer().check(dayOfMonth.isBetweenValues(1, 31))();

  /// Pausada: não gera novos lançamentos.
  BoolColumn get active => boolean().withDefault(const Constant(true))();

  /// Último mês já gerado (ou dado como resolvido), em `aaaamm`. Garante
  /// que cada mês saia uma vez só, mesmo que o lançamento seja apagado.
  IntColumn get lastGeneratedMonth => integer()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  /// Aporte/resgate fixo: o investimento e a direção (nulos fora deles).
  IntColumn get investmentId => integer().nullable().references(
    Investments,
    #id,
    onDelete: KeyAction.cascade,
  )();
  TextColumn get investmentFlow => textEnum<InvestmentFlow>().nullable()();
}

/// Um investimento (caixinha, CDB, Tesouro...). Os aportes e resgates são
/// [Transactions] com `investmentId`; o valor de hoje e a projeção são
/// calculados a partir deles e das taxas.
class Investments extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().withLength(min: 1, max: 60)();

  /// Categoria do tipo investimento (com o ícone escolhido pelo usuário).
  IntColumn get categoryId =>
      integer().references(Categories, #id, onDelete: KeyAction.restrict)();
  TextColumn get kind => textEnum<InvestmentKind>()();

  /// Taxa em centésimos de ponto percentual: 110% do CDI = 11000;
  /// 13,5% a.a. = 1350; IPCA + 6% = 600. Nula nos tipos sem taxa.
  IntColumn get rateHundredths => integer().nullable()();

  /// Isento de IR (LCI, LCA, poupança).
  BoolColumn get taxExempt => boolean().withDefault(const Constant(false))();

  /// Vencimento, quando houver.
  DateTimeColumn get maturity => dateTime().nullable()();

  /// Tipo "Outros": último valor informado à mão e quando.
  IntColumn get manualValueCents => integer().nullable()();
  DateTimeColumn get manualValueAt => dateTime().nullable()();

  /// Encerrado: some da lista principal, mas o histórico fica.
  BoolColumn get archived => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

/// Cache das taxas de mercado (CDI, Selic, IPCA, TR), em % ao ano (a TR,
/// em % ao mês). Fica fora do backup: dá para buscar de novo.
@DataClassName('MarketRate')
class MarketRates extends Table {
  /// `cdi`, `selic`, `ipca12m` ou `tr`.
  TextColumn get key => text()();

  /// Último valor buscado.
  RealColumn get annualPercent => real().nullable()();

  /// Valor digitado pelo usuário; quando existe, vale no lugar do buscado.
  RealColumn get manualPercent => real().nullable()();

  /// Data a que a taxa se refere (o Banco Central informa; a BrasilAPI não).
  DateTimeColumn get referenceDate => dateTime().nullable()();
  DateTimeColumn get fetchedAt => dateTime().nullable()();

  /// De onde veio: `bcb` ou `brasilapi`.
  TextColumn get source => text().nullable()();

  @override
  Set<Column> get primaryKey => {key};
}

/// Limite mensal de gasto por categoria de despesa (vale para todo mês).
class Budgets extends Table {
  IntColumn get categoryId =>
      integer().references(Categories, #id, onDelete: KeyAction.cascade)();
  IntColumn get limitCents =>
      integer().check(limitCents.isBiggerThanValue(0))();

  @override
  Set<Column> get primaryKey => {categoryId};
}
