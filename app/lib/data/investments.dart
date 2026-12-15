import 'dart:math' as math;

import 'package:drift/drift.dart';

import '../core/ids.dart';
import 'db.dart';
import '../core/perf.dart';
import 'price_source.dart';
import 'repository.dart';

/// Resumen de una cuenta de fondo único.
class FundInfo {
  final Asset asset;
  final double units;
  final double? price;
  final String? priceDate;
  final bool priceManual;
  final int valueMinor; // saldo de la cuenta (unidades × precio en la última valoración)
  final int investedMinor; // aportado neto: todo salvo revalorizaciones y ajustes
  final int pendingMinor; // dinero que ha llegado y aún no se ha invertido
  final String? nextBuyDate; // cuándo se invierte lo pendiente (la más próxima)
  final int delayDays;
  const FundInfo({
    this.pendingMinor = 0,
    this.nextBuyDate,
    this.delayDays = 0,
    required this.asset,
    required this.units,
    required this.price,
    required this.priceDate,
    required this.priceManual,
    required this.valueMinor,
    required this.investedMinor,
  });

  int get gainMinor => valueMinor - investedMinor;
  double? get gainPct => investedMinor == 0 ? null : gainMinor / investedMinor * 100;

  /// El último precio tiene más de 7 días.
  bool get stale => priceDate == null || DateTime.now().difference(parseDateKey(priceDate!)).inDays > 7;
}

/// Cuentas de **fondo único**: valor = participaciones × precio (SPEC §11.1).
///
/// - Las unidades se guardan en `transaction_lines.quantity_minor` (escala del activo).
/// - Las aportaciones (transferencias hacia la cuenta) reciben sus unidades con el precio de su fecha;
///   si aún no hay precio de ese día (el valor liquidativo llega con 1–2 días), se completan más tarde.
/// - El valor se fija con un movimiento `revaluation` por fecha (id determinista), que no se lista:
///   así saldos, patrimonio y gráficas funcionan igual que con cualquier cuenta.
class Investments {
  final Repository repo;
  final PriceSource? source;
  Investments(this.repo, {this.source});
  AppDatabase get db => repo.db;

  static int _pow10(int n) => math.pow(10, n).toInt();

  /// Lo que se compra con [amountMinor] a [price] en fracciones enteras de [asset] (su fracción mínima): (unidades en la
  /// escala del activo, lo gastado). Sin fracción mínima, todo.
  static (int units, int spent) buyable(Asset asset, int amountMinor, double price) {
    final exact = amountMinor / 100 / price * _pow10(asset.scale);
    final frac = double.tryParse((asset.minFraction ?? '').replaceAll(',', '.'));
    // Un valor raro (de otra versión o mal escrito) no debe impedir comprar: como si no hubiera fracción mínima.
    if (frac == null || !frac.isFinite || frac <= 0 || frac > 1e6) return (exact.round(), amountMinor);
    final step = math.max(1, (frac * _pow10(asset.scale)).round());
    final units = (exact / step + 1e-9).floor() * step;
    return (units, (units / _pow10(asset.scale) * price * 100).round());
  }

  /// Fracción mínima de compra de un activo («0.01», «1»…; null o vacío = cualquier cantidad).
  Future<void> setMinFraction(String assetId, String? fraction) async {
    final f = fraction?.trim().replaceAll(',', '.');
    final n = f == null ? null : double.tryParse(f);
    final v = n == null || !n.isFinite || n <= 0 || n > 1e6 ? null : f;
    await (db.update(db.assets)..where((a) => a.id.equals(assetId))).write(AssetsCompanion(minFraction: Value(v), updatedAt: Value(nowMs())));
  }

  Future<Asset?> assetOf(Account a) async =>
      a.assetId == null ? null : (db.select(db.assets)..where((x) => x.id.equals(a.assetId!) & x.deletedAt.isNull())).getSingleOrNull();

  /// Convierte la cuenta en fondo único con [units] participaciones hoy.
  /// [price]: precio manual; si es null se busca en la fuente (por [isinOrSymbol]).
  /// Devuelve el precio usado o null si no se encontró ninguno (la cuenta queda sin valorar hasta tener precio).
  Future<double?> setupFund({
    required String accountId,
    required String name,
    required String isinOrSymbol,
    required double units,
    double? price,
    PriceQuote? quote,
    String kind = 'fund',
    int scale = 6,
    String? asOf, // fecha de las unidades (por defecto, hoy)
    int? investedMinor, // lo aportado en total hasta hoy; null = lo ya apuntado o, si no hay nada, lo que vale hoy
  }) async {
    final acc = await (db.select(db.accounts)..where((a) => a.id.equals(accountId))).getSingle();
    final today = asOf ?? dateKey(DateTime.now());
    final now = nowMs();
    if (kind == 'crypto' && scale < 8) scale = 8; // satoshis: 0,00000001 BTC
    var q = quote;
    if (price == null && q == null && source != null && isinOrSymbol.trim().isNotEmpty) {
      final found = await source!.search(isinOrSymbol, currency: acc.currency, crypto: acc.group == 'crypto');
      q = found.where((x) => x.currency == acc.currency).firstOrNull ?? found.firstOrNull;
    }
    // El precio se guarda siempre en la moneda de la cuenta (convertido si cotiza en otra).
    double? quotePrice = q?.price;
    if (q != null && q.currency != acc.currency) {
      final fx = await _fxAt(q.currency, acc.currency, q.date);
      quotePrice = fx == null ? null : q.price * fx;
    }
    final assetId = newId();
    await db.into(db.assets).insert(AssetsCompanion.insert(
          id: assetId,
          createdAt: now,
          updatedAt: now,
          jarId: acc.jarId,
          name: name.trim().isEmpty ? (q?.name ?? isinOrSymbol) : name.trim(),
          kind: Value(kind),
          isin: Value(isinOrSymbol.trim()),
          symbol: Value(q?.symbol ?? ''),
          currency: Value(q?.currency ?? acc.currency),
          scale: Value(scale),
          autoPrice: Value(q != null),
          lastFetch: Value(q == null ? null : now),
        ));
    // Unidades contadas hasta hoy: la diferencia con lo que ya hubiera va en la valoración inicial.
    await (db.update(db.accounts)..where((a) => a.id.equals(accountId)))
        .write(AccountsCompanion(assetId: Value(assetId), unitsSince: Value(today), updatedAt: Value(now), subtype: const Value('investment')));
    final p = price ?? quotePrice;
    final priceDate = price != null ? today : (q == null ? today : dateKey(q.date));
    if (p != null) await _putPrice(acc.jarId, assetId, priceDate, p, manual: price != null);
    // Lo aportado: lo que indique el usuario; si no, lo ya apuntado; y si no hay nada, lo que vale hoy
    // (así una cuenta nueva no sale con todo como «ganancia»). La diferencia va al saldo inicial (no se lista).
    final already = await _investedMinor(accountId, today);
    final value = p == null ? null : (units * p * 100).round();
    final wanted = investedMinor ?? (already != 0 ? already : value);
    if (wanted != null && wanted != already) {
      await repo.adjustOpening(jarId: acc.jarId, accountId: accountId, diff: wanted - already, currency: acc.currency, date: today);
    }
    final prevUnits = await _unitsMinor(accountId, upTo: today);
    final target = (units * _pow10(scale)).round();
    await _revalue(acc.copyWith(assetId: Value(assetId), unitsSince: Value(today)), today, price: p, extraUnits: target - prevUnits);
    return p;
  }

  /// Aportaciones (y demás entradas) que aún no tienen participaciones, hasta [upTo].
  Future<int> _pendingMinor(Account acc, String upTo) async {
    if (acc.unitsSince == null) return 0;
    final r = await db.customSelect(
      '''
      SELECT COALESCE(SUM(l.amount_minor), 0) AS v FROM transaction_lines l JOIN transactions t ON t.id = l.transaction_id
      WHERE l.account_id = ? AND t.deleted_at IS NULL AND l.deleted_at IS NULL AND t.status = 'paid' AND l.quantity_minor IS NULL
        AND t.date > ? AND t.date <= ? AND t.kind NOT IN ('revaluation', 'adjustment', 'opening')
      ''',
      variables: [Variable.withString(acc.id), Variable.withString(acc.unitsSince!), Variable.withString(upTo)],
    ).getSingle();
    return r.read<int>('v');
  }

  /// Días entre que llega el dinero y se invierte (0 = el mismo día).
  /// Cuenta asociada de [accountId] (la de efectivo del bróker): de ahí sale «Invertir ahora» por defecto. Null: ninguna.
  Future<void> setCashAccount(String accountId, String? cashAccountId) =>
      (db.update(db.accounts)..where((a) => a.id.equals(accountId)))
          .write(AccountsCompanion(cashAccountId: Value(cashAccountId == accountId ? null : cashAccountId), updatedAt: Value(nowMs())));

  /// Meter dinero una vez (una inversión puntual): una transferencia normal de [fromAccountId] a [accountId] en [date],
  /// como las de una aportación programada. Si la cuenta aún no tiene cuenta asociada, se queda esta. Luego se
  /// completan las participaciones (con el precio de ese día, o más tarde si aún no está publicado).
  Future<String> investNow(String accountId, {required String fromAccountId, required int amountMinor, required String date, String note = ''}) async {
    final acc = await (db.select(db.accounts)..where((a) => a.id.equals(accountId))).getSingle();
    final from = await (db.select(db.accounts)..where((a) => a.id.equals(fromAccountId))).getSingleOrNull();
    // Solo desde otra cuenta viva de la misma hucha y en la misma moneda (sin cambio de divisa).
    if (from == null || from.deletedAt != null || from.id == acc.id || from.jarId != acc.jarId || from.currency != acc.currency) {
      throw ArgumentError('cuenta de origen no válida');
    }
    // Antes de empezar a seguir las participaciones ya están contadas: esa inversión no se compraría nunca.
    if (acc.unitsSince != null && date.compareTo(acc.unitsSince!) <= 0) throw ArgumentError('fecha anterior al seguimiento');
    final id = await repo.addTransfer(
        jarId: acc.jarId, fromAccountId: fromAccountId, toAccountId: accountId, amountMinor: amountMinor, currency: acc.currency, date: date, note: note);
    if (acc.cashAccountId == null) await setCashAccount(accountId, fromAccountId);
    final fresh = await (db.select(db.accounts)..where((a) => a.id.equals(accountId))).getSingle();
    await refresh(fresh).catchError((Object _) => true);
    return id;
  }

  Future<void> setInvestDelay(String accountId, int days) async {
    await (db.update(db.accounts)..where((a) => a.id.equals(accountId)))
        .write(AccountsCompanion(investDelayDays: Value(days.clamp(0, 60)), updatedAt: Value(nowMs())));
    final acc = await (db.select(db.accounts)..where((a) => a.id.equals(accountId))).getSingle();
    await refresh(acc);
  }

  Future<int> _investedMinor(String accountId, String upTo) async {
    final r = await db.customSelect(
      '''
      SELECT COALESCE(SUM(l.amount_minor), 0) AS v FROM transaction_lines l JOIN transactions t ON t.id = l.transaction_id
      WHERE l.account_id = ? AND t.deleted_at IS NULL AND l.deleted_at IS NULL AND t.status = 'paid' AND t.date <= ?
        AND t.kind NOT IN ('revaluation', 'adjustment')
      ''',
      variables: [Variable.withString(accountId), Variable.withString(upTo)],
    ).getSingle();
    return r.read<int>('v');
  }

  /// Tipo de cambio «1 [from] = x [to]» en [date] o el anterior conocido.
  Future<double?> _fxAt(String from, String to, DateTime date) async {
    if (from == to) return 1;
    final h = await source?.fxHistory(from, to, date.subtract(const Duration(days: 10))) ?? const <(DateTime, double)>[];
    final before = h.where((x) => !x.$1.isAfter(date)).toList();
    return (before.isEmpty ? h.lastOrNull : before.last)?.$2;
  }

  /// Reparación: valoraciones que quedaron en cuentas que ya no siguen ningún fondo (en la 0.6, «Dejar de seguir»
  /// no las quitaba y, como no se listan, no se podían borrar). Devuelve cuántas se han quitado.
  Future<int> cleanupOrphans() async {
    final now = nowMs();
    const orphan = "SELECT t.id FROM transactions t JOIN transaction_lines l ON l.transaction_id = t.id "
        "JOIN accounts a ON a.id = l.account_id WHERE t.kind = 'revaluation' AND t.deleted_at IS NULL AND a.asset_id IS NULL";
    final ids = (await db.customSelect(orphan).get()).map((r) => r.read<String>('id')).toSet();
    if (ids.isEmpty) return 0;
    await db.transaction(() async {
      for (final id in ids) {
        await (db.update(db.txns)..where((t) => t.id.equals(id))).write(TxnsCompanion(deletedAt: Value(now), updatedAt: Value(now)));
        await (db.update(db.txnLines)..where((l) => l.transactionId.equals(id))).write(TxnLinesCompanion(deletedAt: Value(now), updatedAt: Value(now)));
      }
    });
    return ids.length;
  }

  /// Deja de seguir el fondo y **deshace** lo que hizo: quita las valoraciones calculadas, las unidades,
  /// el activo y sus precios. El saldo vuelve a ser el de antes de activarlo (lo apuntado a mano se queda).
  Future<void> removeFund(String accountId) async {
    final acc = await (db.select(db.accounts)..where((a) => a.id.equals(accountId))).getSingle();
    final now = nowMs();
    final v = [Variable.withInt(now), Variable.withInt(now), Variable.withString(accountId)];
    await db.transaction(() async {
      const reval = "SELECT t.id FROM transactions t JOIN transaction_lines l ON l.transaction_id = t.id "
          "WHERE l.account_id = ? AND t.kind = 'revaluation'";
      await db.customUpdate('UPDATE transaction_lines SET deleted_at = ?, updated_at = ? WHERE deleted_at IS NULL AND transaction_id IN ($reval)',
          variables: v, updates: {db.txnLines});
      await db.customUpdate('UPDATE transactions SET deleted_at = ?, updated_at = ? WHERE deleted_at IS NULL AND id IN ($reval)',
          variables: v, updates: {db.txns});
      await db.customUpdate(
          'UPDATE transaction_lines SET quantity_minor = NULL, asset_id = NULL, updated_at = ? WHERE account_id = ? AND asset_id IS NOT NULL',
          variables: [Variable.withInt(now), Variable.withString(accountId)], updates: {db.txnLines});
      if (acc.assetId != null) {
        await (db.update(db.prices)..where((p) => p.assetId.equals(acc.assetId!)))
            .write(PricesCompanion(deletedAt: Value(now), updatedAt: Value(now)));
        await (db.update(db.assets)..where((a) => a.id.equals(acc.assetId!)))
            .write(AssetsCompanion(deletedAt: Value(now), updatedAt: Value(now)));
      }
      await (db.update(db.accounts)..where((a) => a.id.equals(accountId)))
          .write(AccountsCompanion(assetId: const Value(null), unitsSince: const Value(null), updatedAt: Value(now)));
    });
  }

  /// Quita una valoración que ya no hace falta, sin tocar lo que ya estaba quitado.
  Future<void> _dropReval(String txnId, int now) async {
    await (db.update(db.txns)..where((t) => t.id.equals(txnId) & t.deletedAt.isNull()))
        .write(TxnsCompanion(deletedAt: Value(now), updatedAt: Value(now)));
    await (db.update(db.txnLines)..where((l) => l.transactionId.equals(txnId) & l.deletedAt.isNull()))
        .write(TxnLinesCompanion(deletedAt: Value(now), updatedAt: Value(now)));
  }

  /// ¿La valoración [txnId] ya está guardada exactamente así? (Entonces no se reescribe: cada reescritura se
  /// sincronizaría con todos los dispositivos aunque no cambie nada.)
  Future<bool> _revalUnchanged(String txnId, String lineId, String catLineId, int diff, int? quantity, String? catId) async {
    final t = await (db.select(db.txns)..where((x) => x.id.equals(txnId))).getSingleOrNull();
    if (t == null || t.deletedAt != null) return false;
    final lines = {for (final l in await (db.select(db.txnLines)..where((x) => x.transactionId.equals(txnId))).get()) l.id: l};
    final a = lines[lineId], c = lines[catLineId];
    return a != null && c != null && a.deletedAt == null && c.deletedAt == null && a.amountMinor == diff && c.amountMinor == -diff &&
        a.quantityMinor == quantity && c.categoryId == catId;
  }

  Future<void> _putPrice(String jarId, String assetId, String date, double price, {required bool manual}) async {
    final id = deterministicId('price', '$assetId:$date');
    final now = nowMs();
    final existing = await (db.select(db.prices)..where((p) => p.id.equals(id))).getSingleOrNull();
    if (existing != null && existing.manual && !manual) return; // lo que pone el usuario manda
    // Igual que el guardado: no se reescribe (cada reescritura se sincronizaría con todos los dispositivos).
    if (existing != null && existing.deletedAt == null && existing.price == _num(price) && existing.manual == manual) return;
    await db.into(db.prices).insertOnConflictUpdate(PricesCompanion.insert(
          id: id, createdAt: existing?.createdAt ?? now, updatedAt: now, jarId: jarId, assetId: assetId, date: date,
          price: _num(price), manual: Value(manual),
        ));
  }

  static String _num(double v) {
    var t = v.toStringAsFixed(6);
    t = t.replaceFirst(RegExp(r'0+$'), '');
    return t.endsWith('.') ? t.substring(0, t.length - 1) : t;
  }

  /// Precio en [date] o el anterior más cercano.
  Future<(String date, double price, bool manual)?> priceAt(String assetId, String date) async {
    final p = await (db.select(db.prices)
          ..where((p) => p.assetId.equals(assetId) & p.deletedAt.isNull() & p.date.isSmallerOrEqualValue(date))
          ..orderBy([(p) => OrderingTerm.desc(p.date)])
          ..limit(1))
        .getSingleOrNull();
    return p == null ? null : (p.date, double.parse(p.price), p.manual);
  }

  /// Primer precio en [date] o después (precio de ejecución de una aportación).
  Future<double?> _priceOnOrAfter(String assetId, String date) async {
    final p = await (db.select(db.prices)
          ..where((p) => p.assetId.equals(assetId) & p.deletedAt.isNull() & p.date.isBiggerOrEqualValue(date))
          ..orderBy([(p) => OrderingTerm.asc(p.date)])
          ..limit(1))
        .getSingleOrNull();
    return p == null ? null : double.parse(p.price);
  }

  /// Ingreso o gasto escrito en participaciones o en la moneda de la cripto (p. ej. 0,0001 BTC de recompensa): se apunta
  /// por su valor en la moneda de la cuenta al precio de [date] (o el anterior conocido) y con esas unidades exactas.
  /// Devuelve (id del movimiento, importe) o null si no hay ningún precio todavía.
  Future<(String, int)?> recordUnits({
    required Account account,
    required String kind, // income | expense
    required String categoryId,
    required double units,
    required String date,
    String? time,
    String note = '',
  }) async {
    final asset = await assetOf(account);
    if (asset == null || units <= 0) return null;
    final price = (await priceAt(asset.id, date))?.$2 ?? await _priceOnOrAfter(asset.id, date);
    if (price == null) return null;
    final minor = (units * price * 100).round();
    final id = await repo.addIncomeExpense(jarId: account.jarId, kind: kind, accountId: account.id, currency: account.currency,
        split: [(categoryId, minor)], date: date, time: time, note: note);
    final q = (units * _pow10(asset.scale)).round() * (kind == 'expense' ? -1 : 1);
    await (db.update(db.txnLines)..where((l) => l.transactionId.equals(id) & l.accountId.equals(account.id)))
        .write(TxnLinesCompanion(quantityMinor: Value(q), assetId: Value(asset.id), updatedAt: Value(nowMs())));
    await _revalue(account, _notBefore(date, account.unitsSince));
    return (id, minor);
  }

  /// Cambia un ingreso o gasto apuntado en unidades (o lo pasa a unidades): su valor al precio de [date] y esas
  /// unidades exactas. Null si no hay precio para esa fecha.
  Future<(String, int)?> updateUnits(
    String txnId, {
    required Account account,
    required String kind,
    required String categoryId,
    required double units,
    required String date,
    Value<String?> time = const Value.absent(),
    String note = '',
  }) async {
    final asset = await assetOf(account);
    if (asset == null || units <= 0) return null;
    final price = (await priceAt(asset.id, date))?.$2 ?? await _priceOnOrAfter(asset.id, date);
    if (price == null) return null;
    final minor = (units * price * 100).round();
    await repo.updateTxn(txnId,
        kind: kind, accountId: account.id, categoryId: categoryId, amountMinor: minor, currency: account.currency, date: date, time: time, note: note);
    final q = (units * _pow10(asset.scale)).round() * (kind == 'expense' ? -1 : 1);
    await (db.update(db.txnLines)..where((l) => l.transactionId.equals(txnId) & l.accountId.equals(account.id) & l.deletedAt.isNull()))
        .write(TxnLinesCompanion(quantityMinor: Value(q), assetId: Value(asset.id), updatedAt: Value(nowMs())));
    await _revalue(account, _notBefore(date, account.unitsSince));
    return (txnId, minor);
  }

  /// «BTC» de «Bitcoin (BTC)» (o null).
  static String? unitLabelOfName(String name) => RegExp(r'\(([A-Z0-9]{2,6})\)\s*$').firstMatch(name)?.group(1);

  /// Nombre corto de la unidad: «BTC» de «Bitcoin (BTC)», el símbolo si es corto o null.
  static String? unitLabel(Asset a) {
    final m = RegExp(r'\(([A-Z0-9]{2,6})\)\s*$').firstMatch(a.name);
    if (m != null) return m.group(1);
    final sym = a.symbol.startsWith('cg:') ? '' : a.symbol.split(RegExp(r'[.\-=]')).first;
    return sym.isNotEmpty && sym.length <= 6 ? sym.toUpperCase() : null;
  }

  /// Precio manual (p. ej. el valor liquidativo que ves en tu banco) y revaloriza la cuenta.
  Future<void> setManualPrice(String accountId, double price, {String? date}) async {
    final acc = await (db.select(db.accounts)..where((a) => a.id.equals(accountId))).getSingle();
    final asset = await assetOf(acc);
    if (asset == null) return;
    final d = date ?? dateKey(DateTime.now());
    await _putPrice(acc.jarId, asset.id, d, price, manual: true);
    await fillUnits(acc);
    await _revalue(acc, _notBefore(d, acc.unitsSince));
  }

  Future<int> _unitsMinor(String accountId, {required String upTo}) async {
    final r = await db.customSelect(
      '''
      SELECT COALESCE(SUM(l.quantity_minor), 0) AS q FROM transaction_lines l JOIN transactions t ON t.id = l.transaction_id
      WHERE l.account_id = ? AND t.deleted_at IS NULL AND l.deleted_at IS NULL AND t.status = 'paid' AND t.date <= ?
      ''',
      variables: [Variable.withString(accountId), Variable.withString(upTo)],
    ).getSingle();
    return r.read<int>('q');
  }

  Future<int> _balanceExcluding(String accountId, String upTo, String excludeTxnId) async {
    final r = await db.customSelect(
      '''
      SELECT COALESCE(SUM(l.amount_minor), 0) AS v FROM transaction_lines l JOIN transactions t ON t.id = l.transaction_id
      WHERE l.account_id = ? AND t.deleted_at IS NULL AND l.deleted_at IS NULL AND t.status = 'paid' AND t.date <= ? AND t.id <> ?
      ''',
      variables: [Variable.withString(accountId), Variable.withString(upTo), Variable.withString(excludeTxnId)],
    ).getSingle();
    return r.read<int>('v');
  }

  /// Una valoración nunca va antes de la fecha de las unidades iniciales (allí aún no se conocían).
  static String _notBefore(String date, String? since) => since != null && date.compareTo(since) < 0 ? since : date;

  /// Fija el saldo de la cuenta en [date] a unidades × precio con un movimiento de revalorización.
  /// [extraUnits]: unidades que se añaden en ese mismo movimiento (al configurar el fondo).
  Future<void> _revalue(Account acc, String date, {double? price, int extraUnits = 0}) async {
    final asset = await assetOf(acc);
    if (asset == null) return;
    final p = price ?? (await priceAt(asset.id, date))?.$2;
    final txnId = deterministicId('reval', '${acc.id}:$date');
    final lineId = deterministicId('reval-line', '${acc.id}:$date');
    final catLineId = deterministicId('reval-cat', '${acc.id}:$date');
    final old = await (db.select(db.txnLines)..where((l) => l.id.equals(lineId))).getSingleOrNull();
    // Las unidades ya incluyen las que lleva este mismo movimiento (si existía); se suman las nuevas.
    final units = await _unitsMinor(acc.id, upTo: date) + extraUnits;
    final carriedUnits = (old != null && old.deletedAt == null ? old.quantityMinor ?? 0 : 0) + extraUnits;
    final balance = await _balanceExcluding(acc.id, date, txnId);
    // El dinero que ya ha llegado pero aún no se ha invertido sigue contando tal cual.
    final pending = await _pendingMinor(acc, date);
    final value = p == null ? balance : (units / _pow10(asset.scale) * p * 100).round() + pending;
    final diff = value - balance;
    final now = nowMs();
    final cat = await (db.select(db.categories)..where((c) => c.jarId.equals(acc.jarId) & c.systemKey.equals('adjustment'))).getSingleOrNull();
    if (diff == 0 && carriedUnits == 0) {
      // Nada que guardar: se borra si existía (y solo si no estaba ya borrada: no se reescribe para nada).
      await _dropReval(txnId, now);
      return;
    }
    if (await _revalUnchanged(txnId, lineId, catLineId, diff, carriedUnits == 0 ? null : carriedUnits, cat?.id)) return;
    await db.transaction(() async {
      await db.into(db.txns).insertOnConflictUpdate(TxnsCompanion.insert(
            id: txnId, createdAt: now, updatedAt: now, jarId: acc.jarId, date: date, kind: 'revaluation', deletedAt: const Value(null),
          ));
      await db.into(db.txnLines).insertOnConflictUpdate(TxnLinesCompanion.insert(
            id: lineId, createdAt: now, updatedAt: now, jarId: acc.jarId, transactionId: txnId, accountId: Value(acc.id),
            amountMinor: diff, currency: Value(acc.currency), baseMinor: diff, assetId: Value(asset.id),
            quantityMinor: Value(carriedUnits == 0 ? null : carriedUnits), deletedAt: const Value(null),
          ));
      await db.into(db.txnLines).insertOnConflictUpdate(TxnLinesCompanion.insert(
            id: catLineId, createdAt: now, updatedAt: now, jarId: acc.jarId, transactionId: txnId, categoryId: Value(cat?.id),
            amountMinor: -diff, currency: Value(acc.currency), baseMinor: -diff, sort: const Value(1), deletedAt: const Value(null),
          ));
    });
  }

  /// Pone unidades a las aportaciones y retiradas pagadas posteriores a `unitsSince` que aún no las tienen,
  /// con el precio de su fecha (o el siguiente publicado). Las que aún no tienen precio se dejan para luego.
  Future<int> fillUnits(Account acc) async {
    final asset = await assetOf(acc);
    if (asset == null || acc.unitsSince == null) return 0;
    final rows = await db.customSelect(
      '''
      SELECT l.id AS id, l.amount_minor AS v, t.date AS d, t.id AS t, t.kind AS k FROM transaction_lines l JOIN transactions t ON t.id = l.transaction_id
      WHERE l.account_id = ? AND t.deleted_at IS NULL AND l.deleted_at IS NULL AND t.status = 'paid'
        AND t.date > ? AND l.quantity_minor IS NULL AND t.kind NOT IN ('revaluation', 'adjustment', 'opening')
      ''',
      variables: [Variable.withString(acc.id), Variable.withString(acc.unitsSince!)],
    ).get();
    var filled = 0;
    for (final r in rows) {
      // Se compra «investDelayDays» después de llegar el dinero (p. ej. el bróker invierte el día 6).
      final date = dateKey(addDays(parseDateKey(r.read<String>('d')), acc.investDelayDays));
      if (date.compareTo(dateKey(DateTime.now())) > 0) continue; // aún no se ha comprado: sigue pendiente
      final price = await _priceOnOrAfter(asset.id, date) ?? (asset.autoPrice ? null : (await priceAt(asset.id, date))?.$2);
      if (price == null || price <= 0) continue;
      final v = r.read<int>('v');
      var units = (v / 100 / price * _pow10(asset.scale)).round();
      // Con fracción mínima, una aportación que llega de otra cuenta (p. ej. el efectivo del bróker) solo compra
      // fracciones enteras: la transferencia se queda en lo comprado y el resto sigue en la cuenta de origen.
      if (v > 0 && r.read<String>('k') == 'transfer' && (asset.minFraction ?? '').isNotEmpty) {
        final (u, spent) = buyable(asset, v, price);
        if (u > 0 && spent < v) {
          units = u;
          await _shrinkTransfer(r.read<String>('t'), acc.id, spent);
        }
      }
      await (db.update(db.txnLines)..where((l) => l.id.equals(r.read<String>('id'))))
          .write(TxnLinesCompanion(quantityMinor: Value(units), assetId: Value(asset.id), updatedAt: Value(nowMs())));
      filled++;
    }
    return filled;
  }

  /// Deja una transferencia hacia [toAccountId] en [amountMinor] (lo que de verdad se invirtió), en las dos cuentas. Solo
  /// si las dos líneas van en la misma moneda.
  Future<void> _shrinkTransfer(String txnId, String toAccountId, int amountMinor) async {
    final lines = await (db.select(db.txnLines)..where((l) => l.transactionId.equals(txnId) & l.deletedAt.isNull())).get();
    if (lines.length != 2 || lines.map((l) => l.currency).toSet().length != 1) return;
    final now = nowMs();
    for (final l in lines) {
      final v = l.accountId == toAccountId ? amountMinor : -amountMinor;
      await (db.update(db.txnLines)..where((x) => x.id.equals(l.id)))
          .write(TxnLinesCompanion(amountMinor: Value(v), baseMinor: Value(v), updatedAt: Value(now)));
    }
  }

  /// Descarga precios nuevos (si toca), completa unidades y revaloriza todas las cuentas de fondo.
  /// [force]: ignora el intervalo mínimo entre descargas (12 h).
  Future<void> refreshAll({bool force = false}) async {
    await refreshAllCounting(force: force);
  }

  /// Como [refreshAll], pero sigue aunque una cuenta falle y devuelve cuántas no se han podido actualizar (sin red o la
  /// fuente no responde). Lo usa «deslizar para actualizar» en Saldo.
  Future<int> refreshAllCounting({bool force = false}) async {
    final withPositions = (await (db.select(db.positions)..where((p) => p.deletedAt.isNull())).get()).map((p) => p.accountId).toSet();
    final accounts = await (db.select(db.accounts)..where((a) => (a.assetId.isNotNull() | a.id.isIn(withPositions)) & a.deletedAt.isNull())).get();
    var failed = 0;
    final sw = Stopwatch()..start();
    for (final acc in accounts) {
      try {
        if (!await refresh(acc, force: force)) failed++;
      } catch (_) {
        failed++;
      }
    }
    if (accounts.isNotEmpty) Perf.time('precios', sw.elapsedMilliseconds);
    return failed;
  }

  /// Cuentas con precio que se descarga solo (fondos, acciones, criptos o carteras con alguna así).
  Future<bool> hasTrackedPrices() async {
    final r = await db.customSelect('''
      SELECT 1 FROM accounts a
      WHERE a.deleted_at IS NULL AND (
        EXISTS (SELECT 1 FROM assets s WHERE s.id = a.asset_id AND s.auto_price = 1 AND s.symbol <> '')
        OR EXISTS (SELECT 1 FROM positions p JOIN assets s ON s.id = p.asset_id
                   WHERE p.account_id = a.id AND p.deleted_at IS NULL AND s.auto_price = 1 AND s.symbol <> ''))
      LIMIT 1''').get();
    return r.isNotEmpty;
  }

  /// Devuelve false si se intentó descargar y la fuente no respondió.
  Future<bool> refresh(Account acc, {bool force = false}) async {
    if (acc.assetId == null && (await positionsOf(acc.id)).isNotEmpty) return refreshPortfolio(acc, force: force);
    final asset = await assetOf(acc);
    if (asset == null) return true;
    final ok = await _download(acc, asset, since: acc.unitsSince, force: force);
    await fillUnits(acc);
    final latest = await priceAt(asset.id, dateKey(DateTime.now()));
    if (latest != null) await _revalue(acc, _notBefore(latest.$1, acc.unitsSince));
    return ok;
  }

  /// Descarga los precios de [asset] (en la moneda de [acc]) si toca. False si la fuente no respondió.
  Future<bool> _download(Account acc, Asset asset, {String? since, bool force = false}) async {
    var ok = true;
    final due = asset.lastFetch == null || nowMs() - asset.lastFetch! > const Duration(hours: 12).inMilliseconds;
    if (asset.autoPrice && asset.symbol.isNotEmpty && source != null && (force || due)) {
      final last = await priceAt(asset.id, dateKey(DateTime.now()));
      final start = last == null ? parseDateKey(since ?? dateKey(DateTime.now())) : parseDateKey(last.$1);
      final from = addDays(start, -10);
      final hist = await source!.history(asset.symbol, from);
      // Cotiza en otra moneda: cada cierre se pasa a la de la cuenta con el cambio de ese día (o el anterior).
      final fx = asset.currency == acc.currency ? null : await source!.fxHistory(asset.currency, acc.currency, from.subtract(const Duration(days: 10)));
      double? rateAt(DateTime d) {
        if (fx == null) return 1;
        final before = fx.where((x) => !x.$1.isAfter(d)).toList();
        return (before.isEmpty ? fx.firstOrNull : before.last)?.$2;
      }

      if (hist.isEmpty || (fx != null && fx.isEmpty)) {
        ok = false;
      } else {
        for (final (d, p) in hist) {
          final r = rateAt(d);
          if (r != null) await _putPrice(acc.jarId, asset.id, dateKey(d), p * r, manual: false);
        }
        await (db.update(db.assets)..where((a) => a.id.equals(asset.id))).write(AssetsCompanion(lastFetch: Value(nowMs())));
      }
    }
    return ok;
  }

  Future<FundInfo?> info(String accountId) async {
    final acc = await (db.select(db.accounts)..where((a) => a.id.equals(accountId))).getSingleOrNull();
    if (acc == null) return null;
    final asset = await assetOf(acc);
    if (asset == null) return null;
    final today = dateKey(DateTime.now());
    final units = await _unitsMinor(accountId, upTo: today);
    final p = await priceAt(asset.id, today);
    final r = await db.customSelect(
      '''
      SELECT COALESCE(SUM(l.amount_minor), 0) AS v,
             COALESCE(SUM(CASE WHEN t.kind IN ('revaluation', 'adjustment') THEN 0 ELSE l.amount_minor END), 0) AS inv
      FROM transaction_lines l JOIN transactions t ON t.id = l.transaction_id
      WHERE l.account_id = ? AND t.deleted_at IS NULL AND l.deleted_at IS NULL AND t.status = 'paid' AND t.date <= ?
      ''',
      variables: [Variable.withString(accountId), Variable.withString(today)],
    ).getSingle();
    final pending = await _pendingMinor(acc, today);
    String? nextBuy;
    if (pending != 0) {
      final first = await db.customSelect(
        '''
        SELECT MIN(t.date) AS d FROM transaction_lines l JOIN transactions t ON t.id = l.transaction_id
        WHERE l.account_id = ? AND t.deleted_at IS NULL AND l.deleted_at IS NULL AND t.status = 'paid' AND l.quantity_minor IS NULL
          AND t.date > ? AND t.kind NOT IN ('revaluation', 'adjustment', 'opening')
        ''',
        variables: [Variable.withString(accountId), Variable.withString(acc.unitsSince ?? today)],
      ).getSingle();
      final d = first.read<String?>('d');
      if (d != null) nextBuy = dateKey(addDays(parseDateKey(d), acc.investDelayDays));
    }
    return FundInfo(
      asset: asset,
      pendingMinor: pending,
      nextBuyDate: nextBuy,
      delayDays: acc.investDelayDays,
      units: units / _pow10(asset.scale),
      price: p?.$2,
      priceDate: p?.$1,
      priceManual: p?.$3 ?? false,
      valueMinor: r.read<int>('v'),
      investedMinor: r.read<int>('inv'),
    );
  }

  // ───────────── Tipos de cambio automáticos (0.8.3) ─────────────

  /// Actualiza los tipos de cambio de las huchas que los tienen en automático (por defecto, sí), como mucho cada
  /// 12 h: para cada moneda de sus cuentas distinta de la principal, el último cambio publicado. Las monedas que la
  /// fuente no conoce se quedan con el tipo que hubiera (se puede corregir a mano). Devuelve cuántos ha cambiado.
  Future<int> refreshRates({bool force = false}) async {
    if (source == null) return 0;
    var changed = 0;
    for (final jar in await (db.select(db.jars)..where((j) => j.deletedAt.isNull())).get()) {
      if (repo.jarSetting(jar, 'autoRates') == false) continue;
      final at = repo.jarSetting(jar, 'ratesAt') as int?;
      if (!force && at != null && nowMs() - at < const Duration(hours: 12).inMilliseconds) continue;
      final accounts = await (db.select(db.accounts)..where((a) => a.jarId.equals(jar.id) & a.deletedAt.isNull())).get();
      final currencies = accounts.map((a) => a.currency).toSet()..remove(jar.baseCurrency);
      if (currencies.isEmpty) continue;
      final rates = <String, double>{};
      for (final cur in currencies) {
        try {
          final h = await source!.fxHistory(jar.baseCurrency, cur, DateTime.now().subtract(const Duration(days: 10)));
          if (h.isNotEmpty && h.last.$2 > 0) rates[cur] = h.last.$2;
        } catch (_) {}
      }
      if (rates.isNotEmpty) {
        await repo.setRates(jar.id, rates);
        changed += rates.length;
      }
      await repo.setJarSetting(jar.id, 'ratesAt', nowMs());
    }
    return changed;
  }

  // ───────────── Cartera: varias posiciones en una cuenta (0.8.3) ─────────────
  //
  // Una cuenta de inversión sin fondo único puede tener varias posiciones (fondos, ETF, acciones, cripto). Lo que
  // entra en la cuenta es efectivo «sin invertir» hasta que se compra: a mano («Comprar») o solo, según el % de
  // reparto de cada posición. Valor = Σ unidades × precio de cada posición + efectivo. Las compras son movimientos
  // `trade` dentro de la cuenta: −efectivo y +posición (con sus unidades), así que no cambian el saldo; la
  // revalorización (`mreval`) ajusta el saldo al valor de mercado.

  Future<List<Position>> positionsOf(String accountId) =>
      (db.select(db.positions)..where((p) => p.accountId.equals(accountId) & p.deletedAt.isNull())).get();

  Future<Asset?> _assetById(String id) => (db.select(db.assets)..where((a) => a.id.equals(id))).getSingleOrNull();

  /// Crea el activo (como en el fondo único) y devuelve (id, precio en la moneda de la cuenta).
  Future<(String, double?)> _createAsset(Account acc, {required String name, required String isinOrSymbol, PriceQuote? quote, double? price, String kind = 'fund', int scale = 6}) async {
    final now = nowMs();
    double? quotePrice = quote?.price;
    if (quote != null && quote.currency != acc.currency) {
      final fx = await _fxAt(quote.currency, acc.currency, quote.date);
      quotePrice = fx == null ? null : quote.price * fx;
    }
    final assetId = newId();
    await db.into(db.assets).insert(AssetsCompanion.insert(
          id: assetId, createdAt: now, updatedAt: now, jarId: acc.jarId,
          name: name.trim().isEmpty ? (quote?.name ?? isinOrSymbol) : name.trim(),
          kind: Value(quote?.type == 'crypto' ? 'crypto' : kind), isin: Value(isinOrSymbol.trim()), symbol: Value(quote?.symbol ?? ''),
          currency: Value(quote?.currency ?? acc.currency), scale: Value(scale),
          autoPrice: Value(quote != null && price == null), lastFetch: Value(quote == null ? null : now),
        ));
    final p = price ?? quotePrice;
    final today = dateKey(DateTime.now());
    if (p != null) await _putPrice(acc.jarId, assetId, price != null ? today : dateKey(quote!.date), p, manual: price != null);
    return (assetId, p);
  }

  /// Añade una posición con [units] que ya tienes. [costMinor]: lo que te costó (sale del efectivo de la cuenta);
  /// null = lo que vale hoy. Si la cuenta era de fondo único, ese fondo pasa a ser la primera posición.
  Future<String> addPosition({
    required String accountId,
    required String name,
    required String isinOrSymbol,
    required double units,
    PriceQuote? quote,
    double? price,
    int? costMinor,
    int allocationPct = 0,
  }) async {
    var acc = await (db.select(db.accounts)..where((a) => a.id.equals(accountId))).getSingle();
    final today = dateKey(DateTime.now());
    final now = nowMs();
    if (acc.assetId != null) {
      // Fondo único → cartera: el fondo se queda como posición (sus unidades ya están en los movimientos). En el fondo
      // único, todo el dinero de la cuenta salvo lo pendiente de invertir ya está en participaciones: se pasa a la
      // posición sin cambiar unidades, y como efectivo queda solo lo pendiente.
      final invested = await _cashOf(acc.id, today) - await _pendingMinor(acc, today);
      if (invested != 0) await _trade(acc, acc.assetId!, invested, today, quantity: 0, ref: 'convert:${acc.assetId}');
      await db.into(db.positions).insert(PositionsCompanion.insert(
          id: newId(), createdAt: now, updatedAt: now, jarId: acc.jarId, accountId: acc.id, assetId: acc.assetId!,
          unitsSince: acc.unitsSince ?? today, allocationPct: const Value(100)));
      await (db.update(db.accounts)..where((a) => a.id.equals(acc.id))).write(const AccountsCompanion(assetId: Value(null)));
      acc = await (db.select(db.accounts)..where((a) => a.id.equals(accountId))).getSingle();
    }
    final (assetId, p) = await _createAsset(acc, name: name, isinOrSymbol: isinOrSymbol, quote: quote, price: price);
    await db.into(db.positions).insert(PositionsCompanion.insert(
        id: newId(), createdAt: now, updatedAt: now, jarId: acc.jarId, accountId: acc.id, assetId: assetId, unitsSince: today,
        allocationPct: Value(allocationPct)));
    final asset = (await _assetById(assetId))!;
    final q = (units * _pow10(asset.scale)).round();
    final cost = costMinor ?? (p == null ? 0 : (units * p * 100).round());
    await _trade(acc, assetId, cost, today, quantity: q, ref: 'open:$assetId');
    await refreshPortfolio(acc);
    return assetId;
  }

  /// Compra (o vende, con [amountMinor] negativo) [amountMinor] de una posición con el efectivo de la cuenta.
  /// Las unidades salen del precio de [date] o el siguiente publicado.
  Future<void> buy(String accountId, String assetId, int amountMinor, {String? date}) async {
    final acc = await (db.select(db.accounts)..where((a) => a.id.equals(accountId))).getSingle();
    await _trade(acc, assetId, amountMinor, date ?? dateKey(DateTime.now()), ref: 'buy:${newId()}');
    await refreshPortfolio(acc);
  }

  Future<void> _trade(Account acc, String assetId, int amountMinor, String date, {int? quantity, required String ref}) async {
    final txnId = deterministicId('trade', '${acc.id}:$ref');
    final now = nowMs();
    await db.transaction(() async {
      await db.into(db.txns).insertOnConflictUpdate(
          TxnsCompanion.insert(id: txnId, createdAt: now, updatedAt: now, jarId: acc.jarId, date: date, kind: 'trade', deletedAt: const Value(null)));
      await db.into(db.txnLines).insertOnConflictUpdate(TxnLinesCompanion.insert(
          id: deterministicId('trade-cash', txnId), createdAt: now, updatedAt: now, jarId: acc.jarId, transactionId: txnId,
          accountId: Value(acc.id), amountMinor: -amountMinor, currency: Value(acc.currency), baseMinor: -amountMinor, deletedAt: const Value(null)));
      await db.into(db.txnLines).insertOnConflictUpdate(TxnLinesCompanion.insert(
          id: deterministicId('trade-asset', txnId), createdAt: now, updatedAt: now, jarId: acc.jarId, transactionId: txnId,
          accountId: Value(acc.id), amountMinor: amountMinor, currency: Value(acc.currency), baseMinor: amountMinor,
          assetId: Value(assetId), quantityMinor: Value(quantity), sort: const Value(1), deletedAt: const Value(null)));
    });
  }

  Future<void> setAllocation(String positionId, int pct) => (db.update(db.positions)..where((p) => p.id.equals(positionId)))
      .write(PositionsCompanion(allocationPct: Value(pct.clamp(0, 100)), updatedAt: Value(nowMs())));

  /// Quita una posición: lo que vale vuelve al efectivo de la cuenta (como si se vendiera hoy).
  Future<void> removePosition(String positionId) async {
    final pos = await (db.select(db.positions)..where((p) => p.id.equals(positionId))).getSingle();
    final acc = await (db.select(db.accounts)..where((a) => a.id.equals(pos.accountId))).getSingle();
    final asset = await _assetById(pos.assetId);
    final today = dateKey(DateTime.now());
    final units = await _unitsOf(acc.id, pos.assetId, today);
    final p = (await priceAt(pos.assetId, today))?.$2;
    if (asset != null && units != 0 && p != null) {
      final value = (units / _pow10(asset.scale) * p * 100).round();
      await _trade(acc, pos.assetId, -value, today, quantity: -units, ref: 'close:${pos.id}');
    }
    await (db.update(db.positions)..where((x) => x.id.equals(positionId))).write(PositionsCompanion(deletedAt: Value(nowMs())));
    await refreshPortfolio(acc);
  }

  Future<int> _unitsOf(String accountId, String assetId, String upTo) async {
    final r = await db.customSelect(
      '''
      SELECT COALESCE(SUM(l.quantity_minor), 0) AS q FROM transaction_lines l JOIN transactions t ON t.id = l.transaction_id
      WHERE l.account_id = ? AND l.asset_id = ? AND t.deleted_at IS NULL AND l.deleted_at IS NULL AND t.status = 'paid' AND t.date <= ?
      ''',
      variables: [Variable.withString(accountId), Variable.withString(assetId), Variable.withString(upTo)],
    ).getSingle();
    return r.read<int>('q');
  }

  /// Efectivo sin invertir de la cuenta en [upTo]: todo lo que no es de una posición ni revalorización.
  Future<int> _cashOf(String accountId, String upTo) async {
    final r = await db.customSelect(
      '''
      SELECT COALESCE(SUM(l.amount_minor), 0) AS v FROM transaction_lines l JOIN transactions t ON t.id = l.transaction_id
      WHERE l.account_id = ? AND l.asset_id IS NULL AND t.deleted_at IS NULL AND l.deleted_at IS NULL AND t.status = 'paid'
        AND t.date <= ? AND t.kind NOT IN ('revaluation')
      ''',
      variables: [Variable.withString(accountId), Variable.withString(upTo)],
    ).getSingle();
    return r.read<int>('v');
  }

  /// Reparte lo que va llegando (aportaciones e ingresos posteriores a las posiciones) según el % de cada una,
  /// pasados los días de espera de la cuenta. Cada entrada se reparte una sola vez (id determinista).
  Future<void> _autoAllocate(Account acc, List<Position> positions) async {
    final active = positions.where((p) => p.allocationPct > 0).toList();
    if (active.isEmpty) return;
    final since = positions.map((p) => p.unitsSince).reduce((a, b) => a.compareTo(b) < 0 ? a : b);
    final rows = await db.customSelect(
      '''
      SELECT l.id AS id, l.amount_minor AS v, t.date AS d FROM transaction_lines l JOIN transactions t ON t.id = l.transaction_id
      WHERE l.account_id = ? AND l.asset_id IS NULL AND l.amount_minor > 0 AND t.deleted_at IS NULL AND l.deleted_at IS NULL
        AND t.status = 'paid' AND t.date > ? AND t.kind NOT IN ('revaluation', 'adjustment', 'opening', 'trade')
      ''',
      variables: [Variable.withString(acc.id), Variable.withString(since)],
    ).get();
    final today = dateKey(DateTime.now());
    for (final r in rows) {
      final date = dateKey(addDays(parseDateKey(r.read<String>('d')), acc.investDelayDays));
      if (date.compareTo(today) > 0) continue;
      final total = r.read<int>('v');
      for (final p in active) {
        final ref = 'alloc:${r.read<String>('id')}:${p.assetId}';
        final exists = await (db.select(db.txns)..where((t) => t.id.equals(deterministicId('trade', '${acc.id}:$ref')))).getSingleOrNull();
        if (exists != null) continue;
        await _trade(acc, p.assetId, (total * p.allocationPct / 100).round(), date, ref: ref);
      }
    }
  }

  /// Lo pagado en compras de [assetId] hasta [upTo] que aún no tienen participaciones (esperan el precio de su día).
  Future<int> _pendingTradeCost(String accountId, String assetId, String upTo) async {
    final r = await db.customSelect(
      '''
      SELECT COALESCE(SUM(l.amount_minor), 0) AS v FROM transaction_lines l JOIN transactions t ON t.id = l.transaction_id
      WHERE l.account_id = ? AND l.asset_id = ? AND l.quantity_minor IS NULL AND t.kind = 'trade' AND t.status = 'paid'
        AND t.deleted_at IS NULL AND l.deleted_at IS NULL AND t.date <= ?
      ''',
      variables: [Variable.withString(accountId), Variable.withString(assetId), Variable.withString(upTo)],
    ).getSingle();
    return r.read<int>('v');
  }

  /// Unidades de las compras que aún no las tienen, al precio de su fecha (o el siguiente publicado).
  Future<void> _fillTradeUnits(Account acc) async {
    final rows = await db.customSelect(
      '''
      SELECT l.id AS id, l.amount_minor AS v, l.asset_id AS a, t.date AS d, t.id AS t FROM transaction_lines l JOIN transactions t ON t.id = l.transaction_id
      WHERE l.account_id = ? AND l.asset_id IS NOT NULL AND l.quantity_minor IS NULL AND t.kind = 'trade'
        AND t.deleted_at IS NULL AND l.deleted_at IS NULL
      ''',
      variables: [Variable.withString(acc.id)],
    ).get();
    for (final r in rows) {
      final asset = await _assetById(r.read<String>('a'));
      if (asset == null) continue;
      final date = r.read<String>('d');
      final price = await _priceOnOrAfter(asset.id, date) ?? (asset.autoPrice ? null : (await priceAt(asset.id, date))?.$2);
      if (price == null || price <= 0) continue;
      final v = r.read<int>('v');
      if (v > 0 && (asset.minFraction ?? '').isNotEmpty) {
        // Fracción mínima: se compran fracciones enteras y lo que sobra se queda en el efectivo de la cuenta.
        final (units, spent) = buyable(asset, v, price);
        final now = nowMs();
        await (db.update(db.txnLines)..where((l) => l.id.equals(r.read<String>('id'))))
            .write(TxnLinesCompanion(quantityMinor: Value(units), amountMinor: Value(spent), baseMinor: Value(spent), updatedAt: Value(now)));
        await (db.update(db.txnLines)..where((l) => l.id.equals(deterministicId('trade-cash', r.read<String>('t')))))
            .write(TxnLinesCompanion(amountMinor: Value(-spent), baseMinor: Value(-spent), updatedAt: Value(now)));
        continue;
      }
      await (db.update(db.txnLines)..where((l) => l.id.equals(r.read<String>('id')))).write(TxnLinesCompanion(
          quantityMinor: Value((v / 100 / price * _pow10(asset.scale)).round()), updatedAt: Value(nowMs())));
    }
  }

  /// Fija el saldo de la cartera en [date] a Σ unidades × precio + efectivo.
  Future<void> _revaluePortfolio(Account acc, List<Position> positions, String date) async {
    final txnId = deterministicId('mreval', '${acc.id}:$date');
    var value = await _cashOf(acc.id, date);
    for (final p in positions) {
      final asset = await _assetById(p.assetId);
      if (asset == null) continue;
      final units = await _unitsOf(acc.id, p.assetId, date);
      final price = (await priceAt(p.assetId, date))?.$2;
      if (price == null) {
        // Sin precio todavía: cuenta por lo que costó.
        final cost = await db.customSelect(
          '''
          SELECT COALESCE(SUM(l.amount_minor), 0) AS v FROM transaction_lines l JOIN transactions t ON t.id = l.transaction_id
          WHERE l.account_id = ? AND l.asset_id = ? AND t.kind = 'trade' AND t.status = 'paid' AND t.deleted_at IS NULL AND l.deleted_at IS NULL AND t.date <= ?
          ''',
          variables: [Variable.withString(acc.id), Variable.withString(p.assetId), Variable.withString(date)],
        ).getSingle();
        value += cost.read<int>('v');
      } else {
        value += (units / _pow10(asset.scale) * price * 100).round() + await _pendingTradeCost(acc.id, p.assetId, date);
      }
    }
    final balance = await _balanceExcluding(acc.id, date, txnId);
    final diff = value - balance;
    final now = nowMs();
    if (diff == 0) {
      await _dropReval(txnId, now);
      return;
    }
    final cat = await (db.select(db.categories)..where((c) => c.jarId.equals(acc.jarId) & c.systemKey.equals('adjustment'))).getSingleOrNull();
    if (await _revalUnchanged(txnId, deterministicId('mreval-line', txnId), deterministicId('mreval-cat', txnId), diff, null, cat?.id)) return;
    await db.transaction(() async {
      await db.into(db.txns).insertOnConflictUpdate(TxnsCompanion.insert(
          id: txnId, createdAt: now, updatedAt: now, jarId: acc.jarId, date: date, kind: 'revaluation', deletedAt: const Value(null)));
      await db.into(db.txnLines).insertOnConflictUpdate(TxnLinesCompanion.insert(
          id: deterministicId('mreval-line', txnId), createdAt: now, updatedAt: now, jarId: acc.jarId, transactionId: txnId,
          accountId: Value(acc.id), amountMinor: diff, currency: Value(acc.currency), baseMinor: diff, deletedAt: const Value(null)));
      await db.into(db.txnLines).insertOnConflictUpdate(TxnLinesCompanion.insert(
          id: deterministicId('mreval-cat', txnId), createdAt: now, updatedAt: now, jarId: acc.jarId, transactionId: txnId,
          categoryId: Value(cat?.id), amountMinor: -diff, currency: Value(acc.currency), baseMinor: -diff, sort: const Value(1),
          deletedAt: const Value(null)));
    });
  }

  /// Precios, reparto automático, unidades y valoración de una cartera.
  Future<bool> refreshPortfolio(Account acc, {bool force = false}) async {
    final positions = await positionsOf(acc.id);
    if (positions.isEmpty) return true;
    var ok = true;
    for (final p in positions) {
      final asset = await _assetById(p.assetId);
      if (asset != null && !await _download(acc, asset, since: p.unitsSince, force: force)) ok = false;
    }
    await _autoAllocate(acc, positions);
    await _fillTradeUnits(acc);
    final today = dateKey(DateTime.now());
    var latest = '';
    for (final p in positions) {
      final d = (await priceAt(p.assetId, today))?.$1;
      if (d != null && d.compareTo(latest) > 0) latest = d;
    }
    final since = positions.map((p) => p.unitsSince).reduce((a, b) => a.compareTo(b) < 0 ? a : b);
    await _revaluePortfolio(acc, positions, latest.isEmpty ? today : _notBefore(latest, since));
    return ok;
  }

  /// Resumen de la cartera: cada posición (unidades, precio, valor, coste) y el efectivo sin invertir.
  Future<PortfolioInfo?> portfolio(String accountId) async {
    final positions = await positionsOf(accountId);
    if (positions.isEmpty) return null;
    final today = dateKey(DateTime.now());
    final out = <PositionInfo>[];
    for (final p in positions) {
      final asset = await _assetById(p.assetId);
      if (asset == null) continue;
      final units = await _unitsOf(accountId, p.assetId, today) / _pow10(asset.scale);
      final price = await priceAt(p.assetId, today);
      final cost = (await db.customSelect(
        '''
        SELECT COALESCE(SUM(l.amount_minor), 0) AS v FROM transaction_lines l JOIN transactions t ON t.id = l.transaction_id
        WHERE l.account_id = ? AND l.asset_id = ? AND t.kind <> 'revaluation' AND t.deleted_at IS NULL AND l.deleted_at IS NULL AND t.status = 'paid'
        ''',
        variables: [Variable.withString(accountId), Variable.withString(p.assetId)],
      ).getSingle()).read<int>('v');
      // Las compras que aún no tienen participaciones (el fondo publica el precio de hoy mañana) cuentan por lo que
      // costaron: si no, el valor no las incluiría y la ganancia bajaría lo comprado hasta que llegue el precio.
      final pending = price == null ? 0 : await _pendingTradeCost(accountId, p.assetId, today);
      out.add(PositionInfo(p, asset, units, price?.$2, price?.$1, price == null ? cost : (units * price.$2 * 100).round() + pending, cost,
          pendingMinor: pending));
    }
    return PortfolioInfo(out, await _cashOf(accountId, today));
  }
}

class PositionInfo {
  final Position position;
  final Asset asset;
  final double units;
  final double? price;
  final String? priceDate;
  final int valueMinor;
  final int costMinor;
  /// Compras que aún esperan su precio (ya incluidas en [valueMinor] por lo que costaron).
  final int pendingMinor;
  const PositionInfo(this.position, this.asset, this.units, this.price, this.priceDate, this.valueMinor, this.costMinor, {this.pendingMinor = 0});
  int get gainMinor => valueMinor - costMinor;
}

class PortfolioInfo {
  final List<PositionInfo> positions;
  final int cashMinor;
  const PortfolioInfo(this.positions, this.cashMinor);
  int get valueMinor => positions.fold(0, (a, p) => a + p.valueMinor) + cashMinor;
}
