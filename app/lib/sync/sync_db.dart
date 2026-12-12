import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:tupucash_core/tupucash_core.dart';

import '../data/backup.dart' show isPortableSetting;
import '../data/db.dart';

/// Ajustes que viajan entre tus dispositivos: los de [isPortableSetting] salvo la hucha abierta en cada uno.
bool isSyncedPref(String key) => isPortableSetting(key) && key != 'jar';

/// Campo extra de cada fila sincronizada: 1 si se borró del todo (no a la papelera) en algún dispositivo.
const purgedField = '_purged';

/// Una sentencia SQL con sus argumentos, para mandar muchas de una vez ([SyncDb.runAll]).
typedef Stmt = (String sql, List<Object?> args);

/// Una fila pendiente de subir.
typedef QueueEntry = ({int n, String table, String id, String? jar});

/// Lo que se apuntó la última vez que el servidor y este dispositivo estuvieron de acuerdo sobre una fila.
typedef Shadow = SyncRow;

/// La parte de la sincronización que vive en la base de datos de la app.
///
/// - `sync_queue`: filas cambiadas desde la última subida. La rellenan **triggers** de SQLite en cada tabla, así que
///   ningún cambio se escapa (venga de donde venga: la app, una importación, recuperar una copia…).
/// - `sync_shadow`: la última versión acordada con el servidor de cada fila (datos y reloj por campo). Comparando con
///   ella se sabe qué campos cambiaron aquí.
/// - `sync_flag.applying`: mientras se aplican cambios que bajan del servidor, los triggers no apuntan nada.
/// - `sync_meta`: cursores y otros datos de la sincronización.
///
/// La sesión (servidor, token) no está aquí sino en un fichero aparte, para que no viaje en las copias de seguridad.
class SyncDb {
  final AppDatabase db;
  SyncDb(this.db);

  static const prefs = 'prefs';

  List<String> get dataTables => [for (final t in db.allTables) if (t.actualTableName != prefs) t.actualTableName];

  final _columns = <String, Set<String>>{};

  Future<Set<String>> columnsOf(String table) async => _columns[table] ??=
      (await db.customSelect('PRAGMA table_info("$table")').get()).map((r) => r.read<String>('name')).toSet();

  Future<bool> installed() async =>
      (await db.customSelect("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'sync_queue'").get()).isNotEmpty;

  /// Crea las tablas y los triggers (si no estaban), todo de una vez (en el navegador cada escritura suelta va a disco).
  Future<void> install() => db.transaction(_install);

  Future<void> _install() async {
    await db.customStatement(
        'CREATE TABLE IF NOT EXISTS sync_queue (n INTEGER PRIMARY KEY AUTOINCREMENT, tbl TEXT NOT NULL, id TEXT NOT NULL, jar TEXT, UNIQUE (tbl, id))');
    await db.customStatement(
        'CREATE TABLE IF NOT EXISTS sync_shadow (tbl TEXT NOT NULL, id TEXT NOT NULL, data TEXT NOT NULL, clock TEXT NOT NULL, PRIMARY KEY (tbl, id)) WITHOUT ROWID');
    await db.customStatement('CREATE TABLE IF NOT EXISTS sync_meta (key TEXT PRIMARY KEY, value TEXT NOT NULL)');
    await db.customStatement(
        'CREATE TABLE IF NOT EXISTS sync_flag (one INTEGER PRIMARY KEY CHECK (one = 1), applying INTEGER NOT NULL DEFAULT 0)');
    await db.customStatement('INSERT OR IGNORE INTO sync_flag (one, applying) VALUES (1, 0)');
    await db.customStatement('UPDATE sync_flag SET applying = 0');
    // Disparadores de antes (v1, con «INSERT OR REPLACE»): dentro de un «upsert» de la app SQLite les quita el
    // «OR REPLACE», y cambiar dos veces lo mismo antes de sincronizar fallaba (UNIQUE en sync_queue). Se rehacen.
    if (await meta(_triggersKey) != '$triggersVersion') {
      final old = await db.customSelect("SELECT name FROM sqlite_master WHERE type = 'trigger' AND name LIKE 'sync\\_%' ESCAPE '\\'").get();
      for (final r in old) {
        await db.customStatement('DROP TRIGGER IF EXISTS "${r.read<String>('name')}"');
      }
    }
    const when = 'WHEN (SELECT applying FROM sync_flag) = 0';
    for (final t in [...dataTables, prefs]) {
      String jar(String row) => t == prefs ? 'NULL' : (t == 'jars' ? '$row.id' : '$row.jar_id');
      String key(String row) => t == prefs ? '$row.key' : '$row.id';
      for (final (op, suffix, row) in [('INSERT', 'ai', 'NEW'), ('UPDATE', 'au', 'NEW'), ('DELETE', 'ad', 'OLD')]) {
        await db.customStatement('CREATE TRIGGER IF NOT EXISTS sync_${t}_$suffix AFTER $op ON "$t" $when BEGIN '
            "INSERT INTO sync_queue (tbl, id, jar) VALUES ('$t', ${key(row)}, ${jar(row)}) "
            'ON CONFLICT(tbl, id) DO UPDATE SET jar = excluded.jar; END');
      }
    }
    await _installAuthor();
    await setMeta(_triggersKey, '$triggersVersion');
  }

  /// Versión de los disparadores: al cambiarlos, súbela para que [install] rehaga los que ya había.
  static const triggersVersion = 2;
  static const _triggersKey = 'triggers';

  /// Autoría de los movimientos: al apuntar o cambiar uno aquí (no lo que baja del servidor), quién lo hizo, con el
  /// usuario del servidor guardado en `sync_meta.author`.
  Future<void> _installAuthor() async {
    const author = "(SELECT value FROM sync_meta WHERE key = 'author')";
    const when = 'WHEN (SELECT applying FROM sync_flag) = 0 AND $author IS NOT NULL';
    await db.customStatement('CREATE TRIGGER IF NOT EXISTS sync_transactions_author_ai AFTER INSERT ON transactions $when BEGIN '
        "UPDATE transactions SET created_by = CASE WHEN NEW.created_by = 'local' THEN $author ELSE NEW.created_by END, "
        'updated_by = $author WHERE id = NEW.id; END');
    await db.customStatement('CREATE TRIGGER IF NOT EXISTS sync_transactions_author_au AFTER UPDATE ON transactions '
        '$when AND NEW.updated_by IS NOT $author BEGIN UPDATE transactions SET updated_by = $author WHERE id = NEW.id; END');
  }

  /// Quita todo rastro de la sincronización (los datos de la app se quedan).
  Future<void> uninstall() async {
    final triggers = await db.customSelect("SELECT name FROM sqlite_master WHERE type = 'trigger' AND name LIKE 'sync\\_%' ESCAPE '\\'").get();
    for (final r in triggers) {
      await db.customStatement('DROP TRIGGER IF EXISTS "${r.read<String>('name')}"');
    }
    for (final t in ['sync_queue', 'sync_shadow', 'sync_meta', 'sync_flag']) {
      await db.customStatement('DROP TABLE IF EXISTS $t');
    }
  }

  /// Apunta para subir todo lo que hay (primera conexión, o al combinar con lo del servidor).
  Future<void> enqueueAll() async {
    for (final t in dataTables) {
      await db.customStatement(
          "INSERT OR REPLACE INTO sync_queue (tbl, id, jar) SELECT '$t', id, ${t == 'jars' ? 'id' : 'jar_id'} FROM \"$t\"");
    }
    await db.customStatement("INSERT OR REPLACE INTO sync_queue (tbl, id, jar) SELECT 'prefs', key, NULL FROM prefs");
  }

  /// Apunta para subir todo lo de una hucha (al cifrarla o al dejar de cifrarla).
  Future<void> enqueueJar(String jarId) async {
    for (final t in dataTables) {
      final col = t == 'jars' ? 'id' : 'jar_id';
      await db.customStatement("INSERT OR REPLACE INTO sync_queue (tbl, id, jar) SELECT '$t', id, $col FROM \"$t\" WHERE $col = ?", [jarId]);
    }
  }

  /// Huchas con algo en la cola.
  Future<Set<String>> queuedJars() async => {
        for (final r in await db.customSelect('SELECT DISTINCT jar FROM sync_queue WHERE jar IS NOT NULL').get()) r.read<String>('jar'),
      };

  /// Apunta también lo que solo está en la copia acordada (p. ej. filas borradas aquí del todo), para volver a subirlo.
  Future<void> enqueueShadows() => db.customStatement('''
      INSERT OR IGNORE INTO sync_queue (tbl, id, jar)
      SELECT tbl, id, CASE WHEN tbl = 'prefs' THEN NULL WHEN tbl = 'jars' THEN id ELSE json_extract(data, '\$.jar_id') END
      FROM sync_shadow''');

  Future<int> pendingCount() async {
    if (!await installed()) return 0;
    return (await db.customSelect('SELECT COUNT(*) AS n FROM sync_queue').getSingle()).read<int>('n');
  }

  Future<String?> meta(String key) async =>
      (await db.customSelect('SELECT value FROM sync_meta WHERE key = ?', variables: [Variable(key)]).getSingleOrNull())?.read<String>('value');

  Future<void> setMeta(String key, String value) =>
      db.customStatement('INSERT OR REPLACE INTO sync_meta (key, value) VALUES (?, ?)', [key, value]);

  /// [offset]: las primeras que se saltan (se quedan en la cola esperando, p. ej. de una hucha cifrada que aquí aún no
  /// se puede abrir).
  Future<List<QueueEntry>> queue(int limit, {int offset = 0}) async => [
        for (final r in await db.customSelect(
            "SELECT n, tbl, id, jar FROM sync_queue ORDER BY (tbl = 'jars') DESC, n LIMIT ? OFFSET ?",
            variables: [Variable(limit), Variable(offset)]).get())
          (n: r.read<int>('n'), table: r.read<String>('tbl'), id: r.read<String>('id'), jar: r.readNullable<String>('jar')),
      ];

  Stmt dequeueStmt(String table, String id, int upTo) => ('DELETE FROM sync_queue WHERE tbl = ? AND id = ? AND n <= ?', [table, id, upTo]);

  Future<void> dequeue(String table, String id, int upTo) => _run(dequeueStmt(table, id, upTo));

  Future<void> _run(Stmt st) => db.customStatement(st.$1, st.$2);

  /// Muchas sentencias en una sola ida a la base de datos (mucho más rápido que una a una).
  Future<void> runAll(List<Stmt> stmts) async {
    if (stmts.isEmpty) return;
    await db.batch((b) {
      for (final (sql, args) in stmts) {
        b.customStatement(sql, args);
      }
    });
  }

  Future<Set<String>> pendingIds(String table, List<String> ids) async {
    final out = <String>{};
    for (final chunk in _chunks(ids)) {
      final rows = await db.customSelect('SELECT id FROM sync_queue WHERE tbl = ? AND id IN (${_q(chunk.length)})',
          variables: [Variable(table), for (final i in chunk) Variable(i)]).get();
      out.addAll(rows.map((r) => r.read<String>('id')));
    }
    return out;
  }

  /// Filas actuales de la app (sin la columna `clock`, que es solo local, y con [purgedField] = 0).
  Future<Map<String, Map<String, Object?>>> localRows(String table, List<String> ids) async {
    final out = <String, Map<String, Object?>>{};
    for (final chunk in _chunks(ids)) {
      final sql = table == prefs
          ? 'SELECT key AS id, value FROM prefs WHERE key IN (${_q(chunk.length)})'
          : 'SELECT * FROM "$table" WHERE id IN (${_q(chunk.length)})';
      for (final r in await db.customSelect(sql, variables: [for (final i in chunk) Variable(i)]).get()) {
        final d = Map<String, Object?>.of(r.data)..remove('clock');
        if (table == prefs) d.remove('id');
        d[purgedField] = 0;
        out[r.read<String>('id')] = d;
      }
    }
    return out;
  }

  Future<Map<String, Shadow>> shadows(String table, List<String> ids) async {
    final out = <String, Shadow>{};
    for (final chunk in _chunks(ids)) {
      for (final r in await db.customSelect('SELECT id, data, clock FROM sync_shadow WHERE tbl = ? AND id IN (${_q(chunk.length)})',
          variables: [Variable(table), for (final i in chunk) Variable(i)]).get()) {
        final data = (jsonDecode(r.read<String>('data')) as Map).cast<String, Object?>();
        out[r.read<String>('id')] = SyncRow(data, unpackClock(r.read<String>('clock'), data.keys));
      }
    }
    return out;
  }

  Stmt shadowStmt(String table, String id, Shadow s) =>
      ('INSERT OR REPLACE INTO sync_shadow (tbl, id, data, clock) VALUES (?, ?, ?, ?)', [table, id, jsonEncode(s.data), packClock(s.clock)]);

  Future<void> putShadow(String table, String id, Shadow s) => _run(shadowStmt(table, id, s));

  /// La sentencia que deja en la app la versión resultante de una fila (o la borra si quedó purgada); null si no
  /// cambia nada.
  Future<Stmt?> localWriteStmt(String table, String id, Map<String, Object?> data, Map<String, Object?>? current) async {
    if (data[purgedField] == 1) {
      if (current == null) return null;
      return (table == prefs ? 'DELETE FROM prefs WHERE key = ?' : 'DELETE FROM "$table" WHERE id = ?', [id]);
    }
    if (table == prefs) {
      final v = data['value'];
      if (v is! String || (current != null && current['value'] == v)) return null;
      return ('INSERT OR REPLACE INTO prefs (key, value) VALUES (?, ?)', [id, v]);
    }
    final cols = await columnsOf(table);
    final keys = [for (final k in data.keys) if (cols.contains(k) && k != 'clock') k];
    if (!keys.contains('id')) keys.add('id');
    final values = {...data, 'id': id};
    if (current != null && keys.every((k) => current[k] == values[k])) return null;
    final names = keys.map((k) => '"$k"').join(', ');
    final updates = [for (final k in keys) if (k != 'id') '"$k" = excluded."$k"'].join(', ');
    return (
      'INSERT INTO "$table" ($names) VALUES (${_q(keys.length)}) ON CONFLICT(id) DO ${updates.isEmpty ? 'NOTHING' : 'UPDATE SET $updates'}',
      [for (final k in keys) values[k]],
    );
  }

  /// Escribe en la app la versión resultante de una fila. Devuelve si cambió algo.
  Future<bool> writeLocal(String table, String id, Map<String, Object?> data, Map<String, Object?>? current) async {
    final st = await localWriteStmt(table, id, data, current);
    if (st == null) return false;
    await _run(st);
    return true;
  }

  /// Ejecuta [f] sin que los triggers apunten nada (lo que baja del servidor no se vuelve a subir).
  Future<T> applying<T>(Future<T> Function() f) => db.transaction(() async {
        await db.customStatement('UPDATE sync_flag SET applying = 1');
        try {
          return await f();
        } finally {
          await db.customStatement('UPDATE sync_flag SET applying = 0');
        }
      });

  /// Huchas que ya se han sincronizado alguna vez (tienen copia acordada).
  Future<Set<String>> syncedJarIds() async =>
      {for (final r in await db.customSelect("SELECT id FROM sync_shadow WHERE tbl = 'jars'").get()) r.read<String>('id')};

  /// Quita de este dispositivo una hucha entera (cuando te sacan de ella o deja de existir en el servidor): sus filas,
  /// sus copias acordadas y lo pendiente de subir. Sin apuntar nada para subir.
  Future<void> purgeJar(String jarId) => applying(() async {
        for (final t in dataTables) {
          final col = t == 'jars' ? 'id' : 'jar_id';
          if (!(await columnsOf(t)).contains(col)) continue;
          await db.customStatement('DELETE FROM sync_shadow WHERE tbl = ? AND id IN (SELECT id FROM "$t" WHERE "$col" = ?)', [t, jarId]);
          await db.customStatement("DELETE FROM sync_shadow WHERE tbl = ? AND json_extract(data, '\$.$col') = ?", [t, jarId]);
          await db.customUpdate('DELETE FROM "$t" WHERE "$col" = ?', variables: [Variable(jarId)], updateKind: UpdateKind.delete);
        }
        await db.customStatement('DELETE FROM sync_queue WHERE jar = ?', [jarId]);
      });

  /// Tras «usar solo lo del servidor»: borra lo local que el servidor no tiene. Devuelve cuántas filas.
  Future<int> dropUnsynced() => applying(() async {
        var n = 0;
        for (final t in dataTables) {
          n += await db.customUpdate('DELETE FROM "$t" WHERE id NOT IN (SELECT id FROM sync_shadow WHERE tbl = ?)',
              variables: [Variable(t)], updateKind: UpdateKind.delete);
        }
        await db.customStatement('DELETE FROM sync_queue');
        return n;
      });

  void notifyAll() => db.notifyUpdates({for (final t in db.allTables) TableUpdate.onTable(t)});

  void notify(Set<String> tables) =>
      db.notifyUpdates({for (final t in db.allTables) if (tables.contains(t.actualTableName)) TableUpdate.onTable(t)});

  static String _q(int n) => List.filled(n, '?').join(', ');

  static Iterable<List<String>> _chunks(List<String> ids, [int size = 500]) sync* {
    for (var i = 0; i < ids.length; i += size) {
      yield ids.sublist(i, i + size > ids.length ? ids.length : i + size);
    }
  }
}
