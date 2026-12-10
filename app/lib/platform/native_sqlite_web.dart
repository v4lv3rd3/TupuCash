
import 'package:drift/drift.dart';
import 'package:sqlite3/wasm.dart';
import 'package:typed_data/typed_buffers.dart';

CommonDatabase openSqliteFile(String path, {bool readOnly = false}) => throw UnsupportedError('Sin ficheros SQLite en el navegador');

QueryExecutor fileExecutor(String path) => throw UnsupportedError('Sin ficheros SQLite en el navegador');

/// Abre (solo lectura) una base SQLite que llega en [bytes] (copia de otra app), en memoria con SQLite en WebAssembly.
Future<(CommonDatabase, Future<void> Function())> openSqliteBytes(Uint8List bytes, {String? tempPath}) async {
  final sqlite = await WasmSqlite3.loadFromUrl(Uri.parse('sqlite3.wasm'));
  final fs = InMemoryFileSystem(name: 'ajena-${DateTime.now().microsecondsSinceEpoch}');
  sqlite.registerVirtualFileSystem(fs, makeDefault: true);
  fs.fileData['/ajena.sqlite'] = Uint8Buffer()..addAll(bytes);
  final db = sqlite.open('/ajena.sqlite', mode: OpenMode.readOnly);
  return (db, () async => db.close());
}
