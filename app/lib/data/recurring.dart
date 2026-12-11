import 'dart:math' as math;

import 'package:drift/drift.dart';

import '../core/business_days.dart';
import '../core/ids.dart';
import 'db.dart';

/// Fechas de un programado: inicio + n·intervalo, sin pasarse del fin de mes (31 → 30/28).
List<String> occurrences({
  required String start,
  required String freq,
  required int interval,
  String? afterExclusive,
  required String until,
  String? end,
}) {
  final s = parseDateKey(start);
  final out = <String>[];
  // «Una sola vez» (una cita: el peluquero a las 10:30): solo la fecha de inicio.
  if (freq == 'once') {
    final inRange = start.compareTo(until) <= 0 && (end == null || start.compareTo(end) <= 0);
    return inRange && (afterExclusive == null || start.compareTo(afterExclusive) > 0) ? [start] : const [];
  }
  // Un intervalo 0 o negativo (dato raro, p. ej. importado) repetiría la misma fecha: se toma como 1.
  if (interval < 1) interval = 1;
  // Empezar cerca de [afterExclusive] (un diario de hace muchos años no debe agotar el límite de vueltas).
  var n0 = 0;
  if (afterExclusive != null && afterExclusive.compareTo(start) > 0) {
    final a = parseDateKey(afterExclusive);
    final step = switch (freq) {
      'day' => a.difference(s).inDays ~/ interval,
      'week' => a.difference(s).inDays ~/ (7 * interval),
      'year' => (a.year - s.year) ~/ interval,
      _ => ((a.year - s.year) * 12 + a.month - s.month) ~/ interval,
    };
    n0 = math.max(0, step - 1);
  }
  for (var n = n0; n < n0 + 5000; n++) {
    final d = switch (freq) {
      'day' => DateTime(s.year, s.month, s.day + n * interval),
      'week' => DateTime(s.year, s.month, s.day + 7 * n * interval),
      'year' => _addMonths(s, 12 * n * interval),
      _ => _addMonths(s, n * interval),
    };
    final k = dateKey(d);
    if (k.compareTo(until) > 0 || (end != null && k.compareTo(end) > 0)) break;
    if (afterExclusive == null || k.compareTo(afterExclusive) > 0) out.add(k);
  }
  return out;
}

DateTime _addMonths(DateTime d, int months) {
  final y = d.year + ((d.month - 1 + months) ~/ 12);
  final m = (d.month - 1 + months) % 12 + 1;
  final last = DateTime(y, m + 1, 0).day;
  return DateTime(y, m, math.min(d.day, last));
}

/// Fechas de pago de una cuenta remunerada en (after, until].
List<String> payDates({required String frequency, required int payDay, required String after, required String until}) {
  final a = parseDateKey(after);
  final u = parseDateKey(until);
  final out = <String>[];
  var d = addDays(a, 1);
  while (!d.isAfter(u)) {
    final ok = switch (frequency) {
      'daily' => true,
      'weekly' => d.weekday == payDay,
      'quarterly' => d.day == math.min(payDay, DateTime(d.year, d.month + 1, 0).day) && (d.month - 1) % 3 == 0,
      'yearly' => d.day == math.min(payDay, DateTime(d.year, d.month + 1, 0).day) && d.month == 1,
      _ => d.day == math.min(payDay, DateTime(d.year, d.month + 1, 0).day),
    };
    if (ok) out.add(dateKey(d));
    d = addDays(d, 1);
  }
  return out;
}

int periodsPerYear(String frequency) => switch (frequency) {
      'daily' => 365,
      'weekly' => 52,
      'quarterly' => 4,
      'yearly' => 1,
      _ => 12,
    };

/// Tasa de un periodo a partir de la regla.
double periodRate(InterestRule r) {
  final rate = (double.tryParse(r.rate.replaceAll(',', '.')) ?? 0) / 100;
  if (r.rateType == 'period') return rate;
  final n = periodsPerYear(r.frequency);
  return r.compound ? math.pow(1 + rate, 1 / n) - 1 : rate / n;
}

/// Genera ocurrencias de programados e intereses de cuentas remuneradas. Idempotente: los IDs son
/// deterministas, así que repetirlo (o hacerlo en dos dispositivos) nunca duplica nada.
class Recurring {
  final AppDatabase db;
  Recurring(this.db);

  Future<void> runAll({DateTime? now, int horizonDays = 60}) async {
    final today = dateKey(now ?? DateTime.now());
    final horizon = dateKey(addDays(now ?? DateTime.now(), horizonDays));
    await materializeSchedules(today: today, horizon: horizon);
    await accrueInterest(today: today);
  }

  // ───────────────────────── Programados ─────────────────────────

  /// Calendario de días hábiles según los ajustes (festivos nacionales y de Madrid, y lo puesto a mano).
  Future<BusinessCalendar> calendar() async =>
      BusinessCalendar.fromPrefs({for (final p in await db.select(db.prefs).get()) p.key: p.value});

  Future<void> materializeSchedules({required String today, required String horizon}) async {
    final list = await (db.select(db.schedules)..where((x) => x.deletedAt.isNull())).get();
    final now = nowMs();
    final cal = list.any((x) => x.businessDay) ? await calendar() : null;
    // Los que van en día hábil: lo aún no pagado se recoloca (por si cambiaron los festivos).
    if (cal != null) {
      for (final sc in list.where((x) => x.businessDay)) {
        final planned = await (db.select(db.txns)
              ..where((t) => t.scheduleId.equals(sc.id) & t.status.equals('planned') & t.deletedAt.isNull() & t.occurrenceDate.isNotNull()))
            .get();
        for (final t in planned) {
          final want = cal.adjust(t.occurrenceDate!);
          if (want != t.date) {
            await (db.update(db.txns)..where((x) => x.id.equals(t.id))).write(TxnsCompanion(date: Value(want), updatedAt: Value(now)));
          }
        }
      }
    }
    for (final sc in list) {
      final dates = occurrences(
        start: sc.startDate, freq: sc.freq, interval: sc.interval,
        afterExclusive: sc.lastGenerated, until: horizon, end: sc.endDate,
      );
      if (dates.isEmpty) continue;
      await db.transaction(() async {
        for (final d in dates) {
          final txnId = deterministicId('schedule:${sc.id}', d);
          // La ocurrencia es la fecha nominal; el movimiento, en el día hábil que toque si el programado lo pide.
          final date = sc.businessDay && cal != null ? cal.adjust(d) : d;
          final paid = sc.autoPost && date.compareTo(today) <= 0;
          await db.into(db.txns).insert(
                TxnsCompanion.insert(
                  id: txnId, createdAt: now, updatedAt: now, jarId: sc.jarId, date: date, time: Value(sc.time), kind: sc.kind,
                  note: Value(sc.note), status: Value(paid ? 'paid' : 'planned'),
                  scheduleId: Value(sc.id), occurrenceDate: Value(d),
                ),
                mode: InsertMode.insertOrIgnore,
              );
          for (final l in await _scheduleLines(sc, txnId, now)) {
            await db.into(db.txnLines).insert(l, mode: InsertMode.insertOrIgnore);
          }
        }
        await (db.update(db.schedules)..where((x) => x.id.equals(sc.id)))
            .write(SchedulesCompanion(lastGenerated: Value(dates.last), updatedAt: Value(now)));
      });
    }
    // Las automáticas cuya fecha ya llegó pasan a pagadas.
    await db.customUpdate(
      '''
      UPDATE transactions SET status = 'paid', updated_at = ?
      WHERE status = 'planned' AND deleted_at IS NULL AND date <= ?
        AND schedule_id IN (SELECT id FROM schedules WHERE auto_post = 1 AND deleted_at IS NULL)
      ''',
      variables: [Variable.withInt(now), Variable.withString(today)],
      updates: {db.txns},
    );
  }

  Future<List<TxnLinesCompanion>> _scheduleLines(Schedule sc, String txnId, int now) async {
    final acc = await (db.select(db.accounts)..where((a) => a.id.equals(sc.accountId))).getSingleOrNull();
    if (acc == null) return const [];
    TxnLinesCompanion line(int i, {String? account, String? category, required int amount, required String currency, required int base}) =>
        TxnLinesCompanion.insert(
          id: deterministicId(txnId, 'l$i'), createdAt: now, updatedAt: now, jarId: sc.jarId, transactionId: txnId,
          accountId: Value(account), categoryId: Value(category), amountMinor: amount, currency: Value(currency),
          baseMinor: base, sort: Value(i),
        );
    switch (sc.kind) {
      case 'transfer':
        final to = await (db.select(db.accounts)..where((a) => a.id.equals(sc.toAccountId ?? ''))).getSingleOrNull();
        if (to == null) return const [];
        return [
          line(0, account: acc.id, amount: -sc.amountMinor, currency: acc.currency, base: -sc.amountMinor),
          line(1, account: to.id, amount: sc.toAmountMinor ?? sc.amountMinor, currency: to.currency, base: sc.amountMinor),
        ];
      default:
        if (sc.categoryId == null) return const [];
        final sign = sc.kind == 'expense' ? -1 : 1;
        return [
          line(0, account: acc.id, amount: sign * sc.amountMinor, currency: acc.currency, base: sign * sc.amountMinor),
          line(1, category: sc.categoryId, amount: -sign * sc.amountMinor, currency: acc.currency, base: -sign * sc.amountMinor),
        ];
    }
  }

  // ───────────────────────── Intereses ─────────────────────────

  Future<void> accrueInterest({required String today}) async {
    final rules = await (db.select(db.interestRules)
          ..where((r) => r.deletedAt.isNull())
          ..orderBy([(r) => OrderingTerm.asc(r.validFrom)]))
        .get();
    for (final h in _ruleHistories(rules, today).values) {
      final r = h.current;
      final acc = await (db.select(db.accounts)..where((a) => a.id.equals(r.accountId) & a.deletedAt.isNull())).getSingleOrNull();
      if (acc == null) continue;
      final dates = payDates(frequency: r.frequency, payDay: r.payDay, after: h.from, until: today);
      var prev = h.from;
      for (final d in dates) {
        // Cada día del periodo con la regla que regía ese día: si a mitad cambia el tipo (un cambio hecho hoy o el fin
        // de una promoción), el abono se reparte por días entre el de antes y el de después.
        await _accrueOne(h, acc, prev, d);
        prev = d;
      }
      if (dates.isNotEmpty) {
        await (db.update(db.interestRules)..where((x) => x.id.equals(r.id)))
            .write(InterestRulesCompanion(lastPaid: Value(dates.last), updatedAt: Value(nowMs())));
      }
    }
  }

  /// Las reglas de cada cuenta en el tiempo: la de hoy ([today]), desde cuándo hay que abonar (el último pago de
  /// cualquiera de sus reglas) y cuál regía en cada fecha. Las reglas con fecha futura (fin de una promoción) aún no
  /// cuentan hasta su día.
  Map<String, _RuleHistory> _ruleHistories(List<InterestRule> rules, String today) {
    final byAccount = <String, List<InterestRule>>{};
    for (final r in rules) {
      (byAccount[r.accountId] ??= []).add(r);
    }
    final out = <String, _RuleHistory>{};
    for (final e in byAccount.entries) {
      final list = e.value..sort((a, b) => a.validFrom.compareTo(b.validFrom));
      final valid = [for (final r in list) if (r.validFrom.compareTo(today) <= 0) r];
      if (valid.isEmpty) continue;
      final current = valid.last;
      // Desde el último abono de cualquiera de sus reglas (la de después de una promoción nace sin abonos: sigue
      // donde lo dejó la anterior); sin ninguno, desde que rige la de hoy.
      String? from;
      for (final r in valid) {
        if (r.lastPaid != null && (from == null || r.lastPaid!.compareTo(from) > 0)) from = r.lastPaid!;
      }
      from ??= current.validFrom;
      out[e.key] = _RuleHistory(current, from, valid);
    }
    return out;
  }

  /// Saldo diario de la cuenta en (from, to]: pagados + intereses pendientes si es compuesta.
  Future<List<int>> _dailyBalances(Account acc, String from, String to, {required bool includePendingYields}) async {
    final rows = await db.customSelect(
      '''
      SELECT t.date AS d, SUM(l.amount_minor) AS v FROM transaction_lines l JOIN transactions t ON t.id = l.transaction_id
      WHERE l.account_id = ? AND l.deleted_at IS NULL AND t.deleted_at IS NULL AND t.date <= ?
        AND (t.status = 'paid' OR (? = 1 AND t.kind = 'yield'))
      GROUP BY t.date ORDER BY t.date
      ''',
      variables: [Variable.withString(acc.id), Variable.withString(to), Variable.withInt(includePendingYields ? 1 : 0)],
    ).get();
    final deltas = {for (final r in rows) r.read<String>('d'): r.read<int>('v')};
    var bal = deltas.entries.where((e) => e.key.compareTo(from) <= 0).fold(0, (x, e) => x + e.value);
    final out = <int>[];
    var d = addDays(parseDateKey(from), 1);
    final end = parseDateKey(to);
    while (!d.isAfter(end)) {
      bal += deltas[dateKey(d)] ?? 0;
      out.add(bal);
      d = addDays(d, 1);
    }
    return out;
  }

  /// Saldos diarios en (from, to] de la cuenta y de las que comparten su remuneración según [r] (misma hucha y moneda).
  Future<List<int>> _pooledBalances(Account acc, InterestRule r, String from, String to) async {
    final daily = await _dailyBalances(acc, from, to, includePendingYields: r.compound);
    for (final id in r.pooled) {
      final other = await (db.select(db.accounts)
            ..where((a) => a.id.equals(id) & a.deletedAt.isNull() & a.jarId.equals(acc.jarId) & a.currency.equals(acc.currency)))
          .getSingleOrNull();
      if (other == null) continue;
      final more = await _dailyBalances(other, from, to, includePendingYields: r.compound);
      for (var i = 0; i < daily.length && i < more.length; i++) {
        daily[i] += more[i];
      }
    }
    return daily;
  }

  static double _wh(InterestRule r) => (double.tryParse(r.withholdingPct.replaceAll(',', '.')) ?? 0) / 100;

  /// Interés de (from, to] dentro de un periodo de [periodDays] días: por tramos de días con la misma regla, cada uno
  /// con su saldo (medio o del último día del tramo), su límite, su tipo y su retención, en proporción a sus días.
  /// Con una sola regla es lo de siempre: saldo × tipo del periodo.
  Future<({double gross, double net, int base})> _periodInterest(Account acc, _RuleHistory h, String from, String to, int periodDays) async {
    final end = parseDateKey(to);
    var segStart = parseDateKey(from);
    var gross = 0.0, net = 0.0;
    var lastBase = 0;
    var d = addDays(segStart, 1);
    while (!d.isAfter(end) && periodDays > 0) {
      final r = h.at(dateKey(d));
      var e = d;
      while (true) {
        final n = addDays(e, 1);
        if (n.isAfter(end) || h.at(dateKey(n)).id != r.id) break;
        e = n;
      }
      final days = e.difference(segStart).inDays;
      final daily = await _pooledBalances(acc, r, dateKey(segStart), dateKey(e));
      if (daily.isNotEmpty) {
        var base = r.basis == 'end' ? daily.last : (daily.reduce((a, b) => a + b) / daily.length).round();
        if (r.capMinor != null) base = math.min(base, r.capMinor!);
        lastBase = base;
        if (base > 0) {
          final g = base * periodRate(r) * days / periodDays;
          gross += g;
          net += g * (1 - _wh(r));
        }
      }
      segStart = e;
      d = addDays(e, 1);
    }
    return (gross: gross, net: net, base: lastBase);
  }

  Future<void> _accrueOne(_RuleHistory h, Account acc, String from, String payDate) async {
    final txnId = deterministicId('yield:${acc.id}', payDate);
    final exists = await (db.select(db.txns)..where((t) => t.id.equals(txnId))).getSingleOrNull();
    if (exists != null) return;
    final periodDays = parseDateKey(payDate).difference(parseDateKey(from)).inDays;
    final i = await _periodInterest(acc, h, from, payDate, periodDays);
    final net = i.net.round();
    if (net <= 0) return;
    final grossMinor = i.gross.round();
    final r = h.at(payDate); // la de ese día: confirmar o no y la categoría
    final categoryId = r.incomeCategoryId ?? await _defaultInterestCategory(acc.jarId);
    final now = nowMs();
    await db.transaction(() async {
      await db.into(db.txns).insert(TxnsCompanion.insert(
            id: txnId, createdAt: now, updatedAt: now, jarId: acc.jarId, date: payDate, kind: 'yield',
            status: Value(r.autoConfirm ? 'paid' : 'planned'), pendingConfirmation: Value(!r.autoConfirm),
          ));
      final memo = grossMinor != net ? 'gross=$grossMinor;withholding=${grossMinor - net}' : '';
      await db.into(db.txnLines).insert(TxnLinesCompanion.insert(
            id: deterministicId(txnId, 'l0'), createdAt: now, updatedAt: now, jarId: acc.jarId, transactionId: txnId,
            accountId: Value(acc.id), amountMinor: net, currency: Value(acc.currency), baseMinor: net, memo: Value(memo),
          ));
      await db.into(db.txnLines).insert(TxnLinesCompanion.insert(
            id: deterministicId(txnId, 'l1'), createdAt: now, updatedAt: now, jarId: acc.jarId, transactionId: txnId,
            categoryId: Value(categoryId), amountMinor: -net, currency: Value(acc.currency), baseMinor: -net, sort: const Value(1),
          ));
    });
  }

  /// Lo que lleva acumulado cada cuenta remunerada de [jarId] desde el último abono (como «Interés en 24 días» de
  /// los bancos), con el mismo cálculo que el abono: saldo medio (o del día) del periodo, también de las cuentas con
  /// las que comparte la remuneración, con su límite, y la parte proporcional de los días que van. También la
  /// estimación del abono completo con el saldo de hoy.
  Future<List<InterestAccrual>> accruals(String jarId, {String? today}) async {
    final now = today ?? dateKey(DateTime.now());
    final rules = await (db.select(db.interestRules)
          ..where((r) => r.deletedAt.isNull() & r.jarId.equals(jarId))
          ..orderBy([(r) => OrderingTerm.asc(r.validFrom)]))
        .get();
    final out = <InterestAccrual>[];
    for (final h in _ruleHistories(rules, now).values) {
      final r = h.current;
      final acc = await (db.select(db.accounts)..where((a) => a.id.equals(r.accountId) & a.deletedAt.isNull())).getSingleOrNull();
      if (acc == null) continue;
      final from = h.from;
      final next = payDates(frequency: r.frequency, payDay: r.payDay, after: from, until: dateKey(addDays(parseDateKey(from), 400)))
          .firstOrNull;
      if (next == null) continue;
      final until = now.compareTo(next) < 0 ? now : next;
      final periodDays = parseDateKey(next).difference(parseDateKey(from)).inDays;
      final elapsed = parseDateKey(until).difference(parseDateKey(from)).inDays.clamp(0, periodDays);
      final pooled = <Account>[];
      for (final id in r.pooled) {
        final o = await (db.select(db.accounts)
              ..where((a) => a.id.equals(id) & a.deletedAt.isNull() & a.jarId.equals(acc.jarId) & a.currency.equals(acc.currency)))
            .getSingleOrNull();
        if (o != null) pooled.add(o);
      }
      // Lo acumulado hasta hoy, con el mismo cálculo que el abono (por tramos si cambia el tipo); la estimación del
      // abono completo: eso más lo que falta del periodo con el saldo de hoy y la regla de hoy.
      final acc0 = elapsed > 0 ? await _periodInterest(acc, h, from, until, periodDays) : (gross: 0.0, net: 0.0, base: 0);
      final firstDay = dateKey(addDays(parseDateKey(from), 1));
      final todayBal = (await _pooledBalances(acc, r, from, firstDay.compareTo(now) > 0 ? firstDay : now)).lastOrNull ?? 0;
      final capped = r.capMinor == null ? todayBal : math.min(todayBal, r.capMinor!);
      final wh = _wh(r);
      final rest = capped <= 0 || periodDays <= 0 ? 0.0 : capped * periodRate(r) * (periodDays - elapsed) / periodDays;
      final gross = acc0.gross;
      final base = acc0.base;
      final projectedNet = acc0.net + rest * (1 - wh);
      out.add(InterestAccrual(
        account: acc,
        rule: r,
        pooled: pooled,
        from: from,
        nextPay: next,
        daysToPay: parseDateKey(next).difference(parseDateKey(now)).inDays.clamp(0, 400),
        elapsedDays: elapsed,
        periodDays: periodDays,
        baseMinor: base,
        withholdingPct: wh * 100,
        grossMinor: gross.round(),
        netMinor: acc0.net.round(),
        projectedNetMinor: projectedNet.round(),
      ));
    }
    return out;
  }

  /// Categoría de ingreso para intereses: «Intereses › Cuentas remuneradas» o «Intereses», o la crea.
  Future<String> _defaultInterestCategory(String jarId) async {
    final cats = await (db.select(db.categories)
          ..where((c) => c.jarId.equals(jarId) & c.kind.equals('income') & c.deletedAt.isNull()))
        .get();
    for (final name in ['Cuentas remuneradas', 'Savings interest', 'Intereses', 'Interest']) {
      final c = cats.where((c) => c.name.toLowerCase() == name.toLowerCase()).firstOrNull;
      if (c != null) return c.id;
    }
    final c = cats.where((c) => c.name.toLowerCase().contains('interes') || c.name.toLowerCase().contains('interest')).firstOrNull;
    if (c != null) return c.id;
    // ID fijo por hucha: si dos dispositivos sincronizados la crean a la vez, es la misma categoría.
    final id = deterministicId('interest-category', jarId);
    final now = nowMs();
    await db.into(db.categories).insert(
        CategoriesCompanion.insert(id: id, createdAt: now, updatedAt: now, jarId: jarId, kind: 'income', name: 'Intereses', icon: const Value('savings')),
        mode: InsertMode.insertOrReplace);
    return id;
  }
}

/// Las reglas de una cuenta en el tiempo (ver [Recurring._ruleHistories]).
class _RuleHistory {
  final InterestRule current;
  final String from;
  final List<InterestRule> valid; // las que ya rigen, de la más vieja a la más nueva
  const _RuleHistory(this.current, this.from, this.valid);

  /// La regla que regía el día [date].
  InterestRule at(String date) {
    var r = valid.first;
    for (final x in valid) {
      if (x.validFrom.compareTo(date) <= 0) r = x;
    }
    return r;
  }
}

/// Interés acumulado de una cuenta remunerada desde su último abono ([Recurring.accruals]).
class InterestAccrual {
  final Account account;
  final InterestRule rule;

  /// Las otras cuentas con las que comparte la remuneración (cuentan sus saldos).
  final List<Account> pooled;
  final String from, nextPay;
  final int daysToPay, elapsedDays, periodDays;

  /// Saldo sobre el que se calcula (medio o del día, con el límite) y lo acumulado: bruto, retención y neto.
  final int baseMinor, grossMinor, netMinor;
  final double withholdingPct;

  /// Lo que se cobraría neto en el próximo abono si el saldo siguiera como hoy.
  final int projectedNetMinor;
  const InterestAccrual({
    required this.account,
    required this.rule,
    required this.pooled,
    required this.from,
    required this.nextPay,
    required this.daysToPay,
    required this.elapsedDays,
    required this.periodDays,
    required this.baseMinor,
    required this.grossMinor,
    required this.netMinor,
    required this.withholdingPct,
    required this.projectedNetMinor,
  });
  int get withholdingMinor => grossMinor - netMinor;

  /// Estimación neta al mes y al año con el saldo de hoy (abonos por año × el abono completo).
  int get monthlyNetMinor => (projectedNetMinor * periodsPerYear(rule.frequency) / 12).round();
  int get yearlyNetMinor => (projectedNetMinor * periodsPerYear(rule.frequency)).round();
  String get currency => account.currency;
}
