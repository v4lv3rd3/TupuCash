import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:shelf/shelf.dart';

import 'api.dart' show ApiError;
import 'auth.dart';

/// Topes de lo que se acepta en un cuerpo: crudo (lo que llega por la red) y, si viene comprimido, ya descomprimido.
class BodyLimit {
  final int raw, decoded;
  const BodyLimit(this.raw, this.decoded);

  /// Sin sesión (entrar, darse de alta): pequeño; no hace falta más para un usuario y una contraseña.
  static const public = BodyLimit(64 * 1024, 64 * 1024);

  /// Con sesión, peticiones normales.
  static const normal = BodyLimit(1024 * 1024, 4 * 1024 * 1024);

  /// Subir cambios (hasta [Api.maxBatch] filas) o un registro de la app.
  static const sync = BodyLimit(8 * 1024 * 1024, 32 * 1024 * 1024);
}

/// Lee el cuerpo sin pasarse de [limit]. Si viene en gzip, se descomprime **a trozos y con tope**: una «bomba» (pocos
/// KB que se convierten en GB) se corta en cuanto pasa del tope, sin llegar a ocupar la memoria.
Future<Uint8List> readBody(Request q, BodyLimit limit) async {
  final len = q.contentLength;
  if (len != null && len > limit.raw) throw const ApiError(413, 'too_large');
  final enc = (q.headers['content-encoding'] ?? '').trim().toLowerCase();
  if (enc.isNotEmpty && enc != 'identity' && enc != 'gzip') throw const ApiError(415, 'unsupported_encoding');
  final raw = BytesBuilder(copy: false);
  await for (final c in q.read()) {
    raw.add(c);
    if (raw.length > limit.raw) throw const ApiError(413, 'too_large');
  }
  if (enc != 'gzip') return raw.takeBytes();
  return gunzipCapped(raw.takeBytes(), limit.decoded);
}

/// Descomprime gzip parando en cuanto la salida pasa de [max] bytes (413).
Uint8List gunzipCapped(Uint8List data, int max) {
  final out = _CappedSink(max);
  final sink = gzip.decoder.startChunkedConversion(out);
  try {
    // A trozos, para que cada paso del descompresor produzca poco antes de volver a comprobar el tope.
    for (var i = 0; i < data.length; i += 16 * 1024) {
      sink.add(Uint8List.sublistView(data, i, i + 16 * 1024 > data.length ? data.length : i + 16 * 1024));
    }
    sink.close();
  } on ApiError {
    rethrow;
  } catch (_) {
    throw const ApiError(400, 'bad_request', 'gzip no válido');
  }
  return out.bytes.takeBytes();
}

class _CappedSink implements Sink<List<int>> {
  final int max;
  final bytes = BytesBuilder(copy: false);
  _CappedSink(this.max);
  @override
  void add(List<int> data) {
    if (bytes.length + data.length > max) throw const ApiError(413, 'too_large');
    bytes.add(data);
  }

  @override
  void close() {}
}

/// Deja pasar a lo sumo [max] tareas a la vez; las demás esperan en cola (y si la cola es larga, se rechazan con 503
/// para no acumular trabajo sin fin).
class Gate {
  final int max, maxQueue;
  int _running = 0;
  final _queue = Queue<Completer<void>>();
  Gate(this.max, {this.maxQueue = 64});

  Future<T> run<T>(Future<T> Function() f) async {
    if (_running >= max) {
      if (_queue.length >= maxQueue) throw const ApiError(503, 'busy', 'El servidor está ocupado; prueba en un momento');
      final c = Completer<void>();
      _queue.add(c);
      await c.future;
    }
    _running++;
    try {
      return await f();
    } finally {
      _running--;
      if (_queue.isNotEmpty) _queue.removeFirst().complete();
    }
  }
}

/// Contraseñas fuera del hilo principal: Argon2 tarda (a propósito) y, hecho en el hilo de las peticiones, unos cuantos
/// intentos de entrar a la vez pararían la sincronización de todos. Como mucho dos cálculos a la vez.
class Passwords {
  final PasswordHasher hasher;
  final Gate _gate;

  /// [inline]: sin hilos aparte (tests).
  final bool inline;
  Passwords(this.hasher, {int parallel = 2, bool? inline})
      : _gate = Gate(parallel, maxQueue: 32),
        inline = inline ?? identical(hasher, PasswordHasher.fast) || hasher.memoryKiB < 1024;

  Future<String> hash(String password) =>
      _gate.run(() => inline ? Future.value(hasher.hash(password)) : _hashApart(hasher, password));

  /// Otro cálculo caro (sacar la clave de entrar de una contraseña), con el mismo tope de dos a la vez.
  Future<T> limited<T>(Future<T> Function() f) => _gate.run(f);

  Future<bool> verify(String password, String encoded) =>
      _gate.run(() => inline ? Future.value(hasher.verify(password, encoded)) : _verifyApart(hasher, password, encoded));

  // Funciones estáticas: lo que se manda al otro hilo no puede arrastrar este objeto (con su cola de espera).
  static Future<String> _hashApart(PasswordHasher h, String p) => Isolate.run(() => h.hash(p));
  static Future<bool> _verifyApart(PasswordHasher h, String p, String e) => Isolate.run(() => h.verify(p, e));
}

/// Tope de peticiones atendiéndose a la vez en un puerto: si se pasa, se contesta 503 enseguida en vez de acumular
/// trabajo (y memoria) hasta caerse.
Middleware maxInFlight(int max) {
  var n = 0;
  return (inner) => (q) async {
        if (n >= max) {
          return Response(503, body: '{"error":"busy"}', headers: {'content-type': 'application/json', 'retry-after': '5'});
        }
        n++;
        try {
          return await inner(q);
        } finally {
          n--;
        }
      };
}
