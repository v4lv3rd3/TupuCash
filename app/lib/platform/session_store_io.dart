import 'dart:io';
import 'dart:math';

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

  /// Escrituras en curso por fichero: van una tras otra y en el orden en que se pidieron (la última gana).
  static final _queue = <String, Future<void>>{};
  static var _seq = 0;
  static final _tag = Random.secure().nextInt(1 << 32).toRadixString(36);

  @override
  Future<void> write(String value) async {
    final f = await file();
    final prev = _queue[f.path] ?? Future<void>.value();
    final next = prev.catchError((Object _) {}).then((_) => _write(f, value));
    _queue[f.path] = next;
    try {
      await next;
    } finally {
      if (identical(_queue[f.path], next)) _queue.remove(f.path);
    }
  }

  /// Se escribe en un temporal propio y se cambia de nombre (sin dejar el fichero a medias). El temporal lleva un
  /// nombre único: con uno fijo, dos escrituras a la vez (la app y la sincronización en segundo plano, que es otro
  /// entorno) se pisaban y el segundo cambio de nombre fallaba con PathNotFoundException.
  static Future<void> _write(File f, String value) async {
    await f.parent.create(recursive: true);
    final tmp = File('${f.path}.$pid-$_tag-${_seq++}.tmp');
    try {
      await tmp.writeAsString(value, flush: true);
      await tmp.rename(f.path);
    } catch (_) {
      if (await tmp.exists()) await tmp.delete().catchError((Object _) => tmp);
      rethrow;
    }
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
