import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

final _rnd = Random.secure();

Uint8List randomBytes(int n) => Uint8List.fromList(List.generate(n, (_) => _rnd.nextInt(256)));

/// Identificador aleatorio (UUID v4 en texto).
String newId() {
  final b = randomBytes(16);
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

/// Token de sesión de un dispositivo: 32 bytes aleatorios. En la base solo se guarda su SHA-256.
String newToken() => base64Url.encode(randomBytes(32)).replaceAll('=', '');

String tokenHash(String token) => _hex(SHA256Digest().process(Uint8List.fromList(utf8.encode(token))));

String _hex(Uint8List b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

String _b64(Uint8List b) => base64.encode(b).replaceAll('=', '');
Uint8List _unb64(String s) => base64.decode(s.padRight((s.length + 3) ~/ 4 * 4, '='));

/// Contraseñas con Argon2id (formato estándar `$argon2id$v=19$m=…,t=…,p=…$sal$hash`).
class PasswordHasher {
  /// Memoria en KiB e iteraciones (los valores recomendados por OWASP: 19 MiB, 2 pasadas).
  final int memoryKiB, iterations;
  const PasswordHasher({this.memoryKiB = 19456, this.iterations = 2});

  /// Para tests: mucho más rápido.
  static const fast = PasswordHasher(memoryKiB: 64, iterations: 1);

  String hash(String password) {
    final salt = randomBytes(16);
    final out = _derive(password, salt, memoryKiB, iterations, 1);
    return '\$argon2id\$v=19\$m=$memoryKiB,t=$iterations,p=1\$${_b64(salt)}\$${_b64(out)}';
  }

  bool verify(String password, String encoded) {
    final parts = encoded.split('\$');
    // ['', 'argon2id', 'v=19', 'm=..,t=..,p=..', salt, hash]
    if (parts.length != 6 || parts[1] != 'argon2id') return false;
    final params = {for (final kv in parts[3].split(',')) kv.split('=')[0]: int.tryParse(kv.split('=')[1]) ?? 0};
    final salt = _unb64(parts[4]);
    final expected = _unb64(parts[5]);
    final got = _derive(password, salt, params['m'] ?? 0, params['t'] ?? 0, params['p'] ?? 1, expected.length);
    return constantTimeEquals(got, expected);
  }

  static Uint8List _derive(String password, Uint8List salt, int m, int t, int p, [int len = 32]) {
    final gen = Argon2BytesGenerator()
      ..init(Argon2Parameters(Argon2Parameters.ARGON2_id, salt,
          desiredKeyLength: len, iterations: t, memory: m, lanes: p, version: Argon2Parameters.ARGON2_VERSION_13));
    return gen.process(Uint8List.fromList(utf8.encode(password)));
  }
}

bool constantTimeEquals(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var r = 0;
  for (var i = 0; i < a.length; i++) {
    r |= a[i] ^ b[i];
  }
  return r == 0;
}

/// Frena a quien prueba contraseñas: tras [maxFailures] fallos en [window] (por usuario y por IP), espera.
class LoginLimiter {
  final int maxFailures;
  final Duration window;
  final DateTime Function() now;
  final _fails = <String, List<DateTime>>{};
  LoginLimiter({this.maxFailures = 5, this.window = const Duration(minutes: 15), DateTime Function()? now})
      : now = now ?? DateTime.now;

  List<DateTime> _recent(String key) {
    final cutoff = now().subtract(window);
    final l = (_fails[key] ?? [])..removeWhere((t) => t.isBefore(cutoff));
    if (l.isEmpty) _fails.remove(key);
    return l;
  }

  /// Claves recordadas ahora mismo.
  int get size => _fails.length;

  bool blocked(Iterable<String> keys) => keys.any((k) => _recent(k).length >= maxFailures);

  /// Tope de claves recordadas: quien prueba nombres al azar no hace crecer la memoria sin fin.
  static const maxKeys = 20000;

  void fail(Iterable<String> keys) {
    if (_fails.length > maxKeys) {
      for (final k in _fails.keys.toList()) {
        _recent(k);
      }
      // Si aun así hay demasiadas, se olvidan las más viejas.
      if (_fails.length > maxKeys) {
        final drop = _fails.keys.take(_fails.length - maxKeys ~/ 2).toList();
        drop.forEach(_fails.remove);
      }
    }
    for (final k in keys) {
      final l = _fails[k] ??= [];
      l.add(now());
      // Para bloquear basta con recordar unos pocos fallos por clave.
      if (l.length > maxFailures * 2) l.removeRange(0, l.length - maxFailures * 2);
    }
  }

  void success(Iterable<String> keys) {
    for (final k in keys) {
      _fails.remove(k);
    }
  }
}
