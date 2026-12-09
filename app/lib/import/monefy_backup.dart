import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';
import 'package:sqlite3/common.dart';

import '../platform/native_sqlite.dart';
import 'csv.dart';

/// Copia de seguridad de Monefy (Ajustes → Datos → Crear copia de seguridad): una base de datos SQLite cifrada
/// con AES-128-ECB y la clave fija de la app. A diferencia del CSV, trae el **saldo inicial** de cada cuenta,
/// los importes exactos y las transferencias como tales.
class MonefyBackup {
  /// Movimientos en el mismo formato que un CSV de Monefy (las transferencias, como «To 'Cuenta'»).
  final List<CsvRow> rows;

  /// Saldo inicial de cada cuenta: nombre → (importe, moneda). Incluye las cuentas sin movimientos.
  final Map<String, (double, String)> openings;

  const MonefyBackup(this.rows, this.openings);

  static final _key = Uint8List.fromList(utf8.encode('MyDifficultPassw'));
  static final _sqliteMagic = utf8.encode('SQLite format 3');

  static bool _startsWithMagic(List<int> b) {
    for (var i = 0; i < _sqliteMagic.length; i++) {
      if (b[i] != _sqliteMagic[i]) return false;
    }
    return true;
  }

  /// Descifra la copia (si no está ya en claro). Devuelve null si no es una copia de Monefy.
  static Uint8List? decrypt(List<int> bytes) {
    final data = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
    if (data.length > 16 && _startsWithMagic(data)) return data;
    if (data.isEmpty || data.length % 16 != 0) return null;
    final aes = AESEngine()..init(false, KeyParameter(_key));
    final out = Uint8List(data.length);
    for (var off = 0; off < data.length; off += 16) {
      aes.processBlock(data, off, out, off);
    }
    if (!_startsWithMagic(out)) return null;
    // Relleno PKCS#7.
    final pad = out.last;
    final len = pad >= 1 && pad <= 16 && out.sublist(out.length - pad).every((x) => x == pad) ? out.length - pad : out.length;
    return Uint8List.sublistView(out, 0, len);
  }

  /// Lee la copia. [tempDir]: dónde dejar la base de datos descifrada mientras se lee (se borra al terminar).
  /// Devuelve null si el fichero no es una copia de Monefy.
  static Future<MonefyBackup?> read(List<int> bytes, {required Directory tempDir}) async {
    final plain = decrypt(bytes);
    if (plain == null) return null;
    final file = File('${tempDir.path}/monefy-${DateTime.now().microsecondsSinceEpoch}.sqlite');
    await file.writeAsBytes(plain, flush: true);
    final CommonDatabase db;
    try {
      db = openSqliteFile(file.path, readOnly: true);
    } catch (_) {
      await file.delete();
      return null;
    }
    try {
      // Un fichero ajeno: que su esquema (vistas, disparadores) no pueda ejecutar funciones al leerlo.
      db.execute('PRAGMA trusted_schema = OFF');
      final tables = db.select("SELECT name FROM sqlite_master WHERE type = 'table'").map((r) => r['name'] as String).toSet();
      if (!tables.containsAll({'accounts', 'categories', 'transactions'})) return null;
      return _parse(db, tables);
    } on SqliteException {
      return null;
    } finally {
      db.close();
      if (await file.exists()) await file.delete();
    }
  }

  static MonefyBackup _parse(CommonDatabase db, Set<String> tables) {
    // Monedas: el id es el código numérico ISO (978 = EUR).
    final currencies = <int, String>{};
    if (tables.contains('Currency')) {
      for (final r in db.select('SELECT _id, alphabeticCode FROM Currency')) {
        currencies[r['_id'] as int] = (r['alphabeticCode'] as String?) ?? 'EUR';
      }
    }
    // Importes: el texto («12.5») es exacto; si falta, los «céntimos» (cuya escala se deduce de las filas que traen
    // ambos, por si no son centésimas).
    var scale = 100.0;
    for (final t in ['transactions', 'transfers', 'accounts']) {
      if (!tables.contains(t)) continue;
      final a = t == 'accounts' ? 'initialAmount' : 'amount';
      for (final r in db.select('SELECT $a AS a, ${a}Cents AS c FROM $t WHERE ${a}Cents <> 0 LIMIT 20')) {
        final v = parseAmount('${r['a'] ?? ''}', decimalComma: false);
        if (v != null && v != 0) {
          final ratio = ((r['c'] as int) / v).abs();
          for (final s in [100.0, 1000.0, 10000.0, 1000000.0]) {
            if ((ratio - s).abs() / s < 0.01) scale = s;
          }
        }
      }
    }
    double amountOf(Object? text, Object? cents) {
      final v = parseAmount('${text ?? ''}', decimalComma: false);
      if (v != null && v != 0) return v;
      return ((cents as int?) ?? 0) / scale;
    }

    DateTime dateOf(Object? ms) => DateTime.fromMillisecondsSinceEpoch((ms as int?) ?? 0);

    final accounts = <String, (String, String)>{}; // id → (nombre, moneda)
    final openings = <String, (double, String)>{};
    for (final r in db.select('SELECT * FROM accounts WHERE deletedOn IS NULL')) {
      final name = ((r['title'] as String?) ?? '').trim();
      final cur = currencies[r['currencyId']] ?? 'EUR';
      accounts[r['_id'] as String] = (name, cur);
      final init = amountOf(r['initialAmount'], r['initialAmountCents']);
      openings[name] = (init, cur);
    }
    final categories = <String, (String, String)>{}; // id → (tipo, nombre)
    for (final r in db.select('SELECT _id, categoryType, title FROM categories')) {
      categories[r['_id'] as String] = (((r['categoryType'] as String?) ?? 'Expense').toLowerCase(), ((r['title'] as String?) ?? '').trim());
    }

    final rows = <CsvRow>[];
    var line = 0;
    for (final r in db.select('SELECT * FROM transactions WHERE deletedOn IS NULL ORDER BY createdOn')) {
      line++;
      final acc = accounts[r['account_id']];
      if (acc == null) continue; // de una cuenta borrada
      final cat = categories[r['category_id']] ?? ('expense', '');
      final v = amountOf(r['amount'], r['amountCents']).abs();
      rows.add(CsvRow(
        line: line,
        date: dateOf(r['createdOn']),
        amount: cat.$1 == 'income' ? v : -v,
        note: ((r['note'] as String?) ?? '').trim(),
        category: cat.$2,
        account: acc.$1,
        currency: acc.$2,
        raw: '${acc.$1} · ${cat.$2} · ${r['amount']}',
      ));
    }
    if (tables.contains('transfers')) {
      for (final r in db.select('SELECT * FROM transfers WHERE deletedOn IS NULL ORDER BY createdOn')) {
        line++;
        final from = accounts[r['accountFrom']], to = accounts[r['accountTo']];
        if (from == null || to == null) continue;
        final v = amountOf(r['amount'], r['amountCents']).abs();
        rows.add(CsvRow(
          line: line,
          date: dateOf(r['createdOn']),
          amount: -v,
          note: ((r['note'] as String?) ?? '').trim(),
          category: "To '${to.$1}'",
          account: from.$1,
          currency: from.$2,
          raw: '${from.$1} → ${to.$1} · ${r['amount']}',
        ));
      }
    }
    return MonefyBackup(rows, openings);
  }
}
