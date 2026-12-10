import 'dart:typed_data';

import 'package:drift/wasm.dart';
import 'package:sqlite3/wasm.dart';
import 'package:typed_data/typed_buffers.dart';

import '../data/backup.dart';
import '../data/db.dart';

/// SQLite en WebAssembly con un sistema de ficheros en memoria (las copias no tocan el almacenamiento del navegador).
Future<(WasmSqlite3, InMemoryFileSystem)> _sqlite() async {
  final sqlite = await WasmSqlite3.loadFromUrl(Uri.parse('sqlite3.wasm'));
  final fs = InMemoryFileSystem(name: 'copias-${DateTime.now().microsecondsSinceEpoch}');
  sqlite.registerVirtualFileSystem(fs, makeDefault: true);
  return (sqlite, fs);
}

Uint8List _bytesOf(InMemoryFileSystem fs, String path) {
  final b = fs.fileData[path];
  if (b == null) throw const BackupException('invalid');
  return Uint8List.fromList(b);
}

/// La copia (.tupucash): una base nueva con el esquema actual y todos los datos y ajustes de la app.
Future<Uint8List> backupBytes(AppDatabase db) async {
  final (sqlite, fs) = await _sqlite();
  const path = '/copia.tupucash';
  final copy = AppDatabase(WasmDatabase(sqlite3: sqlite, path: path));
  try {
    await copy.customSelect('SELECT 1').get(); // crea el esquema
    await Backup(db).copyInto(copy);
  } finally {
    await copy.close();
  }
  return _bytesOf(fs, path);
}

Future<(WasmSqlite3, InMemoryFileSystem, String)> _load(Uint8List bytes) async {
  final (sqlite, fs) = await _sqlite();
  const path = '/elegida.tupucash';
  fs.fileData[path] = Uint8Buffer()..addAll(bytes);
  return (sqlite, fs, path);
}

/// Comprueba que [bytes] son una copia que esta versión puede leer ([BackupException] si no).
Future<BackupInfo> inspectBackupBytes(Uint8List bytes, {required int currentSchema}) async {
  final (sqlite, _, path) = await _load(bytes);
  final CommonDatabase raw;
  try {
    raw = sqlite.open(path, mode: OpenMode.readOnly);
  } catch (_) {
    throw const BackupException('invalid');
  }
  try {
    return Backup.inspectDb(raw, currentSchema: currentSchema);
  } finally {
    raw.close();
  }
}

/// Sustituye los datos por los de la copia [bytes]: se pone al día en memoria (sin sus disparadores) y se copia fila a
/// fila en la base de la app.
Future<BackupInfo> restoreBackupBytes(AppDatabase db, Uint8List bytes, {bool settings = false}) async {
  final (sqlite, _, path) = await _load(bytes);
  final raw = sqlite.open(path);
  final BackupInfo info;
  try {
    info = Backup.inspectDb(raw, currentSchema: db.schemaVersion);
    Backup.dropTriggers(raw);
  } catch (e) {
    raw.close();
    if (e is BackupException) rethrow;
    throw const BackupException('invalid');
  }
  raw.close();
  final source = AppDatabase(WasmDatabase(sqlite3: sqlite, path: path));
  try {
    await source.customSelect('SELECT 1').get(); // la pone al día (migraciones)
    await Backup(db).copyFrom(source, settings: settings);
  } finally {
    await source.close();
  }
  return info;
}
