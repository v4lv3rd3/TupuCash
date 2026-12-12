import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:tupucash_core/tupucash_core.dart';
import 'package:web/web.dart' as web;

/// En el navegador, en un «worker» (`kdf_worker.js`): la pantalla sigue respondiendo mientras tarda. Si no se puede
/// (navegador raro, pruebas), aquí mismo.
Future<Uint8List> masterKey(String password, Uint8List salt, int memoryKiB, int iterations, int lanes) async {
  try {
    final w = web.Worker('kdf_worker.js'.toJS);
    final done = Completer<Uint8List>();
    w.onmessage = (web.MessageEvent e) {
      final d = (e.data.dartify() as Map?)?.cast<String, Object?>() ?? const {};
      final k = d['key'];
      k is String ? done.complete(base64.decode(k)) : done.completeError(StateError('${d['error']}'));
    }.toJS;
    w.onerror = (web.Event _) {
      if (!done.isCompleted) done.completeError(StateError('worker'));
    }.toJS;
    w.postMessage({'pw': password, 'salt': base64.encode(salt), 'm': memoryKiB, 't': iterations, 'p': lanes}.jsify());
    try {
      return await done.future;
    } finally {
      w.terminate();
    }
  } catch (_) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
    return E2e.masterKey(password, salt, memoryKiB: memoryKiB, iterations: iterations, lanes: lanes);
  }
}
