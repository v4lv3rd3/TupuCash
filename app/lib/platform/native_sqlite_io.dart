import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:sqlite3/common.dart' show CommonDatabase;
import 'package:sqlite3/sqlite3.dart';

/// Abre un fichero SQLite (solo lectura si [readOnly]).
CommonDatabase openSqliteFile(String path, {bool readOnly = false}) =>
    sqlite3.open(path, mode: readOnly ? OpenMode.readOnly : OpenMode.readWriteCreate);

/// Una base de drift sobre un fichero (para poner al día una copia antes de recuperarla).
QueryExecutor fileExecutor(String path) => NativeDatabase(File(path));
