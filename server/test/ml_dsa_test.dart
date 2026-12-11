import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:tupucash_server/src/ml_dsa.dart';

/// Firmas hechas con OpenSSL 3.5 (`openssl pkeyutl -sign -rawin`, ML-DSA-65) con una clave de prueba que no se guardó.
void main() {
  const dir = 'test/fixtures/ml_dsa';
  final pk = MlDsa65.publicKeyFromPem(File('$dir/test.pub').readAsStringSync());
  Uint8List read(String n) => File('$dir/$n').readAsBytesSync();
  final ids = [for (var i = 1; i <= 23; i++) i];

  test('acepta las firmas de OpenSSL (mensajes de 1 byte a 64 KB)', () {
    expect(pk.length, MlDsa65.publicKeyBytes);
    for (final i in ids) {
      expect(MlDsa65.verify(pk, read('m$i.bin'), read('m$i.sig')), isTrue, reason: 'm$i');
    }
  });

  test('rechaza: otro mensaje, un bit cambiado en la firma o en el mensaje, otra clave, otro contexto, tamaños raros', () {
    final m = read('m3.bin'), sig = read('m3.sig');
    expect(MlDsa65.verify(pk, read('m4.bin'), sig), isFalse, reason: 'la firma de otro mensaje');
    for (final pos in [0, 47, 48, 1000, 3247, 3248, 3300, 3308]) {
      final bad = Uint8List.fromList(sig)..[pos] ^= 0x01;
      expect(MlDsa65.verify(pk, m, bad), isFalse, reason: 'bit cambiado en la firma, byte $pos');
    }
    final m2 = Uint8List.fromList(m)..[5] ^= 0x20;
    expect(MlDsa65.verify(pk, m2, sig), isFalse, reason: 'mensaje cambiado');
    final pk2 = Uint8List.fromList(pk)..[100] ^= 0x01;
    expect(MlDsa65.verify(pk2, m, sig), isFalse, reason: 'otra clave');
    final pk3 = Uint8List.fromList(pk)..[3] ^= 0x01;
    expect(MlDsa65.verify(pk3, m, sig), isFalse, reason: 'otra ρ');
    expect(MlDsa65.verify(pk, m, sig, context: Uint8List.fromList([1])), isFalse, reason: 'con contexto');
    expect(MlDsa65.verify(pk, m, Uint8List.sublistView(sig, 0, 3308)), isFalse);
    expect(MlDsa65.verify(pk, m, Uint8List(MlDsa65.signatureBytes)), isFalse, reason: 'todo ceros');
    expect(MlDsa65.verify(Uint8List(10), m, sig), isFalse);
  });

  test('la clave pública: solo un PEM de ML-DSA-65', () {
    expect(() => MlDsa65.publicKeyFromPem(File('deploy/tupucash-release.pub').readAsStringSync()), throwsFormatException,
        reason: 'la ECDSA no vale');
    expect(() => MlDsa65.publicKeyFromPem('-----BEGIN PUBLIC KEY-----\nAAAA\n-----END PUBLIC KEY-----'), throwsFormatException);
  });

  test('vectores oficiales de NIST (ACVP, ML-DSA-65): las buenas pasan y las malas no, cada una por su motivo', () {
    Uint8List hex(String h) => Uint8List.fromList([for (var i = 0; i < h.length; i += 2) int.parse(h.substring(i, i + 2), radix: 16)]);
    final tests = (jsonDecode(File('$dir/acvp-sigver-65.json').readAsStringSync())['tests'] as List).cast<Map<String, dynamic>>();
    expect(tests, hasLength(30));
    for (final t in tests) {
      final pk = hex(t['pk'] as String), m = hex(t['message'] as String), sig = hex(t['signature'] as String);
      final ok = t['kind'] == 'external'
          ? MlDsa65.verify(pk, m, sig, context: hex(t['context'] as String))
          : MlDsa65.verifyInternal(pk, m, sig);
      expect(ok, t['passed'], reason: '${t['kind']} ${t['tcId']}: ${t['reason']}');
    }
  });
}
