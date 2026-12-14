/// Dias úteis bancários no Brasil: segunda a sexta, menos os feriados
/// nacionais (inclusive os móveis, que dependem da Páscoa).
///
/// É a base dos rendimentos diários (CDI, prefixado e IPCA+ contam em dias
/// úteis, com 252 por ano). Feriados estaduais e municipais não entram.
abstract final class BusinessDays {
  static final Map<int, Set<DateTime>> _cache = {};

  /// Domingo de Páscoa (algoritmo de Meeus/Jones/Butcher), em UTC.
  static DateTime easter(int year) {
    final a = year % 19;
    final b = year ~/ 100;
    final c = year % 100;
    final d = b ~/ 4;
    final e = b % 4;
    final f = (b + 8) ~/ 25;
    final g = (b - f + 1) ~/ 3;
    final h = (19 * a + b - d - g + 15) % 30;
    final i = c ~/ 4;
    final k = c % 4;
    final l = (32 + 2 * e + 2 * i - h - k) % 7;
    final m = (a + 11 * h + 22 * l) ~/ 451;
    final month = (h + l - 7 * m + 114) ~/ 31;
    final day = (h + l - 7 * m + 114) % 31 + 1;
    return DateTime.utc(year, month, day);
  }

  /// Feriados nacionais do ano, em UTC (só a data).
  static Set<DateTime> holidays(int year) => _cache.putIfAbsent(year, () {
    final easterDay = easter(year);
    DateTime fromEaster(int days) => easterDay.add(Duration(days: days));
    return {
      DateTime.utc(year),
      fromEaster(-48), // Carnaval (segunda)
      fromEaster(-47), // Carnaval (terça)
      fromEaster(-2), // Sexta-feira Santa
      DateTime.utc(year, 4, 21),
      DateTime.utc(year, 5),
      fromEaster(60), // Corpus Christi
      DateTime.utc(year, 9, 7),
      DateTime.utc(year, 10, 12),
      DateTime.utc(year, 11, 2),
      DateTime.utc(year, 11, 15),
      // Consciência Negra: feriado nacional desde 2024.
      if (year >= 2024) DateTime.utc(year, 11, 20),
      DateTime.utc(year, 12, 25),
    };
  });

  static DateTime _utcDate(DateTime d) => DateTime.utc(d.year, d.month, d.day);

  static bool isBusinessDay(DateTime date) {
    final d = _utcDate(date);
    return d.weekday <= DateTime.friday && !holidays(d.year).contains(d);
  }

  /// Dias úteis em [[from], [to]) — o dia da aplicação rende, o do resgate
  /// não. Zero se [to] não for depois de [from].
  static int between(DateTime from, DateTime to) {
    final start = _utcDate(from);
    final end = _utcDate(to);
    final days = end.difference(start).inDays;
    if (days <= 0) return 0;

    // Dias de semana: semanas cheias e o resto, um a um.
    var weekdays = days ~/ 7 * 5;
    for (var i = 0; i < days % 7; i++) {
      if (start.add(Duration(days: i)).weekday <= DateTime.friday) {
        weekdays++;
      }
    }
    // Tira os feriados que caem em dia de semana dentro do intervalo.
    var holidaysInRange = 0;
    for (var year = start.year; year <= end.year; year++) {
      for (final h in holidays(year)) {
        if (h.weekday <= DateTime.friday &&
            !h.isBefore(start) &&
            h.isBefore(end)) {
          holidaysInRange++;
        }
      }
    }
    return weekdays - holidaysInRange;
  }
}
