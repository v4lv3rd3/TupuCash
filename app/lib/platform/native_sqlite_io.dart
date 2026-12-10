import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/common.dart' show CommonDatabase;
import 'package:sqlite3/sqlite3.dart';

/// Abre un fichero SQLite (solo lectura si [readOnly]).
CommonDatabase openSqliteFile(String path, {bool readOnly = false}) =>
    sqlite3.open(path, mode: readOnly ? OpenMode.readOnly : OpenMode.readWriteCreate);

/// Una base de drift sobre un fichero (para poner al día una copia antes de recuperarla).
QueryExecutor fileExecutor(String path) => NativeDatabase(File(path));

/// Abre (solo lectura) una base SQLite que llega en [bytes] (copia de otra app): se deja en un fichero temporal (en
/// [tempPath] o la carpeta temporal) que se borra al cerrarla con la función devuelta.
Future<(CommonDatabase, Future<void> Function())> openSqliteBytes(Uint8List bytes, {String? tempPath}) async {
  final dir = tempPath ?? (await getTemporaryDirectory()).path;
  final f = File('$dir/ajena-${DateTime.now().microsecondsSinceEpoch}.sqlite');
  await f.writeAsBytes(bytes, flush: true);
  final CommonDatabase db;
  try {
    db = openSqliteFile(f.path, readOnly: true);
  } catch (_) {
    if (await f.exists()) await f.delete();
    rethrow;
  }
  return (
    db,
    () async {
      db.close();
      if (await f.exists()) await f.delete();
    }
  );
}
