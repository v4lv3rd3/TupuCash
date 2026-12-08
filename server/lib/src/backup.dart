import 'dart:async';
import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

import 'auth.dart' show newId;
import 'settings.dart';
import 'store.dart';
import 'tls.dart' show restrictDir;

/// Copias diarias de la base en `<data>/backups`, guardando las [keep] más recientes. Con [settings], cuántas y a qué
/// hora se toman de los ajustes (cambiables desde el panel).
class Backups {
  final Store store;
  final String dir;
  final int _keep;
  final ServerSettings? settings;
  Timer? _timer;
  Backups(this.store, this.dir, {int keep = 14, this.settings}) : _keep = keep;

  int get keep => settings?.backupKeep ?? _keep;
  int get hour => settings?.backupHour ?? 3;

  static final _name = RegExp(r'^tupucash-(\d{8}-\d{6})\.sqlite$');

  List<File> list() {
    final d = Directory(dir);
    if (!d.existsSync()) return [];
    return d.listSync().whereType<File>().where((f) => _name.hasMatch(f.uri.pathSegments.last)).toList()
      ..sort((a, b) => a.path.compareTo(b.path));
  }

  /// Hace una copia ahora y borra las que sobran. Devuelve la ruta.
  String run() {
    Directory(dir).createSync(recursive: true);
    restrictDir(dir);
    final n = DateTime.now();
    String two(int x) => x.toString().padLeft(2, '0');
    final stamp = '${n.year}${two(n.month)}${two(n.day)}-${two(n.hour)}${two(n.minute)}${two(n.second)}';
    final path = '$dir/tupucash-$stamp.sqlite';
    store.backupTo(path);
    prune();
    return path;
  }

  /// Borra las copias automáticas que sobran según [keep] (al hacer una y al bajar el número desde el panel).
  int prune() {
    final all = list();
    final extra = all.take((all.length - keep).clamp(0, all.length)).toList();
    for (final f in extra) {
      f.deleteSync();
    }
    return extra.length;
  }

  /// Vuelve a programar la copia diaria (al cambiar la hora desde el panel). Sin programación previa no hace nada.
  void reschedule() {
    if (_timer != null) _next();
  }

  /// Copia al arrancar si la última tiene más de un día, y luego cada día a la hora de los ajustes.
  void schedule() {
    final last = list().lastOrNull;
    if (last == null || DateTime.now().difference(last.lastModifiedSync()) > const Duration(hours: 23)) _safeRun();
    _next();
  }

  /// Programa la siguiente copia (a la hora de los ajustes; se recalcula tras cada una, por si la han cambiado).
  void _next() {
    _timer?.cancel();
    final now = DateTime.now();
    var at = DateTime(now.year, now.month, now.day, hour);
    if (!at.isAfter(now)) at = at.add(const Duration(days: 1));
    _timer = Timer(at.difference(now), () {
      _safeRun();
      _next();
    });
  }

  /// Todas las copias de la carpeta (automáticas, «antes de recuperar» y subidas), de la más nueva a la más antigua.
  List<({String name, int size, DateTime at, String kind})> all() {
    final d = Directory(dir);
    if (!d.existsSync()) return [];
    final files = d.listSync().whereType<File>().where((f) => f.path.endsWith('.sqlite')).toList()
      ..sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
    return [
      for (final f in files)
        () {
          final n = f.uri.pathSegments.last;
          return (
            name: n,
            size: f.lengthSync(),
            at: f.lastModifiedSync(),
            kind: _name.hasMatch(n) ? 'auto' : n.startsWith('antes-de-recuperar-') ? 'before_restore' : 'upload',
          );
        }(),
    ];
  }

  /// Ruta de una copia por su nombre (sin salir de la carpeta), o null.
  String? pathOf(String name) {
    if (!RegExp(r'^[\w.-]+\.sqlite$').hasMatch(name) || name.contains('..')) return null;
    final f = File('$dir/$name');
    return f.existsSync() ? f.path : null;
  }

  void _safeRun() {
    try {
      final p = run();
      stdout.writeln('Copia de seguridad: $p');
    } catch (e) {
      stderr.writeln('No se pudo hacer la copia de seguridad: $e');
    }
  }

  void cancel() => _timer?.cancel();
}

/// Comprueba que [path] es una copia válida del servidor ([FormatException] si no).
void checkBackupFile(String path) {
  try {
    final check = sqlite3.open(path, mode: OpenMode.readOnly);
    try {
      check.execute('PRAGMA trusted_schema = OFF');
      final tables = check.select("SELECT name FROM sqlite_master WHERE type = 'table'").map((r) => r['name']).toSet();
      if (!tables.containsAll({'users', 'devices', 'rows', 'meta'})) throw const FormatException('No es una copia del servidor de TupuCash');
      // Una copia de verdad solo tiene tablas e índices: vistas o disparadores serían código ajeno que se ejecutaría
      // al leerla.
      final odd = check.select("SELECT COUNT(*) AS n FROM sqlite_master WHERE type NOT IN ('table', 'index')").first['n'] as int;
      if (odd > 0) throw const FormatException('La copia trae vistas o disparadores que una copia del servidor no tiene');
      final v = check.select('PRAGMA user_version').first.values.first as int;
      if (v > Store.schemaVersion) throw const FormatException('La copia es de un servidor más nuevo: actualiza antes');
      final ok = check.select('PRAGMA integrity_check').first.values.first;
      if (ok != 'ok') throw FormatException('La copia está dañada: $ok');
    } finally {
      check.close();
    }
  } on SqliteException {
    throw const FormatException('No es una copia del servidor de TupuCash (no se ha tocado nada)');
  }
}

/// Recupera una copia **en caliente** (desde el panel): guarda antes lo de ahora, pone la copia al día con el esquema
/// en un fichero aparte y la vuelca en la base abierta. Devuelve el nombre de la copia de lo anterior.
String restoreOnline(Store store, String backupDir, String backupPath) {
  checkBackupFile(backupPath);
  Directory(backupDir).createSync(recursive: true);
  final n = DateTime.now();
  String two(int x) => x.toString().padLeft(2, '0');
  final before = 'antes-de-recuperar-${n.year}${two(n.month)}${two(n.day)}-${two(n.hour)}${two(n.minute)}${two(n.second)}.sqlite';
  store.backupTo('$backupDir/$before');
  final tmp = '$backupDir/.recuperando-${newId()}.sqlite';
  File(backupPath).copySync(tmp);
  try {
    Store.open(tmp).close(); // la pone al día con el esquema de este servidor
    store.restoreFrom(tmp);
  } finally {
    for (final s in ['', '-wal', '-shm']) {
      final f = File('$tmp$s');
      if (f.existsSync()) f.deleteSync();
    }
  }
  return before;
}

/// Recupera una copia del servidor (con el servidor **parado**): comprueba que es una copia válida, guarda antes lo que
/// hay ahora en `backups/antes-de-recuperar-….sqlite`, quita los ficheros de escrituras pendientes (`-wal`, `-shm`: si
/// se quedaran tras un corte, SQLite los aplicaría encima de la copia) y la pone en su sitio. Devuelve la copia de lo
/// anterior (o null si no había nada).
String? restoreBackup(String dataDir, String backupPath) {
  final src = File(backupPath);
  if (!src.existsSync()) throw ArgumentError('No existe $backupPath');
  checkBackupFile(backupPath);
  final db = '$dataDir/tupucash.sqlite';
  String? before;
  if (File(db).existsSync()) {
    // Abrirla aplica lo pendiente del -wal, así lo guardado como «antes» está completo.
    final current = Store.open(db);
    try {
      final n = DateTime.now();
      String two(int x) => x.toString().padLeft(2, '0');
      before = '$dataDir/backups/antes-de-recuperar-${n.year}${two(n.month)}${two(n.day)}-${two(n.hour)}${two(n.minute)}${two(n.second)}.sqlite';
      Directory('$dataDir/backups').createSync(recursive: true);
      current.backupTo(before);
    } finally {
      current.close();
    }
  }
  for (final suffix in ['-wal', '-shm']) {
    final f = File('$db$suffix');
    if (f.existsSync()) f.deleteSync();
  }
  src.copySync('$db.tmp');
  File('$db.tmp').renameSync(db);
  // Época nueva: los dispositivos verán que el servidor volvió atrás y le subirán lo que tengan más reciente.
  final restored = Store.open(db);
  try {
    restored.db.execute("INSERT OR REPLACE INTO meta (key, value) VALUES ('epoch', ?)", [newId()]);
  } finally {
    restored.close();
  }
  return before;
}
