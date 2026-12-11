import 'dart:math' as math;

import 'package:drift/drift.dart';
import 'package:tupucash_core/tupucash_core.dart' show InflationSeries;

import '../core/ids.dart';
import '../core/money.dart';
import 'db.dart';
import 'repository.dart';

/// Periodo de un informe (fechas incluidas).
class Period {
  final DateTime from;
  final DateTime to;
  const Period(this.from, this.to);

  String get fromKey => dateKey(from);
  String get toKey => dateKey(to);
  int get days => DateTime(to.year, to.month, to.day).difference(DateTime(from.year, from.month, from.day)).inDays + 1;

  static Period month(DateTime d) => Period(DateTime(d.year, d.month, 1), DateTime(d.year, d.month + 1, 0));
  static Period quarter(DateTime d) {
    final q = (d.month - 1) ~/ 3;
    return Period(DateTime(d.year, q * 3 + 1, 1), DateTime(d.year, q * 3 + 4, 0));
  }

  static Period year(int y) => Period(DateTime(y, 1, 1), DateTime(y, 12, 31));

  /// Mismo tamaño, desplazado n veces (meses, trimestres y años completos se mantienen completos).
  Period shift(int n) {
    final isMonthBlock = from.day == 1 && addDays(to, 1).day == 1;
    if (isMonthBlock) {
      final months = (to.year - from.year) * 12 + to.month - from.month + 1;
      return Period(DateTime(from.year, from.month + n * months, 1), DateTime(from.year, from.month + (n + 1) * months, 0));
    }
    return Period(addDays(from, n * days), addDays(to, n * days));
  }

  /// Periodo anterior del mismo tamaño (para comparar).
  Period get previous => shift(-1);
}

/// Una fila del desglose por categoría (con sus subcategorías).
class CategoryAmount {
  final Category category;
  final int amount; // en moneda de la hucha, positivo
  final List<CategoryAmount> children;
  const CategoryAmount(this.category, this.amount, [this.children = const []]);
}

class ReportsRepo {
  final Repository repo;
  ReportsRepo(this.repo);
  AppDatabase get db => repo.db;

  /// Movimientos pagados (o también planificados) de un periodo, sin saldos iniciales.
  Future<List<TxnView>> txns(String jarId, Period p, {bool includePlanned = false, Set<String>? accountIds}) async {
    final list = await repo.txnsBetween(jarId, p.fromKey, p.toKey);
    return list.where((v) {
      if (!includePlanned && v.txn.status != 'paid') return false;
      if (accountIds != null && accountIds.isNotEmpty && !v.lines.any((l) => accountIds.contains(l.accountId))) return false;
      return true;
    }).toList();
  }

  /// Desglose de gastos o ingresos por categoría raíz y subcategoría (respeta los repartos).
  Future<List<CategoryAmount>> breakdown(String jarId, Period p, String kind, {Set<String>? accountIds, String investmentName = 'Inversión'}) async {
    final cats = {for (final c in await (db.select(db.categories)..where((c) => c.jarId.equals(jarId))).get()) c.id: c};
    final byCat = <String, int>{};
    for (final r in await _categorySums(jarId, p, accountIds)) {
      final c = cats[r.category];
      if (c == null || c.kind != kind) continue;
      byCat[c.id] = (byCat[c.id] ?? 0) + (kind == 'expense' ? r.base : -r.base);
    }
    final roots = <String, Map<String, int>>{};
    for (final e in byCat.entries) {
      final c = cats[e.key]!;
      final root = c.parentId ?? c.id;
      roots.putIfAbsent(root, () => {})[c.id] = e.value;
    }
    final out = <CategoryAmount>[];
    for (final e in roots.entries) {
      final root = cats[e.key];
      if (root == null) continue;
      final total = e.value.values.fold(0, (a, b) => a + b);
      final children = [
        for (final s in e.value.entries)
          if (s.key != e.key) CategoryAmount(cats[s.key]!, s.value),
        if (e.value.containsKey(e.key) && e.value.length > 1) CategoryAmount(root, e.value[e.key]!),
      ]..sort((a, b) => b.amount.compareTo(a.amount));
      out.add(CategoryAmount(root, total, children));
    }
    // Inversión como gasto (ajuste de la hucha): las aportaciones desde cuentas corrientes, como una categoría más.
    if (kind == 'expense' && (accountIds == null || accountIds.isEmpty) && await repo.investmentAsExpense(jarId)) {
      final inv = (await repo.investedByDate(jarId, p.fromKey, p.toKey)).values.fold(0, (a, b) => a + b);
      if (inv != 0) out.add(CategoryAmount(Repository.investmentCategory(jarId, investmentName), inv));
    }
    out.sort((a, b) => b.amount.compareTo(a.amount));
    return out.where((x) => x.amount != 0).toList();
  }

  /// Serie de saldos diarios (en moneda de la hucha) de unas cuentas, muestreada a [points] puntos.
  /// [includePlanned]: suma lo programado (saldo proyectado).
  Future<List<(DateTime, Map<String, int>)>> balanceSeries(String jarId, Period p, List<Account> accounts,
      {bool includePlanned = false, int points = 90}) async {
    final jar = await (db.select(db.jars)..where((j) => j.id.equals(jarId))).getSingle();
    final rates = repo.ratesOf(jar);
    final ids = accounts.map((a) => a.id).toList();
    if (ids.isEmpty) return const [];
    final rows = await db.customSelect(
      '''
      SELECT l.account_id AS a, t.date AS d, SUM(l.amount_minor) AS v FROM transaction_lines l
      JOIN transactions t ON t.id = l.transaction_id
      WHERE t.jar_id = ? AND t.deleted_at IS NULL AND l.deleted_at IS NULL AND t.date <= ?
        AND l.account_id IN (${List.filled(ids.length, '?').join(',')})
        AND (t.status = 'paid' OR ? = 1)
      GROUP BY l.account_id, t.date ORDER BY t.date
      ''',
      variables: [Variable.withString(jarId), Variable.withString(p.toKey), for (final i in ids) Variable.withString(i), Variable.withInt(includePlanned ? 1 : 0)],
    ).get();
    final cur = {for (final a in accounts) a.id: a.currency};
    final deltas = <String, Map<String, int>>{}; // fecha → cuenta → delta
    for (final r in rows) {
      deltas.putIfAbsent(r.read<String>('d'), () => {})[r.read<String>('a')] = r.read<int>('v');
    }
    final running = {for (final i in ids) i: 0};
    final dates = deltas.keys.toList()..sort();
    var di = 0;
    while (di < dates.length && dates[di].compareTo(p.fromKey) < 0) {
      deltas[dates[di]]!.forEach((a, v) => running[a] = running[a]! + v);
      di++;
    }
    final step = (p.days / points).ceil().clamp(1, 100000);
    final out = <(DateTime, Map<String, int>)>[];
    for (var day = 0; day < p.days; day++) {
      final d = addDays(p.from, day);
      final k = dateKey(d);
      while (di < dates.length && dates[di].compareTo(k) <= 0) {
        deltas[dates[di]]!.forEach((a, v) => running[a] = running[a]! + v);
        di++;
      }
      if (day % step == 0 || day == p.days - 1) {
        out.add((d, {for (final i in ids) i: Money.convert(running[i]!, cur[i]!, jar.baseCurrency, rates)}));
      }
    }
    return out;
  }

  /// Meses del periodo (del primero al último), para los informes mensuales.
  static List<DateTime> monthsOf(Period p) =>
      [for (var d = DateTime(p.from.year, p.from.month); !d.isAfter(p.to); d = DateTime(d.year, d.month + 1)) d];

  /// Sumas (en moneda de la hucha) de las líneas de categoría de los movimientos pagados de un periodo, por mes,
  /// categoría y si vienen de un programado. Se suma en SQLite: con años de datos, cargar cada movimiento es lento.
  Future<List<({String month, String category, bool fixed, int base})>> _categorySums(String jarId, Period p, Set<String>? accountIds) async {
    final ids = accountIds == null || accountIds.isEmpty ? null : accountIds.toList();
    final rows = await db.customSelect(
      '''
      SELECT substr(t.date, 1, 7) AS m, l.category_id AS c, (t.schedule_id IS NOT NULL AND t.schedule_id NOT IN (SELECT id FROM schedules WHERE freq = 'once')) AS f, SUM(l.base_minor) AS v
      FROM transaction_lines l JOIN transactions t ON t.id = l.transaction_id
      WHERE t.jar_id = ? AND t.deleted_at IS NULL AND l.deleted_at IS NULL AND t.status = 'paid'
        AND t.date BETWEEN ? AND ? AND t.kind NOT IN ('opening', 'revaluation') AND l.category_id IS NOT NULL
        ${ids == null ? '' : 'AND t.id IN (SELECT a.transaction_id FROM transaction_lines a WHERE a.deleted_at IS NULL AND a.account_id IN (${List.filled(ids.length, '?').join(', ')}))'}
      GROUP BY m, c, f
      ''',
      variables: [
        Variable.withString(jarId),
        Variable.withString(p.fromKey),
        Variable.withString(p.toKey),
        for (final id in ids ?? const <String>[]) Variable.withString(id),
      ],
    ).get();
    return [
      for (final r in rows)
        (month: r.read<String>('m'), category: r.read<String>('c'), fixed: r.read<int>('f') == 1, base: r.read<int>('v')),
    ];
  }

  /// Por mes: ingresos, gastos, gastos fijos (de programados) y gastos/ingresos por categoría raíz.
  Future<List<MonthFlow>> monthly(String jarId, Period p, {Set<String>? accountIds}) async {
    final cats = {for (final c in await (db.select(db.categories)..where((c) => c.jarId.equals(jarId))).get()) c.id: c};
    final out = {for (final m in monthsOf(p)) _mk(m): MonthFlow(m)};
    for (final r in await _categorySums(jarId, p, accountIds)) {
      final f = out[r.month];
      final c = cats[r.category];
      if (f == null || c == null || (c.kind != 'expense' && c.kind != 'income')) continue;
      final root = c.parentId ?? c.id;
      if (c.kind == 'expense') {
        f.expense += r.base;
        if (r.fixed) f.fixedExpense += r.base;
        f.expenseByRoot[root] = (f.expenseByRoot[root] ?? 0) + r.base;
      } else {
        f.income += -r.base;
        f.incomeByRoot[root] = (f.incomeByRoot[root] ?? 0) - r.base;
      }
    }
    if ((accountIds == null || accountIds.isEmpty) && await repo.investmentAsExpense(jarId)) {
      for (final e in (await repo.investedByDate(jarId, p.fromKey, p.toKey)).entries) {
        final f = out[e.key.substring(0, 7)];
        if (f == null) continue;
        f.expense += e.value;
        f.expenseByRoot[Repository.investmentCategoryId] = (f.expenseByRoot[Repository.investmentCategoryId] ?? 0) + e.value;
      }
    }
    return out.values.toList();
  }

  static String _mk(DateTime m) => '${m.year.toString().padLeft(4, '0')}-${m.month.toString().padLeft(2, '0')}';

  /// Flujo de caja por mes de unas cuentas (normalmente las corrientes): lo que entra y lo que sale, en moneda de la
  /// hucha. Los traspasos entre esas mismas cuentas no cuentan: el dinero no sale de tu bolsillo.
  Future<List<(DateTime month, int inflow, int outflow)>> cashFlow(String jarId, Period p, List<Account> accounts) async {
    final ids = accounts.map((a) => a.id).toSet().toList();
    final out = {for (final m in monthsOf(p)) _mk(m): [0, 0]};
    if (ids.isNotEmpty) {
      final inList = List.filled(ids.length, '?').join(', ');
      final rows = await db.customSelect(
        '''
        SELECT substr(t.date, 1, 7) AS m,
          COALESCE(SUM(CASE WHEN l.base_minor > 0 THEN l.base_minor END), 0) AS i,
          COALESCE(SUM(CASE WHEN l.base_minor < 0 THEN -l.base_minor END), 0) AS o
        FROM transaction_lines l JOIN transactions t ON t.id = l.transaction_id
        WHERE t.jar_id = ? AND t.deleted_at IS NULL AND l.deleted_at IS NULL AND t.status = 'paid'
          AND t.date BETWEEN ? AND ? AND t.kind NOT IN ('opening', 'revaluation') AND l.account_id IN ($inList)
          AND NOT (t.kind = 'transfer' AND NOT EXISTS (
            SELECT 1 FROM transaction_lines x WHERE x.transaction_id = t.id AND x.deleted_at IS NULL
              AND x.account_id IS NOT NULL AND x.account_id NOT IN ($inList)))
        GROUP BY m
        ''',
        variables: [
          Variable.withString(jarId),
          Variable.withString(p.fromKey),
          Variable.withString(p.toKey),
          for (final id in ids) Variable.withString(id),
          for (final id in ids) Variable.withString(id),
        ],
      ).get();
      for (final r in rows) {
        final f = out[r.read<String>('m')];
        if (f == null) continue;
        f[0] += r.read<int>('i');
        f[1] += r.read<int>('o');
      }
    }
    return [for (final m in monthsOf(p)) (m, out[_mk(m)]![0], out[_mk(m)]![1])];
  }

  /// Intereses y rendimientos cobrados: los de las cuentas remuneradas (`yield`) y los ingresos en categorías de
  /// intereses, rendimientos, dividendos, staking o cashback. Por mes y por cuenta.
  Future<(List<(DateTime, int)>, Map<String, int>)> interest(String jarId, Period p) async {
    final (months, byAccount, _) = await interestDetail(jarId, p);
    return (months, byAccount);
  }

  /// Lo mismo que [interest], y además cada mes por cuenta («yyyy-MM» → cuenta → importe), para ver un mes elegido.
  Future<(List<(DateTime, int)>, Map<String, int>, Map<String, Map<String, int>>)> interestDetail(String jarId, Period p) async {
    final views = await txns(jarId, p);
    final cats = {for (final c in await (db.select(db.categories)..where((c) => c.jarId.equals(jarId))).get()) c.id: c};
    final named = RegExp(r'inter[eé]s|rendimiento|dividend|interest|yield|staking|cashback', caseSensitive: false);
    bool isInterest(Category? c) =>
        c != null && c.kind == 'income' && (named.hasMatch(c.name) || (c.parentId != null && named.hasMatch(cats[c.parentId]?.name ?? '')));
    final byMonth = {for (final m in monthsOf(p)) _mk(m): 0};
    final byAccount = <String, int>{};
    final byMonthAccount = <String, Map<String, int>>{};
    for (final v in views) {
      final catLines = v.lines.where((l) => l.categoryId != null && (v.txn.kind == 'yield' || isInterest(cats[l.categoryId])));
      final amount = catLines.fold(0, (a, l) => a - l.baseMinor);
      if (amount == 0) continue;
      final k = v.txn.date.substring(0, 7);
      if (byMonth.containsKey(k)) byMonth[k] = byMonth[k]! + amount;
      final acc = v.lines.where((l) => l.accountId != null).firstOrNull?.accountId;
      if (acc != null) {
        byAccount[acc] = (byAccount[acc] ?? 0) + amount;
        final mm = byMonthAccount[k] ??= {};
        mm[acc] = (mm[acc] ?? 0) + amount;
      }
    }
    return ([for (final m in monthsOf(p)) (m, byMonth[_mk(m)]!)], byAccount, byMonthAccount);
  }

  /// Cuentas remuneradas de [jarId] (también las que comparten la remuneración de otra).
  Future<Set<String>> remuneratedAccountIds(String jarId) async {
    final rules = await (db.select(db.interestRules)..where((r) => r.deletedAt.isNull() & r.jarId.equals(jarId))).get();
    return {for (final r in rules) ...[r.accountId, ...r.pooled]};
  }

  /// Tu dinero frente a la inflación (SPEC §11.5), por años: lo metido en [accountIds] (lo que entra desde fuera de
  /// ellas menos lo que sale; sin intereses —los de las cuentas remuneradas y los apuntados en categorías de intereses,
  /// como en [interestDetail]— ni revalorizaciones), lo que valen a final de cada año (hoy, el año en curso; cada cuenta
  /// en su moneda pasada a la base con el cambio de hoy, como en Saldo) y lo que deberían valer para no perder poder de
  /// compra (cada euro metido llevado con el IPC hasta esa fecha).
  Future<List<InflationYear>> inflationYears(String jarId, Set<String> accountIds, InflationSeries series, double futurePct,
      {String base = 'EUR', Map<String, double> rates = const {}, DateTime? today}) async {
    if (accountIds.isEmpty) return const [];
    final now = today ?? DateTime.now();
    final cats = {for (final c in await (db.select(db.categories)..where((c) => c.jarId.equals(jarId))).get()) c.id: c};
    final named = RegExp(r'inter[eé]s|rendimiento|dividend|interest|yield|staking|cashback', caseSensitive: false);
    final interestCats = [
      for (final c in cats.values)
        if (c.kind == 'income' && (named.hasMatch(c.name) || (c.parentId != null && named.hasMatch(cats[c.parentId]?.name ?? '')))) c.id,
    ];
    final currencyOf = {
      for (final a in await (db.select(db.accounts)..where((a) => a.id.isIn(accountIds))).get()) a.id: a.currency,
    };
    String marks(int n) => List.filled(n, '?').join(',');
    final ic = interestCats.isEmpty ? [''] : interestCats;
    final rows = await db.customSelect(
      '''
      SELECT substr(t.date, 1, 7) AS m, t.kind AS k, l.account_id AS acc, SUM(l.base_minor) AS b, SUM(l.amount_minor) AS a,
        EXISTS (SELECT 1 FROM transaction_lines c WHERE c.transaction_id = t.id AND c.deleted_at IS NULL
                AND c.category_id IN (${marks(ic.length)})) AS ic
      FROM transaction_lines l JOIN transactions t ON t.id = l.transaction_id
      WHERE l.account_id IN (${marks(accountIds.length)}) AND t.deleted_at IS NULL AND l.deleted_at IS NULL AND t.status = 'paid' AND t.date <= ?
      GROUP BY m, k, acc, ic ORDER BY m
      ''',
      variables: [
        for (final id in ic) Variable.withString(id),
        for (final id in accountIds) Variable.withString(id),
        Variable.withString(dateKey(now)),
      ],
    ).get();
    if (rows.isEmpty) return const [];
    final put = <String, int>{};
    final byMonthAcc = <String, Map<String, int>>{};
    for (final r in rows) {
      final m = r.read<String>('m'), k = r.read<String>('k'), acc = r.read<String>('acc');
      final mm = byMonthAcc[m] ??= {};
      mm[acc] = (mm[acc] ?? 0) + r.read<int>('a');
      final gain = k == 'revaluation' || k == 'adjustment' || k == 'yield' || r.read<int>('ic') == 1;
      if (!gain) put[m] = (put[m] ?? 0) + r.read<int>('b');
    }
    final firstYear = int.parse(rows.first.read<String>('m').substring(0, 4));
    double? idx(String ym) => series.indexAt(ym, futurePct) ?? (series.first == null ? null : series.index(series.first!));
    final out = <InflationYear>[];
    final months = byMonthAcc.keys.toList()..sort();
    for (var y = firstYear; y <= now.year; y++) {
      final endYm = y == now.year ? InflationSeries.ym(now) : '$y-12';
      final endIdx = idx(endYm);
      var p = 0;
      final held = <String, int>{};
      var need = 0.0;
      for (final m in months) {
        if (m.compareTo(endYm) > 0) break;
        for (final e in byMonthAcc[m]!.entries) {
          held[e.key] = (held[e.key] ?? 0) + e.value;
        }
        final pm = put[m] ?? 0;
        p += pm;
        final i = idx(m);
        need += endIdx == null || i == null || i <= 0 ? pm.toDouble() : pm * endIdx / i;
      }
      final v = held.entries.fold(0, (t, e) => t + Money.convert(e.value, currencyOf[e.key] ?? base, base, rates));
      out.add(InflationYear(y, p, v, need.round()));
    }
    return out;
  }

  /// Una cuenta de inversión a fecha [upTo]: lo que vale, lo aportado (neto) y la rentabilidad anualizada aproximada
  /// (la ganancia repartida en el tiempo medio que ha estado invertido cada euro aportado).
  Future<InvestmentSummary> investment(Account a, String upTo) async {
    final rows = await db.customSelect(
      '''
      SELECT t.date AS d, t.kind AS k, SUM(l.amount_minor) AS v FROM transaction_lines l JOIN transactions t ON t.id = l.transaction_id
      WHERE l.account_id = ? AND t.deleted_at IS NULL AND l.deleted_at IS NULL AND t.status = 'paid' AND t.date <= ?
      GROUP BY t.date, t.kind ORDER BY t.date
      ''',
      variables: [Variable.withString(a.id), Variable.withString(upTo)],
    ).get();
    var value = 0, invested = 0, positive = 0;
    double weighted = 0;
    final end = parseDateKey(upTo);
    for (final r in rows) {
      final v = r.read<int>('v');
      value += v;
      final k = r.read<String>('k');
      if (k == 'revaluation' || k == 'adjustment') continue;
      invested += v;
      if (v > 0) {
        positive += v;
        weighted += v * end.difference(parseDateKey(r.read<String>('d'))).inDays;
      }
    }
    final days = positive == 0 ? 0.0 : weighted / positive;
    double? annual;
    if (invested > 0 && days >= 30 && value > 0) annual = math.pow(value / invested, 365 / days) - 1;
    return InvestmentSummary(a, value, invested, annual);
  }

  /// CSV de movimientos (separador «;», decimales con coma para hojas de cálculo en español).
  static String toCsv(List<TxnView> views, {required String Function(TxnView) category}) {
    String esc(String v) => v.contains(';') || v.contains('"') || v.contains('\n') ? '"${v.replaceAll('"', '""')}"' : v;
    final b = StringBuffer('Fecha;Tipo;Categoría;Cuenta;Hacia;Nota;Importe;Moneda;Estado\n');
    for (final v in views) {
      final amount = v.displayMinor / 100;
      b.writeln([
        v.txn.date,
        v.txn.kind,
        esc(category(v)),
        esc(v.account?.name ?? ''),
        esc(v.toAccount?.name ?? ''),
        esc(v.txn.note),
        amount.toStringAsFixed(2).replaceAll('.', ','),
        v.currency,
        v.txn.status,
      ].join(';'));
    }
    return b.toString();
  }
}

class MonthFlow {
  final DateTime month;
  int income = 0, expense = 0, fixedExpense = 0;
  final Map<String, int> expenseByRoot = {}, incomeByRoot = {};
  MonthFlow(this.month);
  int get net => income - expense;

  /// Tasa de ahorro: parte de los ingresos que no se gasta. Null si no hubo ingresos.
  double? get savingsRate => income <= 0 ? null : (income - expense) / income;
}

/// Un año del informe de inflación (céntimos de la moneda base).
class InflationYear {
  final int year, put, value, need;
  const InflationYear(this.year, this.put, this.value, this.need);
  int get realGain => value - need;
}

class InvestmentSummary {
  final Account account;
  final int value;
  final int invested;
  final double? annualized;
  const InvestmentSummary(this.account, this.value, this.invested, this.annualized);
  int get gain => value - invested;
  double? get gainPct => invested <= 0 ? null : gain / invested;
}
