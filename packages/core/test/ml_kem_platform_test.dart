import 'dart:typed_data';

import 'package:pointycastle/digests/shake.dart';
import 'package:test/test.dart';
import 'package:tupucash_core/src/ml_kem.dart';

/// ML-KEM-768 sin `dart:io`, para pasarla también compilada para el navegador (`dart test -p chrome`): allí los enteros
/// son números de JavaScript y la aritmética sin divisiones va por otro camino (`_web`). Debe dar lo mismo que en la VM.
void main() {
  String toHex(List<int> b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join().toUpperCase();

  test('aritmética sin divisiones: igual que dividir (bordes de cada múltiplo de q y Compress_d entera)', () {
    const q = MlKem768.q;
    for (var m = 0; m * q < 1 << 26; m++) {
      for (var x = m * q - 2; x <= m * q + 2; x++) {
        if (x >= 0 && x < 1 << 26 && MlKem768.debugRed(x) != x % q) fail('reducción: $x');
      }
    }
    for (var x = (1 << 26) - 5000; x < 1 << 26; x++) {
      if (MlKem768.debugRed(x) != x % q) fail('reducción: $x');
    }
    for (final d in [1, 4, 10, 11]) {
      for (var x = 0; x < q; x++) {
        if (MlKem768.debugCompress(x, d) != (((x << d) + (q >> 1)) ~/ q) & ((1 << d) - 1)) fail('Compress_$d: $x');
      }
    }
  });

  test('100 casos al azar acumulados: lo mismo que OpenSSL', () {
    // Mismo procedimiento que los de ml_kem_test.dart; aquí solo 100, para que sea rápido en el navegador. La huella la
    // da OpenSSL 3.5 (tool/mlkem_accumulated_openssl.py 100).
    final rng = SHAKEDigest(128), out = SHAKEDigest(128);
    Uint8List draw(int len) {
      final o = Uint8List(len);
      rng.doOutput(o, 0, len);
      return o;
    }

    void put(Uint8List b) => out.update(b, 0, b.length);
    for (var i = 0; i < 100; i++) {
      final d = draw(32), z = draw(32), m = draw(32), bad = draw(MlKem768.ctBytes);
      final (ek, dk) = MlKem768.keyGen(d, z);
      final (k, c) = MlKem768.encaps(ek, m);
      expect(toHex(MlKem768.decaps(dk, c)), toHex(k));
      put(ek);
      put(dk);
      put(c);
      put(k);
      put(MlKem768.decaps(dk, bad));
    }
    final h = Uint8List(32);
    out.doOutput(h, 0, 32);
    expect(toHex(h), '8D65B902F28EDC683CEBEE2872962FD165A4D197C9E24EC74CAA4470270DF0B7');
  }, timeout: const Timeout(Duration(minutes: 3)));
}
