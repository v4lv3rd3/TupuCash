// El «worker» de la clave maestra para el cliente web: Argon2id tarda varios segundos en el navegador y, en el hilo de
// la interfaz, la pantalla se quedaría parada. Lo compila `server/tool/build_client_web.sh` a `kdf_worker.js`.
// Recibe {pw, salt (base64), m, t, p} y devuelve la clave en base64 (o {error}).
import 'dart:convert';
import 'dart:js_interop';

import 'package:tupucash_core/tupucash_core.dart';
import 'package:web/web.dart' as web;

void main() {
  final scope = globalContext as web.DedicatedWorkerGlobalScope;
  scope.onmessage = (web.MessageEvent e) {
    try {
      final d = (e.data.dartify() as Map).cast<String, Object?>();
      final key = E2e.masterKey(d['pw'] as String, base64.decode(d['salt'] as String),
          memoryKiB: (d['m'] as num).toInt(), iterations: (d['t'] as num).toInt(), lanes: (d['p'] as num).toInt());
      scope.postMessage({'key': base64.encode(key)}.jsify());
    } catch (err) {
      scope.postMessage({'error': '$err'}.jsify());
    }
  }.toJS;
}
