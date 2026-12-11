import 'dart:math' as math;

/// Calculadora de remuneración (SPEC §11.4): cómo crece el dinero de unas cuentas remuneradas mes a mes y cuánto hace
/// falta para cobrar una cantidad. Puro, sin base de datos: lo que entra son cuentas y movimientos ya resueltos, en la
/// moneda base y en unidades (euros, no céntimos). Nada de esto toca las cuentas de verdad.
///
/// Cómo calcula (lo mismo que se explica en la pantalla):
/// - Tasa de cada mes a partir de la de la cuenta: con TAE e interés compuesto, (1 + tasa del periodo)^(pagos/12) − 1;
///   sin compuesto, la tasa del periodo × pagos / 12 (como [periodRate] del abono real).
/// - Cada mes rinde el saldo hasta el límite remunerado; el interés neto (tras la retención) se ingresa en la cuenta el
///   mes que toca pagar (cada mes, cada trimestre —ene, abr, jul, oct— o en enero), como hace la app con los abonos.
/// - Los movimientos del mes (aportaciones, retiradas, programados) se aplican después del interés de ese mes.
class SimAccount {
  final String id, name;

  /// Saldo de partida (moneda base, unidades).
  final double balance;

  /// La tasa tal cual la tiene la cuenta (en %), y si es TAE (`apy`) o del periodo (`period`).
  final double ratePct;
  final bool ratePerPeriod;

  /// `daily` | `weekly` | `monthly` | `quarterly` | `yearly`.
  final String frequency;
  final bool compound;

  /// Límite remunerado (null = sin límite).
  final double? cap;
  final double withholdingPct;

  /// Cambio de tasa dentro de la simulación (una promoción que acaba): desde el mes [changeMonth] (1 = el primero
  /// simulado) la tasa pasa a [changeRatePct].
  final int? changeMonth;
  final double? changeRatePct;

  /// Solo existe en la simulación («¿y si abro una al 3 %?»).
  final bool imaginary;

  /// Algún dato cambiado solo para simular (se marca en la pantalla).
  final bool edited;

  const SimAccount({
    required this.id,
    required this.name,
    required this.balance,
    required this.ratePct,
    this.ratePerPeriod = false,
    this.frequency = 'monthly',
    this.compound = true,
    this.cap,
    this.withholdingPct = 0,
    this.changeMonth,
    this.changeRatePct,
    this.imaginary = false,
    this.edited = false,
  });

  SimAccount copyWith({
    String? name,
    double? balance,
    double? ratePct,
    double? Function()? cap,
    double? withholdingPct,
    int? Function()? changeMonth,
    double? Function()? changeRatePct,
    bool? edited,
  }) =>
      SimAccount(
        id: id,
        name: name ?? this.name,
        balance: balance ?? this.balance,
        ratePct: ratePct ?? this.ratePct,
        ratePerPeriod: ratePerPeriod,
        frequency: frequency,
        compound: compound,
        cap: cap == null ? this.cap : cap(),
        withholdingPct: withholdingPct ?? this.withholdingPct,
        changeMonth: changeMonth == null ? this.changeMonth : changeMonth(),
        changeRatePct: changeRatePct == null ? this.changeRatePct : changeRatePct(),
        imaginary: imaginary,
        edited: edited ?? this.edited,
      );

  static int perYear(String frequency) => switch (frequency) {
        'daily' => 365,
        'weekly' => 52,
        'quarterly' => 4,
        'yearly' => 1,
        _ => 12,
      };

  /// La tasa (en %) que rige el mes [month] de la simulación.
  double ratePctAt(int month) => changeMonth != null && changeRatePct != null && month >= changeMonth! ? changeRatePct! : ratePct;

  /// Tasa de un mes (en tanto por uno) en el mes [month].
  double monthlyRate(int month) {
    final r = ratePctAt(month) / 100;
    final n = perYear(frequency);
    final period = ratePerPeriod ? r : (compound ? math.pow(1 + r, 1 / n) - 1 : r / n);
    return compound ? math.pow(1 + period, n / 12) - 1 : period * n / 12;
  }

  /// Lo que rinde neto un euro en un mes (tasa del mes menos la retención).
  double netMonthly(int month) => monthlyRate(month) * (1 - withholdingPct / 100);

  /// Rentabilidad anual neta (con la retención descontada y el interés de cada mes rindiendo después).
  double netAnnual(int month) => math.pow(1 + netMonthly(month), 12) - 1;

  /// Meses en los que se paga, contando el mes de calendario (1-12).
  bool paysIn(int calendarMonth) => switch (frequency) {
        'quarterly' => (calendarMonth - 1) % 3 == 0,
        'yearly' => calendarMonth == 1,
        _ => true,
      };
}

/// Un movimiento de dinero en un mes de la simulación: de [fromId] a [toId]. Null en [fromId] = viene de fuera
/// (nómina…); null en [toId] = sale fuera (una retirada).
class SimEvent {
  final int month;
  final double amount;
  final String? fromId, toId;
  const SimEvent({required this.month, required this.amount, this.fromId, this.toId});
}

/// Una aportación o retirada periódica de la pantalla: [amount] cada [everyMonths] meses (0 = una sola vez) desde el
/// mes [startMonth].
class SimFlow {
  final double amount;
  final int everyMonths, startMonth;
  final String? fromId, toId;
  const SimFlow({required this.amount, this.everyMonths = 1, this.startMonth = 1, this.fromId, this.toId});

  bool get isWithdrawal => toId == null;

  List<SimEvent> events(int months) => [
        for (var m = startMonth; m <= months; m += everyMonths <= 0 ? months + 1 : everyMonths)
          if (amount > 0) SimEvent(month: m, amount: amount, fromId: fromId, toId: toId),
      ];
}

/// Un mes simulado.
class SimMonth {
  /// Mes (1 = el primero simulado) y su fecha (día 1).
  final int month;
  final DateTime date;

  /// Saldo de cada cuenta al acabar el mes, y lo que generó ese mes (bruto y neto, se pague o no ese mes).
  final Map<String, double> balance, gross, net;

  /// Lo que entró de fuera ese mes, menos lo que salió fuera.
  final double contributed;

  const SimMonth(this.month, this.date, this.balance, this.gross, this.net, this.contributed);

  double get total => balance.values.fold(0.0, (a, b) => a + b);
  double get grossTotal => gross.values.fold(0.0, (a, b) => a + b);
  double get netTotal => net.values.fold(0.0, (a, b) => a + b);
}

class SimResult {
  final List<SimMonth> months;

  /// Primer mes en que cada cuenta con límite lo pasa (lo de más no rinde).
  final Map<String, int> capReached;

  /// Movimientos que no se pudieron hacer enteros (la cuenta de origen no tenía bastante): mes → cuenta.
  final Map<int, String> shortfalls;
  const SimResult(this.months, this.capReached, this.shortfalls);
}

/// Mes de calendario del mes [month] de la simulación, que empieza en [start] (día 1).
DateTime simDate(DateTime start, int month) => DateTime(start.year, start.month + month - 1, 1);

/// Simula [months] meses desde [start] (el mes que viene, normalmente).
SimResult simulate(List<SimAccount> accounts, List<SimEvent> events, {required DateTime start, required int months}) {
  final bal = {for (final a in accounts) a.id: a.balance};
  final pending = {for (final a in accounts) a.id: 0.0};
  final capReached = <String, int>{};
  final shortfalls = <int, String>{};
  final byMonth = <int, List<SimEvent>>{};
  for (final e in events) {
    if (e.month >= 1 && e.month <= months) (byMonth[e.month] ??= []).add(e);
  }
  final out = <SimMonth>[];
  for (var m = 1; m <= months; m++) {
    final date = simDate(start, m);
    final gross = <String, double>{}, net = <String, double>{};
    for (final a in accounts) {
      final base = math.max(0.0, a.cap == null ? bal[a.id]! : math.min(bal[a.id]!, a.cap!));
      final g = base * a.monthlyRate(m);
      final n = g * (1 - a.withholdingPct / 100);
      gross[a.id] = g;
      net[a.id] = n;
      pending[a.id] = pending[a.id]! + n;
      if (a.paysIn(date.month)) {
        bal[a.id] = bal[a.id]! + pending[a.id]!;
        pending[a.id] = 0;
      }
    }
    var contributed = 0.0;
    for (final e in byMonth[m] ?? const <SimEvent>[]) {
      final from = e.fromId, to = e.toId;
      if (from != null && !bal.containsKey(from)) {
        // De una cuenta que no está en la simulación: para estas cuentas es dinero que entra de fuera.
        if (to != null && bal.containsKey(to)) {
          bal[to] = bal[to]! + e.amount;
          contributed += e.amount;
        }
        continue;
      }
      if (to != null && !bal.containsKey(to) && from == null) continue;
      var amount = e.amount;
      if (from != null) {
        final available = math.max(0.0, bal[from]!);
        if (available < amount) {
          shortfalls[m] = from;
          amount = available;
        }
        bal[from] = bal[from]! - amount;
      } else {
        contributed += amount;
      }
      if (to != null && bal.containsKey(to)) {
        bal[to] = bal[to]! + amount;
      } else {
        contributed -= amount; // sale de las cuentas simuladas
      }
    }
    for (final a in accounts) {
      if (a.cap != null && !capReached.containsKey(a.id) && bal[a.id]! > a.cap! + 0.005) capReached[a.id] = m;
    }
    out.add(SimMonth(m, date, {...bal}, gross, net, contributed));
  }
  return SimResult(out, capReached, shortfalls);
}

/// Saldo en dinero de hoy: [value] del mes [month] descontada la inflación anual [inflationPct].
double inTodayMoney(double value, int month, double inflationPct) => value / math.pow(1 + inflationPct / 100, month / 12);

/// Rentabilidad real anual (en %): la neta menos la inflación, bien hecha: (1 + neta) / (1 + inflación) − 1.
double realReturnPct(SimAccount a, double inflationPct, {int month = 1}) =>
    ((1 + a.netAnnual(month)) / (1 + inflationPct / 100) - 1) * 100;

// ───────────────────────── Objetivo ─────────────────────────

/// Cuánto dinero en cada cuenta para cobrar [monthlyTarget] al mes, llenando primero la que más paga (neto o bruto)
/// hasta su límite. Es el reparto que necesita menos dinero. [month]: con la tasa de qué mes (1 = la de hoy).
class Allocation {
  final Map<String, double> amounts;

  /// Lo que se cobraría al mes con ese reparto.
  final double gross, net;

  /// false: con los límites de las cuentas no se llega ([amounts] llena todo lo que rinde).
  final bool reachable;
  const Allocation(this.amounts, this.gross, this.net, this.reachable);

  double get total => amounts.values.fold(0.0, (a, b) => a + b);
}

List<SimAccount> _byYield(List<SimAccount> accounts, bool net, int month) {
  double f(SimAccount a) => net ? a.netMonthly(month) : a.monthlyRate(month);
  return [...accounts.where((a) => f(a) > 0)]..sort((a, b) => f(b).compareTo(f(a)));
}

Allocation _income(List<SimAccount> accounts, Map<String, double> amounts, bool reachable, int month) {
  var g = 0.0, n = 0.0;
  for (final a in accounts) {
    final x = amounts[a.id] ?? 0;
    final base = a.cap == null ? x : math.min(x, a.cap!);
    g += base * a.monthlyRate(month);
    n += base * a.netMonthly(month);
  }
  return Allocation(amounts, g, n, reachable);
}

/// Reparto para cobrar [monthlyTarget] al mes ([net]: después de la retención).
Allocation allocateForTarget(List<SimAccount> accounts, double monthlyTarget, {bool net = true, int month = 1}) {
  final amounts = {for (final a in accounts) a.id: 0.0};
  var rest = monthlyTarget;
  for (final a in _byYield(accounts, net, month)) {
    if (rest <= 1e-9) break;
    final f = net ? a.netMonthly(month) : a.monthlyRate(month);
    final put = math.min(rest / f, a.cap ?? double.infinity);
    amounts[a.id] = put;
    rest -= put * f;
  }
  return _income(accounts, amounts, rest <= 0.005, month);
}

/// El mejor reparto de [money] (lo que más rinde neto): primero la que más paga, hasta su límite. Lo que sobra cuando
/// todas están llenas se queda en la última (la que menos paga) sin rendir de más.
Allocation allocateMoney(List<SimAccount> accounts, double money, {int month = 1}) {
  final amounts = {for (final a in accounts) a.id: 0.0};
  var left = money;
  final order = _byYield(accounts, true, month);
  for (final a in order) {
    if (left <= 0) break;
    final put = math.min(left, a.cap ?? double.infinity);
    amounts[a.id] = put;
    left -= put;
  }
  if (left > 0) {
    // Nada más rinde: se queda donde ya estaba (la última del orden, o la primera cuenta si ninguna rinde).
    final where = order.isNotEmpty ? order.last.id : (accounts.isEmpty ? null : accounts.first.id);
    if (where != null) amounts[where] = amounts[where]! + left;
  }
  return _income(accounts, amounts, true, month);
}

/// Un movimiento sugerido para repartir mejor lo que ya hay.
class SimMove {
  final String fromId, toId;
  final double amount;
  const SimMove(this.fromId, this.toId, this.amount);
}

/// Movimientos para pasar de los saldos de hoy al mejor reparto, y cuánto más neto al mes daría.
({List<SimMove> moves, double gainMonthly}) suggestMoves(List<SimAccount> accounts, {int month = 1}) {
  final today = {for (final a in accounts) a.id: math.max(0.0, a.balance)};
  final money = today.values.fold(0.0, (a, b) => a + b);
  // Lo que rinde se llena por orden; lo que no cabe en ningún límite se queda donde está (no se mueve por moverlo).
  final fill = {for (final a in accounts) a.id: 0.0};
  var left = money;
  for (final a in _byYield(accounts, true, month)) {
    if (left <= 0) break;
    final put = math.min(left, a.cap ?? double.infinity);
    fill[a.id] = put;
    left -= put;
  }
  final best = {...fill};
  for (final a in accounts) {
    if (left <= 1e-9) break;
    final stay = math.min(left, math.max(0.0, today[a.id]! - fill[a.id]!));
    best[a.id] = best[a.id]! + stay;
    left -= stay;
  }
  final gain = _income(accounts, best, true, month).net - _income(accounts, today, true, month).net;
  if (gain <= 0.005) return (moves: const <SimMove>[], gainMonthly: 0.0);
  final src = [for (final a in accounts) if (today[a.id]! - best[a.id]! > 0.5) (a.id, today[a.id]! - best[a.id]!)];
  final dst = [for (final a in accounts) if (best[a.id]! - today[a.id]! > 0.5) (a.id, best[a.id]! - today[a.id]!)];
  final moves = <SimMove>[];
  var i = 0, j = 0;
  var si = src.isEmpty ? 0.0 : src[0].$2, dj = dst.isEmpty ? 0.0 : dst[0].$2;
  while (i < src.length && j < dst.length) {
    final v = math.min(si, dj);
    if (v > 0.5) moves.add(SimMove(src[i].$1, dst[j].$1, v));
    si -= v;
    dj -= v;
    if (si <= 0.5 && ++i < src.length) si = src[i].$2;
    if (dj <= 0.5 && ++j < dst.length) dj = dst[j].$2;
  }
  return (moves: moves, gainMonthly: gain);
}

/// Meses hasta cobrar [monthlyTarget] ahorrando [monthlySaving] al mes y repartiendo todo lo mejor posible (los
/// intereses también se suman). 0 = ya se cobra; null = no se llega en [maxMonths] (o los límites no dan).
int? monthsToTarget(List<SimAccount> accounts, double monthlyTarget, double monthlySaving,
    {bool net = true, int maxMonths = 600}) {
  if (!allocateForTarget(accounts, monthlyTarget, net: net).reachable) return null;
  var money = accounts.fold(0.0, (a, b) => a + math.max(0.0, b.balance));
  for (var m = 0; m <= maxMonths; m++) {
    final best = allocateMoney(accounts, money);
    if ((net ? best.net : best.gross) >= monthlyTarget - 0.005) return m;
    money += monthlySaving + best.net;
    if (monthlySaving <= 0 && best.net <= 0) return null;
  }
  return null;
}
