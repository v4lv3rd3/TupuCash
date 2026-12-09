import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:sqlite3/common.dart';

import '../platform/native_sqlite.dart';

/// Lector de copias de seguridad de Money Pro (`.back`). Formato documentado en DATA_MODEL.md §8.
///
/// El `.back` es un contenedor sin compresión de entradas `<ruta>\n<tamaño>\n<contenido>\n`.
/// Dentro hay un `info.plist` (perfil) y `database.sql` (SQLite con todos los datos).

class MpAccount {
  final String id;
  final String name;
  final String currency;

  /// `available` | `asset` | `credit_card` | `liability`
  final String group;
  final bool hidden;
  final int order;

  /// Saldo que Money Pro tenía calculado (solo para verificar).
  final double storedBalance;
  final String description;
  const MpAccount(this.id, this.name, this.currency, this.group, this.hidden, this.order, this.storedBalance,
      [this.description = '']);

  MpAccount withGroup(String g) => MpAccount(id, name, currency, g, hidden, order, storedBalance, description);
}

class MpCategory {
  final String id;
  final String name;
  final String kind; // expense | income
  final String? parentId;
  final bool hidden;
  final int order;

  /// Cuenta por defecto de la categoría en Money Pro (`defaultCashFlowPrimaryKey`), si tiene.
  final String? defaultAccountId;
  const MpCategory(this.id, this.name, this.kind, this.parentId, this.hidden, this.order, [this.defaultAccountId]);
}

class MpTxn {
  final String id;
  final int type;
  final DateTime date;
  final String? accountId;
  final String? secondAccountId;
  final String? assetAccountId;
  final double sum;
  final double secondSum;
  final List<(String categoryId, double sum)> splits;
  final String note;
  final String reference;
  final bool cleared;

  /// Plantilla de un programado (`transactionClassType` ≠ 0): describe el plan, no es un movimiento real y Money Pro no
  /// la cuenta en el saldo. Sus ocurrencias son movimientos aparte (`<id>.AAAAMMDD`).
  final bool isPlan;
  const MpTxn(this.id, this.type, this.date, this.accountId, this.secondAccountId, this.assetAccountId, this.sum,
      this.secondSum, this.splits, this.note, this.reference, this.cleared, {this.isPlan = false});
}

/// Regla recurrente de Money Pro: un movimiento «padre» con periodicidad; los «hijos» generados apuntan a él.
class MpSchedule {
  final MpTxn parent;
  final String freq; // day | week | month | year
  final int interval;
  final DateTime? end;
  final DateTime lastGenerated;
  const MpSchedule(this.parent, this.freq, this.interval, this.end, this.lastGenerated);
}

class MoneyProBackup {
  final String profileName;
  final String baseCurrency;

  /// Unidades de cada moneda por 1 unidad de la moneda principal (USD 1.0856 = 1 € vale 1,0856 $).
  final Map<String, double> rates;
  final List<MpAccount> accounts;
  final List<MpCategory> categories;
  final List<MpTxn> transactions;
  final List<MpSchedule> schedules;
  final int attachments;

  /// Movimientos de tipos que aún no se importan (pasivos, ventas de activo…).
  final int unsupported;

  const MoneyProBackup({
    required this.profileName,
    required this.baseCurrency,
    required this.rates,
    required this.accounts,
    required this.categories,
    required this.transactions,
    this.schedules = const [],
    required this.attachments,
    required this.unsupported,
  });

  static const supportedTypes = {0, 1, 2, 3, 7, 8};

  /// IDs de categorías usadas por algún movimiento (incluye los padres de las usadas).
  Set<String> get usedCategoryIds {
    final used = <String>{for (final t in transactions) for (final s in t.splits) s.$1};
    final byId = {for (final c in categories) c.id: c};
    for (final id in used.toList()) {
      final parent = byId[id]?.parentId;
      if (parent != null) used.add(parent);
    }
    return used;
  }

  DateTime? get firstDate => transactions.isEmpty ? null : transactions.map((t) => t.date).reduce((a, b) => a.isBefore(b) ? a : b);
  DateTime? get lastDate => transactions.isEmpty ? null : transactions.map((t) => t.date).reduce((a, b) => a.isAfter(b) ? a : b);

  // ───────────────────────── Lectura ─────────────────────────

  /// Separa las entradas del contenedor `.back`.
  static Map<String, Uint8List> unpack(Uint8List b) {
    final out = <String, Uint8List>{};
    var i = 0;
    int nl(int from) {
      final j = b.indexOf(10, from);
      if (j < 0) throw const FormatException('No es una copia de Money Pro (.back)');
      return j;
    }

    while (i < b.length) {
      while (i < b.length && b[i] == 10) {
        i++;
      }
      if (i >= b.length) break;
      final j = nl(i);
      final name = utf8.decode(b.sublist(i, j));
      final k = nl(j + 1);
      final size = int.tryParse(utf8.decode(b.sublist(j + 1, k)));
      if (size == null || size < 0 || k + 1 + size > b.length) {
        throw const FormatException('No es una copia de Money Pro (.back)');
      }
      out[name] = Uint8List.sublistView(b, k + 1, k + 1 + size);
      i = k + 1 + size;
    }
    return out;
  }

  static Future<MoneyProBackup> parse(Uint8List bytes, {required Directory tempDir}) async {
    final entries = unpack(bytes);
    final dbEntry = entries.entries.where((e) => e.key.endsWith('/database.sql')).firstOrNull;
    if (dbEntry == null) throw const FormatException('La copia no contiene base de datos');

    final info = entries['info.plist'];
    final profile = info == null
        ? 'Money Pro'
        : RegExp(r'<key>accountName</key>\s*<string>([^<]*)</string>').firstMatch(utf8.decode(info, allowMalformed: true))?.group(1) ??
            'Money Pro';
    final attachments = entries.keys.where((k) => k.contains('/ObjectsData/') && k.contains('/images/')).length;

    final file = File(p.join(tempDir.path, 'moneypro-${DateTime.now().microsecondsSinceEpoch}.sqlite'));
    await file.writeAsBytes(dbEntry.value, flush: true);
    final db = openSqliteFile(file.path, readOnly: true);
    try {
      // Un fichero ajeno: que su esquema (vistas, disparadores) no pueda ejecutar funciones al leerlo.
      db.execute('PRAGMA trusted_schema = OFF');
      return _read(db, profile, attachments);
    } finally {
      db.close();
      try {
        await file.delete();
      } catch (_) {}
    }
  }

  static MoneyProBackup _read(CommonDatabase db, String profile, int attachments) {
    String str(Object? v) => (v ?? '').toString();
    double dbl(Object? v) => v is num ? v.toDouble() : double.tryParse(str(v)) ?? 0;
    bool flag(Object? v) => v is num && v != 0;

    final rates = <String, double>{};
    var base = 'EUR';
    for (final r in db.select('SELECT key, rate, isDefault FROM currency')) {
      rates[str(r['key'])] = dbl(r['rate']) == 0 ? 1 : dbl(r['rate']);
      if (flag(r['isDefault'])) base = str(r['key']);
    }

    final accounts = [
      for (final r in db.select('SELECT * FROM balance WHERE isDeleted = 0 ORDER BY balanceType, indexNumber'))
        MpAccount(
          str(r['primaryKey']),
          str(r['name']).trim(),
          str(r['currencyKey']).isEmpty ? base : str(r['currencyKey']),
          switch (r['balanceType']) { 1 => 'credit_card', 2 => 'asset', 3 => 'liability', _ => 'available' },
          flag(r['isHidden']),
          (r['indexNumber'] as int?) ?? 0,
          dbl(r['sum']),
          str(r['description']).trim(),
        ),
    ];

    final categories = [
      for (final r in db.select('SELECT * FROM category WHERE isDeleted = 0 ORDER BY indexNumber'))
        MpCategory(
          str(r['primaryKey']),
          str(r['name']).trim(),
          r['flowType'] == 1 ? 'income' : 'expense',
          str(r['parentPrimaryKey']).isEmpty ? null : str(r['parentPrimaryKey']),
          flag(r['hidden']),
          (r['indexNumber'] as int?) ?? 0,
          r.keys.contains('defaultCashFlowPrimaryKey') && str(r['defaultCashFlowPrimaryKey']).isNotEmpty ? str(r['defaultCashFlowPrimaryKey']) : null,
        ),
    ];

    final splits = <String, List<(String, double)>>{};
    for (final r in db.select('SELECT transactionsPrimaryKey AS t, categoryPrimaryKey AS c, sum FROM splitTransaction ORDER BY "index"')) {
      splits.putIfAbsent(str(r['t']), () => []).add((str(r['c']), dbl(r['sum'])));
    }

    var unsupported = 0;
    final txns = <MpTxn>[];
    for (final r in db.select('SELECT * FROM transactions WHERE isDeleted = 0 ORDER BY date')) {
      final type = (r['transactionType'] as int?) ?? -1;
      if (!supportedTypes.contains(type)) {
        unsupported++;
        continue;
      }
      String? key(String col) => str(r[col]).isEmpty ? null : str(r[col]);
      txns.add(MpTxn(
        str(r['primaryKey']),
        type,
        DateTime.fromMillisecondsSinceEpoch((dbl(r['date']) * 1000).round()),
        key('cashFlowPrimaryKey'),
        key('secondCashFlowPrimaryKey'),
        key('assetsPrimaryKey'),
        dbl(r['sum']),
        dbl(r['secondSum']),
        splits[str(r['primaryKey'])] ?? const [],
        str(r['description']).trim(),
        str(r['checkNumber']).trim(),
        flag(r['isCleared']),
        isPlan: ((r['transactionClassType'] as int?) ?? 0) != 0,
      ));
    }

    // Tipo de cuenta en TupuCash: los activos con compras o revalorizaciones son inversión;
    // las cuentas cripto se reconocen por el nombre o la moneda.
    final invested = <String>{
      for (final t in txns)
        if (t.type == 3 && t.assetAccountId != null) t.assetAccountId!,
      for (final t in txns)
        if (t.type == 8 && t.accountId != null) t.accountId!,
    };
    final cryptoName = RegExp(r'\b(btc|bitcoin|eth|usdc|usdt|cripto|crypto|wirex|bit2me|binance|coinbase|kraken)\b', caseSensitive: false);
    const cryptoCurrencies = {'BTC', 'ETH', 'USDC', 'USDT'};
    final typed = [
      for (final a in accounts)
        if (cryptoCurrencies.contains(a.currency) || cryptoName.hasMatch(a.name))
          a.withGroup('crypto')
        else if (a.group == 'asset' && invested.contains(a.id))
          a.withGroup('investment')
        else
          a,
    ];

    // Programados activos: sin fecha de fin (o futura) y que siguen generando (o empiezan en el futuro).
    final schedules = <MpSchedule>[];
    final byId = {for (final t in txns) t.id: t};
    final hasPeriodicity = db.select("SELECT COUNT(*) AS n FROM sqlite_master WHERE name = 'periodicity'").first['n'] == 1;
    if (hasPeriodicity) {
      final now = DateTime.now();
      for (final r in db.select('''
          SELECT t.primaryKey AS pk, p.periodicityType AS type, p.count AS n, p.endDate AS endDate,
            (SELECT MAX(c.date) FROM transactions c WHERE c.isDeleted = 0 AND c.planPrimaryKey = t.primaryKey) AS lastKid,
            (SELECT COUNT(*) FROM transactions c WHERE c.isDeleted = 0 AND c.planPrimaryKey = t.primaryKey) AS kids
          FROM transactions t JOIN periodicity p ON p.primaryKey = t.periodicityPrimaryKey
          WHERE t.isDeleted = 0 AND p.periodicityType <> 0''')) {
        final parent = byId[str(r['pk'])];
        if (parent == null) continue;
        final freq = switch (r['type']) { 1 => 'day', 2 => 'week', 4 => 'month', 7 => 'year', _ => null };
        if (freq == null) continue;
        final end = dbl(r['endDate']) > 0 ? DateTime.fromMillisecondsSinceEpoch((dbl(r['endDate']) * 1000).round()) : null;
        if (end != null && end.isBefore(now)) continue;
        final kids = (r['kids'] as int?) ?? 0;
        if (kids == 0 && parent.date.isBefore(now)) continue; // nunca llegó a generar: inactiva
        final lastKid = dbl(r['lastKid']) > 0 ? DateTime.fromMillisecondsSinceEpoch((dbl(r['lastKid']) * 1000).round()) : parent.date;
        schedules.add(MpSchedule(parent, freq, (r['n'] as int?) ?? 1, end, lastKid.isAfter(parent.date) ? lastKid : parent.date));
      }
    }

    return MoneyProBackup(
      schedules: schedules,
      profileName: profile,
      baseCurrency: base,
      rates: rates,
      accounts: typed,
      categories: categories,
      transactions: txns,
      attachments: attachments,
      unsupported: unsupported,
    );
  }
}
