import 'dart:math' as math;

import 'package:drift/drift.dart';

import '../core/ids.dart';
import '../core/money.dart';
import '../core/remuneration_sim.dart';
import 'db.dart';
import 'recurring.dart' show occurrences;

/// Lo que necesita la calculadora de remuneración de las cuentas de verdad: cada cuenta remunerada (las que comparten
/// remuneración, juntas) con su saldo de hoy y su regla, en la moneda base; y los programados que tocan esas cuentas.
class RemunerationInputs {
  final List<SimAccount> accounts;

  /// Cuenta de verdad → cuenta de la simulación (las de una remuneración compartida van a la que cobra).
  final Map<String, String> simIdOf;
  final List<Schedule> schedules;

  /// Moneda de cada cuenta de verdad (para pasar los programados a la moneda base).
  final Map<String, String> currencyOf;
  const RemunerationInputs(this.accounts, this.simIdOf, this.schedules, this.currencyOf);

  static const empty = RemunerationInputs([], {}, [], {});
}

double _num(String s) => double.tryParse(s.replaceAll(',', '.')) ?? 0;

/// Carga las cuentas remuneradas de [jarId]. [balances]: saldo de hoy de cada cuenta (céntimos, su moneda).
Future<RemunerationInputs> loadRemunerationInputs(AppDatabase db, String jarId,
    {required Map<String, int> balances, required String base, required Map<String, double> rates, required DateTime start, DateTime? today}) async {
  final now = dateKey(today ?? DateTime.now());
  final rules = await (db.select(db.interestRules)
        ..where((r) => r.deletedAt.isNull() & r.jarId.equals(jarId))
        ..orderBy([(r) => OrderingTerm.asc(r.validFrom)]))
      .get();
  final accounts = {
    for (final a in await (db.select(db.accounts)..where((a) => a.jarId.equals(jarId) & a.deletedAt.isNull())).get()) a.id: a,
  };
  // La regla de hoy de cada cuenta y, si hay, la siguiente (un cambio de tipo ya apuntado con fecha futura).
  final current = <String, InterestRule>{}, next = <String, InterestRule>{};
  for (final r in rules) {
    if (r.validFrom.compareTo(now) <= 0) {
      current[r.accountId] = r;
    } else {
      next.putIfAbsent(r.accountId, () => r);
    }
  }
  double toBase(int minor, String currency) => Money.convert(minor, currency, base, rates) / 100;
  final sims = <SimAccount>[];
  final simIdOf = <String, String>{};
  int monthOf(String date) {
    final d = parseDateKey(date);
    // Un cambio que llega antes de que empiece la simulación (lo que queda de este mes) rige desde el primer mes.
    return math.max(1, (d.year - start.year) * 12 + d.month - start.month + 1);
  }

  // Las que tienen tipo hoy y las que solo lo tienen desde una fecha futura (al 0 % hasta entonces).
  for (final id in {...current.keys, ...next.keys}) {
    final r = current[id], nx = next[id];
    final rule = r ?? nx!;
    final acc = accounts[id];
    if (acc == null) continue;
    final members = [acc, for (final pid in rule.pooled) if (accounts[pid] case final o? when o.currency == acc.currency) o];
    final bal = members.fold(0.0, (s, a) => s + toBase(balances[a.id] ?? 0, a.currency));
    for (final m in members) {
      simIdOf[m.id] = acc.id;
    }
    sims.add(SimAccount(
      id: acc.id,
      name: members.map((m) => m.name).join(' + '),
      balance: bal,
      ratePct: r == null ? 0 : _num(r.rate),
      ratePerPeriod: rule.rateType == 'period',
      frequency: rule.frequency,
      compound: rule.compound,
      cap: rule.capMinor == null ? null : toBase(rule.capMinor!, acc.currency),
      withholdingPct: _num(rule.withholdingPct),
      changeMonth: nx == null ? null : monthOf(nx.validFrom),
      changeRatePct: nx == null ? null : _num(nx.rate),
    ));
  }
  sims.sort((a, b) => b.netMonthly(1).compareTo(a.netMonthly(1)));
  final schedules = await (db.select(db.schedules)..where((s) => s.jarId.equals(jarId) & s.deletedAt.isNull())).get();
  final touching = [
    for (final s in schedules)
      if (simIdOf.containsKey(s.accountId) || (s.toAccountId != null && simIdOf.containsKey(s.toAccountId))) s,
  ];
  return RemunerationInputs(sims, simIdOf, touching, {for (final a in accounts.values) a.id: a.currency});
}

/// Los programados de verdad como movimientos de la simulación, durante [months] meses desde [start]. Lo que va de una
/// cuenta que no está en la simulación a una que sí cuenta como dinero de fuera (y al revés, como una retirada).
List<SimEvent> scheduledEvents(RemunerationInputs inp, {required DateTime start, required int months, required String base, required Map<String, double> rates}) {
  final from = dateKey(addDays(start, -1));
  final until = dateKey(DateTime(start.year, start.month + months, 0));
  final out = <SimEvent>[];
  for (final s in inp.schedules) {
    final cur = inp.currencyOf[s.accountId] ?? base;
    final amount = Money.convert(s.amountMinor.abs(), cur, base, rates) / 100;
    if (amount <= 0) continue;
    final a = inp.simIdOf[s.accountId];
    final b = s.toAccountId == null ? null : inp.simIdOf[s.toAccountId];
    final (String? src, String? dst) = switch (s.kind) {
      'transfer' => (a, b),
      'income' => (null, a),
      _ => (a, null),
    };
    if (src == dst) continue; // dentro de la misma cuenta (o de la misma remuneración compartida), o nada que ver
    for (final d in occurrences(start: s.startDate, freq: s.freq, interval: s.interval, afterExclusive: from, until: until, end: s.endDate)) {
      final dt = parseDateKey(d);
      final m = (dt.year - start.year) * 12 + dt.month - start.month + 1;
      out.add(SimEvent(month: m, amount: amount, fromId: src, toId: dst));
    }
  }
  return out;
}
