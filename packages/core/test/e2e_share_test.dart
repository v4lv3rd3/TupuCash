import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart' show KeyPairType, SimplePublicKey;
import 'package:cryptography/dart.dart' show DartX25519;
import 'package:test/test.dart';
import 'package:tupucash_core/tupucash_core.dart';

/// Huchas compartidas cifradas (fase 4): la clave de la hucha, envuelta para cada miembro con X25519 + ML-KEM-768 y
/// atada a la clave fija de quien la da.
void main() {
  Uint8List hex(String h) => Uint8List.fromList([for (var i = 0; i < h.length; i += 2) int.parse(h.substring(i, i + 2), radix: 16)]);
  String toHex(List<int> b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

  test('X25519 de la librería: el vector del RFC 7748 (6.1)', () async {
    final x = DartX25519();
    final alice = await x.newKeyPairFromSeed(hex('77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a'));
    expect(toHex((await alice.extractPublicKey()).bytes), '8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a');
    final bobPub = SimplePublicKey(hex('de9edb7d7b7dc1b4d35b61c2ece435373f8343c85b78674dadfc7e146f882b4f'), type: KeyPairType.x25519);
    final s = await x.sharedSecretKey(keyPair: alice, remotePublicKey: bobPub);
    expect(toHex(await s.extractBytes()), '4a5d9d5ba4ce2de1728e3bf480350f25e07e21c947d19e3376f09b3c1e161742');
  });

  test('envolver para un miembro y abrirlo; nadie más (ni con la clave pública de otro como remitente) lo abre', () async {
    final owner = await ShareKeys.fromAccount(E2e.random(32));
    final luis = await ShareKeys.fromAccount(E2e.random(32));
    final eve = await ShareKeys.fromAccount(E2e.random(32));
    expect(ShareKeys.validPublic(luis.public), isTrue);
    final dek = E2e.random(32);
    final w = await owner.wrapFor(dek, 'J', 'ana', 'luis', luis.public);
    expect(jsonEncode(w), isNot(contains(base64.encode(dek))));
    expect(await luis.unwrapFrom(w, 'J', 'luis', owner.public), dek);
    expect(await eve.unwrapFrom(w, 'J', 'luis', owner.public), isNull, reason: 'otro miembro');
    expect(await luis.unwrapFrom(w, 'K', 'luis', owner.public), isNull, reason: 'otra hucha');
    expect(await luis.unwrapFrom(w, 'J', 'luis', eve.public), isNull, reason: 'remitente falso (el servidor no puede colar la suya)');
    // Un intruso que se hace pasar por el propietario: con su clave fija, el miembro no la acepta como del propietario.
    final fake = await eve.wrapFor(E2e.random(32), 'J', 'ana', 'luis', luis.public);
    expect(await luis.unwrapFrom(fake, 'J', 'luis', owner.public), isNull);
    final bad = Map<String, Object?>.of(w)..['c'] = base64.encode(base64.decode(w['c'] as String)..[10] ^= 1);
    expect(await luis.unwrapFrom(bad, 'J', 'luis', owner.public), isNull, reason: 'texto de ML-KEM cambiado');
  });

  test('las claves salen siempre iguales de la de la cuenta; la huella se puede comparar en persona', () async {
    final account = E2e.random(32);
    final a = await ShareKeys.fromAccount(account), b = await ShareKeys.fromAccount(account);
    expect(a.public, b.public);
    expect(ShareKeys.fingerprint(a.public), matches(RegExp(r'^([0-9A-F]{4} ){7}[0-9A-F]{4}$')));
    expect(ShareKeys.fingerprint(a.public), isNot(ShareKeys.fingerprint((await ShareKeys.fromAccount(E2e.random(32))).public)));
    expect(ShareKeys.validPublic({'x': 'aa', 'k': 'bb'}), isFalse);
  });
}
