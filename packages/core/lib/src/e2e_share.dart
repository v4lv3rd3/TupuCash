import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart' show KeyPairType, SimpleKeyPair, SimplePublicKey;
import 'package:cryptography/dart.dart' show DartX25519;
import 'package:pointycastle/export.dart' show SHA256Digest;

import 'e2e.dart';
import 'ml_kem.dart';

/// Las claves de una cuenta para las huchas compartidas (fase 4): un par X25519 y un par ML-KEM-768, sacados de la
/// clave de la cuenta (no hay que guardarlos aparte). La parte pública se publica en el servidor para que los demás
/// miembros puedan darle la clave de una hucha.
class ShareKeys {
  final SimpleKeyPair _xPair;
  final Uint8List xPublic, ek, dk;
  const ShareKeys._(this._xPair, this.xPublic, this.ek, this.dk);

  static final _x = DartX25519();

  static Future<ShareKeys> fromAccount(Uint8List account) async {
    Uint8List h(String info, [int len = 32]) => E2e.hkdf(account, Uint8List.fromList(utf8.encode(info)), length: len);
    final kp = await _x.newKeyPairFromSeed(h('TupuCash x25519 v1'));
    final pub = await kp.extractPublicKey();
    final (ek, dk) = MlKem768.keyGen(h('TupuCash mlkem d v1'), h('TupuCash mlkem z v1'));
    return ShareKeys._(kp, Uint8List.fromList(pub.bytes), ek, dk);
  }

  /// Lo que se publica: `{x, k}` en base64.
  Map<String, Object?> get public => {'x': base64.encode(xPublic), 'k': base64.encode(ek)};

  /// Huella de una clave pública (para compararla en persona): 16 bytes de SHA-256 en 8 grupos de 4.
  static String fingerprint(Map pub) {
    final d = SHA256Digest().process(Uint8List.fromList([...base64.decode(pub['x'] as String), ...base64.decode(pub['k'] as String)]));
    final h = d.sublist(0, 16).map((b) => b.toRadixString(16).padLeft(2, '0')).join().toUpperCase();
    return [for (var i = 0; i < h.length; i += 4) h.substring(i, i + 4)].join(' ');
  }

  static bool validPublic(Object? pub) {
    if (pub is! Map) return false;
    try {
      return base64.decode(pub['x'] as String).length == 32 && MlKem768.checkEk(base64.decode(pub['k'] as String));
    } catch (_) {
      return false;
    }
  }

  static Future<Uint8List> _dh(SimpleKeyPair pair, List<int> pubX) async {
    final s = await _x.sharedSecretKey(keyPair: pair, remotePublicKey: SimplePublicKey(pubX, type: KeyPairType.x25519));
    return Uint8List.fromList(await s.extractBytes());
  }

  static Uint8List _kek(Uint8List ss1, Uint8List ss2, Uint8List ss3, String jarId, String from, String to, Uint8List ePub, Uint8List ct,
      Map toPub) {
    final ctHash = SHA256Digest().process(ct);
    final info = Uint8List.fromList([
      ...utf8.encode('TupuCash/hk1|$jarId|$from|$to|'),
      ...ePub,
      ...ctHash,
      ...base64.decode(toPub['x'] as String),
      ...SHA256Digest().process(base64.decode(toPub['k'] as String)),
    ]);
    return E2e.hkdf(Uint8List.fromList([...ss1, ...ss2, ...ss3]), info);
  }

  /// Envuelve la clave de la hucha [jarKey] para el miembro [to] (con su clave pública [toPub]): híbrido X25519
  /// efímero + ML-KEM-768 (resiste a un ordenador cuántico) + X25519 entre las claves fijas de quien la da y quien la
  /// recibe (así el servidor no puede colar una clave suya haciéndose pasar por el propietario).
  Future<Map<String, Object?>> wrapFor(Uint8List jarKey, String jarId, String from, String to, Map toPub) async {
    final eph = await _x.newKeyPairFromSeed(E2e.random(32));
    final ePub = Uint8List.fromList((await eph.extractPublicKey()).bytes);
    final toX = base64.decode(toPub['x'] as String);
    final ss1 = await _dh(eph, toX);
    final (ss2, ct) = MlKem768.encaps(base64.decode(toPub['k'] as String), E2e.random(32));
    final ss3 = await _dh(_xPair, toX);
    final kek = _kek(ss1, ss2, ss3, jarId, from, to, ePub, ct, toPub);
    return {
      'f': from,
      'e': base64.encode(ePub),
      'c': base64.encode(ct),
      'w': E2e.wrap(kek, jarKey, E2e.aadSharedJarKey(jarId, to)),
    };
  }

  /// Abre una clave envuelta para mí ([me]) por [from] (con su clave pública [fromPub], la que este dispositivo
  /// conoce). null si no cuadra.
  Future<Uint8List?> unwrapFrom(Map entry, String jarId, String me, Map fromPub) async {
    try {
      final from = entry['f'] as String;
      final ePub = base64.decode(entry['e'] as String);
      final ct = base64.decode(entry['c'] as String);
      final ss1 = await _dh(_xPair, ePub);
      final ss2 = MlKem768.decaps(dk, ct);
      final ss3 = await _dh(_xPair, base64.decode(fromPub['x'] as String));
      final kek = _kek(ss1, ss2, ss3, jarId, from, me, ePub, ct, public);
      return E2e.unwrap(kek, entry['w'] as String, E2e.aadSharedJarKey(jarId, me));
    } catch (_) {
      return null;
    }
  }
}
