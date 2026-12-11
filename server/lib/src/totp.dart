import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/digests/sha1.dart';
import 'package:pointycastle/digests/sha256.dart';
import 'package:pointycastle/macs/hmac.dart';
import 'package:pointycastle/api.dart' show KeyParameter;

/// Verificación en dos pasos con códigos de una app (Aegis, Google Authenticator…): TOTP de RFC 6238 (HMAC-SHA1,
/// 6 cifras, cada 30 s), lo que entienden todas. Un código vale en su periodo y en el de antes o después (relojes un
/// poco desajustados) y nunca dos veces. También los códigos de recuperación (de un solo uso) por si se pierde el móvil.
abstract final class Totp {
  static const period = 30, digits = 6;
  static final _rnd = Random.secure();
  static const _alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

  /// Secreto nuevo (160 bits) en base32, como lo escriben las apps.
  static String newSecret() => base32(Uint8List.fromList(List.generate(20, (_) => _rnd.nextInt(256))));

  static String base32(Uint8List bytes) {
    final b = StringBuffer();
    var buffer = 0, bits = 0;
    for (final x in bytes) {
      buffer = (buffer << 8) | x;
      bits += 8;
      while (bits >= 5) {
        b.write(_alphabet[(buffer >> (bits - 5)) & 31]);
        bits -= 5;
      }
    }
    if (bits > 0) b.write(_alphabet[(buffer << (5 - bits)) & 31]);
    return b.toString();
  }

  static Uint8List fromBase32(String s) {
    final out = <int>[];
    var buffer = 0, bits = 0;
    for (final c in s.toUpperCase().replaceAll(RegExp(r'[\s=-]'), '').split('')) {
      final v = _alphabet.indexOf(c);
      if (v < 0) throw const FormatException('base32');
      buffer = (buffer << 5) | v;
      bits += 5;
      if (bits >= 8) {
        out.add((buffer >> (bits - 8)) & 0xff);
        bits -= 8;
      }
    }
    return Uint8List.fromList(out);
  }

  /// El código del periodo [step] (segundos desde 1970 / 30).
  static String code(String secret, int step) {
    final msg = Uint8List(8);
    var x = step;
    for (var i = 7; i >= 0; i--) {
      msg[i] = x & 0xff;
      x >>= 8;
    }
    final mac = HMac(SHA1Digest(), 64)..init(KeyParameter(fromBase32(secret)));
    final h = mac.process(msg);
    final o = h[h.length - 1] & 0xf;
    final n = ((h[o] & 0x7f) << 24) | (h[o + 1] << 16) | (h[o + 2] << 8) | h[o + 3];
    return (n % 1000000).toString().padLeft(digits, '0');
  }

  static int stepAt(DateTime t) => t.millisecondsSinceEpoch ~/ 1000 ~/ period;

  /// El periodo del código si vale (este, el de antes o el de después) y es posterior a [lastStep] (no se repite).
  static int? verify(String secret, String typed, DateTime now, {int lastStep = 0}) {
    final c = typed.replaceAll(RegExp(r'\s'), '');
    if (!RegExp(r'^\d{6}$').hasMatch(c)) return null;
    final s = stepAt(now);
    for (final st in [s - 1, s, s + 1]) {
      if (st > lastStep && _same(code(secret, st), c)) return st;
    }
    return null;
  }

  static bool _same(String a, String b) {
    if (a.length != b.length) return false;
    var d = 0;
    for (var i = 0; i < a.length; i++) {
      d |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return d == 0;
  }

  /// Dirección para dar de alta la cuenta en la app de códigos (también como QR).
  static String uri(String secret, String username, {String issuer = 'TupuCash'}) => Uri(
        scheme: 'otpauth',
        host: 'totp',
        path: '/$issuer:$username',
        queryParameters: {'secret': secret, 'issuer': issuer, 'algorithm': 'SHA1', 'digits': '$digits', 'period': '$period'},
      ).toString();

  /// Diez códigos de recuperación («ABCDE-FGHJK»), para enseñar una sola vez.
  static List<String> newRecoveryCodes() {
    const a = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; // sin 0/O ni 1/I
    String part() => List.generate(5, (_) => a[_rnd.nextInt(a.length)]).join();
    return [for (var i = 0; i < 10; i++) '${part()}-${part()}'];
  }

  /// Lo que se guarda de un código de recuperación (su huella; el código en sí no).
  static String recoveryHash(String code) {
    final norm = code.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    return SHA256Digest().process(Uint8List.fromList(utf8.encode('tupucash-recovery:$norm'))).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }
}
