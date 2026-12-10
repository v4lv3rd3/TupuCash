import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import '../data/backup.dart';
import '../data/db.dart';

/// La copia (.tupucash) de toda la base.
Future<Uint8List> backupBytes(AppDatabase db) async {
  final f = await Backup(db).exportTo(await getTemporaryDirectory());
  try {
    return await f.readAsBytes();
  } finally {
    if (await f.exists()) await f.delete();
  }
}

Future<File> _tmp(Uint8List bytes) async {
  final f = File('${(await getTemporaryDirectory()).path}/elegida-${DateTime.now().microsecondsSinceEpoch}.${Backup.extension}');
  await f.writeAsBytes(bytes, flush: true);
  return f;
}

/// Comprueba que [bytes] son una copia que esta versión puede leer ([BackupException] si no).
Future<BackupInfo> inspectBackupBytes(Uint8List bytes, {required int currentSchema}) async {
  final f = await _tmp(bytes);
  try {
    return Backup.inspect(f.path, currentSchema: currentSchema);
  } finally {
    if (await f.exists()) await f.delete();
  }
}

/// Sustituye los datos por los de la copia [bytes].
Future<BackupInfo> restoreBackupBytes(AppDatabase db, Uint8List bytes, {bool settings = false}) async {
  final f = await _tmp(bytes);
  try {
    return await Backup(db).restore(f.path, await getTemporaryDirectory(), settings: settings);
  } finally {
    if (await f.exists()) await f.delete();
  }
}
