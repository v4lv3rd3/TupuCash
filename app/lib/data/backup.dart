import 'dart:io';

import 'package:drift/drift.dart';
import 'package:sqlite3/common.dart';

import '../platform/native_sqlite.dart';

import '../core/ids.dart';
import 'db.dart';

class BackupException implements Exception {
  /// `invalid` (no es una copia de TupuCash) | `tooNew` (de una versión más nueva de la app)
  final String kind;
  const BackupException(this.kind);
  @override
  String toString() => 'BackupException($kind)';
}

/// Ajustes que viajan con la copia (tema, idioma, avisos, copias automáticas, plantillas de CSV…). No viajan los del
/// propio móvil: PIN y huella (para no quedarse fuera en otro móvil), la carpeta elegida para la copia externa (el
/// permiso es de este móvil), fechas de la última copia o comprobación, ni datos temporales.
bool isPortableSetting(String key) =>
    const {
      'theme', 'locale', 'accent', 'accentPerJar', 'todaySummary', 'simple', 'privacy', 'notify', 'notifyV', 'updateEvery',
      'autoBackupHours', 'extBackupDays', 'csvPresets', 'jar', 'tutorialDone', 'qeDrafts', 'qeSwipe',
      'bizRegion', 'bizExtra', 'bizRemoved', // festivos de los días hábiles
    }.contains(key) ||
    key.startsWith('lastAccount:') ||
    key.startsWith('defaultAccount:') ||
    key.startsWith('jarColor:');

/// Lo que trae una copia: versión del esquema, huchas y movimientos.
typedef BackupInfo = ({int schema, int jars, int txns});

/// Copia de seguridad completa: la base de datos entera en un fichero `.tupucash` (SQLite).
///
/// - Guardar: `VACUUM INTO` hace una copia coherente aunque la app la esté usando.
/// - Recuperar: la copia se pone al día (migraciones) en un fichero aparte y después se copian sus tablas sobre
///   las de la app, dentro de una transacción (si algo falla, no se pierde nada). Los ajustes del móvil (`prefs`)
///   no se tocan.
class Backup {
  final AppDatabase db;
  Backup(this.db);

  static const extension = 'tupucash';

  static String fileName(DateTime now) => 'TupuCash-${dateKey(now)}.$extension';

  /// Escribe la copia en [dir] y devuelve el fichero.
  Future<File> exportTo(Directory dir, {DateTime? now}) async {
    final f = File('${dir.path}/${fileName(now ?? DateTime.now())}');
    if (await f.exists()) await f.delete();
    await db.customStatement('VACUUM INTO ?', [f.path]);
    return f;
  }

  /// Comprueba que el fichero es una copia de TupuCash que esta versión puede leer.
  static BackupInfo inspect(String path, {required int currentSchema}) {
    final CommonDatabase raw;
    try {
      raw = openSqliteFile(path, readOnly: true);
    } catch (_) {
      throw const BackupException('invalid');
    }
    try {
      return inspectDb(raw, currentSchema: currentSchema);
    } finally {
      raw.close();
    }
  }

  /// Lo mismo que [inspect] con la copia ya abierta (en el navegador, en memoria). No la cierra.
  static BackupInfo inspectDb(CommonDatabase raw, {required int currentSchema}) {
    try {
      // Que el esquema de un fichero ajeno no pueda ejecutar funciones al leerlo; y una copia de la app no trae vistas.
      raw.execute('PRAGMA trusted_schema = OFF');
      final views = raw.select("SELECT COUNT(*) AS n FROM sqlite_master WHERE type = 'view'").first['n'] as int;
      if (views > 0) throw const BackupException('invalid');
      final tables = raw.select("SELECT name FROM sqlite_master WHERE type = 'table'").map((r) => r['name'] as String).toSet();
      if (!tables.containsAll({'jars', 'accounts', 'transactions', 'transaction_lines', 'categories'})) {
        throw const BackupException('invalid');
      }
      final schema = raw.select('PRAGMA user_version').first.values.first as int;
      if (schema > currentSchema) throw const BackupException('tooNew');
      final jars = raw.select('SELECT COUNT(*) AS n FROM jars WHERE deleted_at IS NULL').first['n'] as int;
      final txns = raw.select("SELECT COUNT(*) AS n FROM transactions WHERE deleted_at IS NULL AND kind NOT IN ('opening', 'revaluation')")
          .first['n'] as int;
      return (schema: schema, jars: jars, txns: txns);
    } on SqliteException {
      throw const BackupException('invalid');
    }
  }

  /// Quita los disparadores que traiga una copia (los de sincronizar son de cada dispositivo): así nada escrito por otro
  /// se ejecuta al ponerla al día.
  static void dropTriggers(CommonDatabase raw) {
    raw.execute('PRAGMA trusted_schema = OFF');
    for (final r in raw.select("SELECT name FROM sqlite_master WHERE type = 'trigger'").toList()) {
      raw.execute('DROP TRIGGER IF EXISTS "${(r['name'] as String).replaceAll('"', '""')}"');
    }
  }

  /// Sustituye todos los datos por los de [source] (una copia ya abierta y puesta al día), fila a fila, sin `ATTACH`
  /// (en el navegador la base de la app está en otro hilo). [settings]: también los ajustes que viajan.
  Future<void> copyFrom(AppDatabase source, {bool settings = false}) async {
    final tables = [for (final t in db.allTables) t.actualTableName]..remove('prefs');
    await db.transaction(() async {
      for (final t in tables) {
        final mine = await _columns('main', t);
        final theirs = (await source.customSelect('PRAGMA table_info("$t")').get()).map((r) => r.read<String>('name')).toSet();
        final cols = mine.where(theirs.contains).toList();
        await db.customStatement('DELETE FROM "$t"');
        if (cols.isEmpty) continue;
        final list = cols.map((c) => '"$c"').join(', ');
        final rows = await source.customSelect('SELECT $list FROM "$t"').get();
        await _insertRows(db, t, cols, [for (final r in rows) r.data]);
      }
      if (settings) {
        for (final r in await source.customSelect('SELECT key, value FROM prefs').get()) {
          final k = r.read<String>('key');
          if (!isPortableSetting(k)) continue;
          await db.customStatement('INSERT OR REPLACE INTO prefs (key, value) VALUES (?, ?)', [k, r.read<String>('value')]);
        }
      }
    });
    db.notifyUpdates({for (final t in db.allTables) TableUpdate.onTable(t)});
  }

  /// Copia todos los datos (y los ajustes) de la app en [target], una base vacía con el esquema actual (en el
  /// navegador, para hacer el fichero de la copia).
  Future<void> copyInto(AppDatabase target) async {
    await target.transaction(() async {
      for (final t in [for (final t in db.allTables) t.actualTableName]) {
        await target.customStatement('DELETE FROM "$t"');
        final rows = await db.customSelect('SELECT * FROM "$t"').get();
        if (rows.isEmpty) continue;
        await _insertRows(target, t, rows.first.data.keys.toList(), [for (final r in rows) r.data]);
      }
    });
  }

  /// Inserta [rows] en [table] de 100 en 100 (en el navegador cada sentencia es un viaje a la base).
  static Future<void> _insertRows(AppDatabase into, String table, List<String> cols, List<Map<String, Object?>> rows) async {
    final list = cols.map((c) => '"$c"').join(', ');
    final one = '(${List.filled(cols.length, '?').join(', ')})';
    for (var i = 0; i < rows.length; i += 100) {
      final chunk = rows.sublist(i, i + 100 > rows.length ? rows.length : i + 100);
      await into.customStatement('INSERT INTO "$table" ($list) VALUES ${List.filled(chunk.length, one).join(', ')}',
          [for (final r in chunk) for (final c in cols) r[c]]);
    }
  }

  /// Sustituye todos los datos por los de la copia en [path]. [workDir]: carpeta temporal para ponerla al día.
  /// [settings]: recuperar también los ajustes que viajan con ella ([isPortableSetting]).
  Future<BackupInfo> restore(String path, Directory workDir, {bool settings = false}) async {
    final info = inspect(path, currentSchema: db.schemaVersion);
    // Copia aparte, puesta al día con las migraciones de esta versión.
    final work = File('${workDir.path}/restore-${DateTime.now().microsecondsSinceEpoch}.sqlite');
    await File(path).copy(work.path);
    // Fuera los disparadores que traiga la copia (los de sincronizar son de cada móvil y los de esta app siguen en la
    // base de la app): así nada escrito por otro se ejecuta al ponerla al día.
    final clean = openSqliteFile(work.path);
    try {
      dropTriggers(clean);
    } finally {
      clean.close();
    }
    final upgraded = AppDatabase(fileExecutor(work.path));
    await upgraded.customSelect('SELECT 1').get(); // abre y migra
    await upgraded.close();

    final tables = [for (final t in db.allTables) t.actualTableName]..remove('prefs');
    await db.customStatement('ATTACH DATABASE ? AS bk', [work.path]);
    try {
      await db.transaction(() async {
        for (final t in tables) {
          final mine = await _columns('main', t);
          final theirs = (await _columns('bk', t)).toSet();
          final cols = mine.where(theirs.contains).map((c) => '"$c"').join(', ');
          await db.customStatement('DELETE FROM main."$t"');
          if (cols.isNotEmpty) await db.customStatement('INSERT INTO main."$t" ($cols) SELECT $cols FROM bk."$t"');
        }
        if (settings) {
          for (final r in await db.customSelect('SELECT key, value FROM bk.prefs').get()) {
            final k = r.read<String>('key');
            if (!isPortableSetting(k)) continue;
            await db.customStatement('INSERT OR REPLACE INTO main.prefs (key, value) VALUES (?, ?)', [k, r.read<String>('value')]);
          }
        }
      });
    } finally {
      await db.customStatement('DETACH DATABASE bk');
      if (await work.exists()) await work.delete();
    }
    db.notifyUpdates({for (final t in db.allTables) TableUpdate.onTable(t)});
    return info;
  }

  Future<List<String>> _columns(String schema, String table) async =>
      (await db.customSelect('PRAGMA $schema.table_info("$table")').get()).map((r) => r.read<String>('name')).toList();
}
