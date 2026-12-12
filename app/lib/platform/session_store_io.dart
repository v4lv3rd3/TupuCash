import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'session_store.dart';

/// Fichero `sync_session.json` en la carpeta privada de la app (la que lee también la sincronización en segundo plano).
class FileSessionStore implements SessionStore {
  final Future<File> Function() file;
  FileSessionStore([Future<File> Function()? file])
      : file = file ?? (() async => File('${(await getApplicationSupportDirectory()).path}/sync_session.json'));

  @override
  Future<String?> read() async {
    final f = await file();
    return await f.exists() ? f.readAsString() : null;
  }

  @override
  Future<void> write(String value) async {
    final f = await file();
    await f.parent.create(recursive: true);
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(value, flush: true);
    await tmp.rename(f.path);
  }

  @override
  Future<void> delete() async {
    final f = await file();
    if (await f.exists()) await f.delete();
  }
}

SessionStore platformSessionStore() => FileSessionStore();

/// Las claves del cifrado de extremo a extremo de este móvil (`e2e_keys.json`, en la carpeta privada de la app; la lee
/// también la sincronización en segundo plano).
SessionStore platformE2eStore() =>
    FileSessionStore(() async => File('${(await getApplicationSupportDirectory()).path}/e2e_keys.json'));

/// En el móvil no hay «ordenador compartido».
bool get sharedComputer => false;
set sharedComputer(bool v) {}
