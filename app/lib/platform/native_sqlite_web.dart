import 'package:drift/drift.dart';
import 'package:sqlite3/common.dart';

CommonDatabase openSqliteFile(String path, {bool readOnly = false}) => throw UnsupportedError('Sin ficheros SQLite en el navegador');

QueryExecutor fileExecutor(String path) => throw UnsupportedError('Sin ficheros SQLite en el navegador');
