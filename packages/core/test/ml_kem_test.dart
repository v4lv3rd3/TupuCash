import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:pointycastle/digests/shake.dart';
import 'package:test/test.dart';
import 'package:tupucash_core/src/ml_kem.dart';

/// ML-KEM-768 con los vectores oficiales de NIST (ACVP, FIPS 203).
void main() {
  final v = jsonDecode(File('test/fixtures/acvp-mlkem-768.json').readAsStringSync()) as Map<String, dynamic>;
  Uint8List hex(String h) =>
      Uint8List.fromList([for (var i = 0; i < h.length; i += 2) int.parse(h.substring(i, i + 2), radix: 16)]);
  String toHex(List<int> b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join().toUpperCase();
  List<Map<String, dynamic>> group(String g) => (v[g] as List).cast<Map<String, dynamic>>();

  test('generación de claves: las 25 de NIST', () {
    for (final t in group('keyGen')) {
      final (ek, dk) = MlKem768.keyGen(hex(t['d']), hex(t['z']));
      expect(toHex(ek), (t['ek'] as String).toUpperCase());
      expect(toHex(dk), (t['dk'] as String).toUpperCase());
    }
  });

  test('encapsular: las 25 de NIST (mismo texto cifrado y secreto)', () {
    for (final t in group('encap')) {
      final (k, c) = MlKem768.encaps(hex(t['ek']), hex(t['m']));
      expect(toHex(c), (t['c'] as String).toUpperCase());
      expect(toHex(k), (t['k'] as String).toUpperCase());
    }
  });

  test('desencapsular: las 10 de NIST, también las manipuladas (rechazo implícito)', () {
    for (final t in group('decap')) {
      expect(toHex(MlKem768.decaps(hex(t['dk']), hex(t['c']))), (t['k'] as String).toUpperCase());
    }
  });

  test('comprobación de claves: las de NIST (buenas y malas)', () {
    for (final t in group('ekCheck')) {
      expect(MlKem768.checkEk(hex(t['ek'])), t['ok'], reason: 'ek');
    }
    for (final t in group('dkCheck')) {
      expect(MlKem768.checkDk(hex(t['dk'])), t['ok'], reason: 'dk');
    }
  });

  test('aritmética sin divisiones: igual que dividir, en todos los valores que pueden salir', () {
    // La reducción recibe como mucho 2·q² (< 2^25); se prueba hasta 2^26.
    for (var x = 0; x < 1 << 26; x++) {
      if (MlKem768.debugRed(x) != x % MlKem768.q) fail('reducción: $x');
    }
    for (final d in [1, 4, 10, 11]) {
      for (var x = 0; x < MlKem768.q; x++) {
        final want = (((x << d) + (MlKem768.q >> 1)) ~/ MlKem768.q) & ((1 << d) - 1);
        if (MlKem768.debugCompress(x, d) != want) fail('Compress_$d: $x');
      }
    }
  });

  // Casos acumulados con el procedimiento de C2SP (github.com/C2SP/CCTV/tree/main/ML-KEM): las entradas salen de un
  // SHAKE-128 vacío y las salidas van a otro SHAKE-128. Las huellas que publica C2SP son del borrador de la norma
  // (FIPS 203 ipd, sin el byte de separación en G); estas son de la norma final y las da OpenSSL 3.5 por su cuenta
  // (tool/mlkem_accumulated_openssl.py), sin usar nuestro código.
  void accumulated(int n, String want) {
    final rng = SHAKEDigest(128);
    Uint8List draw(int len) {
      final o = Uint8List(len);
      rng.doOutput(o, 0, len);
      return o;
    }

    expect(toHex(draw(16)), '7F9C2BA4E88F827D616045507605853E'); // el principio que da C2SP
    rng.reset();
    final out = SHAKEDigest(128);
    void put(Uint8List b) => out.update(b, 0, b.length);
    for (var i = 0; i < n; i++) {
      final d = draw(32), z = draw(32), m = draw(32), bad = draw(MlKem768.ctBytes);
      final (ek, dk) = MlKem768.keyGen(d, z);
      final (k, c) = MlKem768.encaps(ek, m);
      if (toHex(MlKem768.decaps(dk, c)) != toHex(k)) fail('caso $i: desencapsular no da el mismo secreto');
      put(ek);
      put(dk);
      put(c);
      put(k);
      put(MlKem768.decaps(dk, bad));
    }
    final h = Uint8List(32);
    out.doOutput(h, 0, 32);
    expect(toHex(h), want);
  }

  test('1000 casos al azar acumulados: lo mismo que OpenSSL', () {
    accumulated(1000, '5706194C22E3E0977B570E636DE7364ABCE0609B341433CC4EB48062080B7C76');
  }, timeout: const Timeout(Duration(minutes: 2)));

  test(
    '10 000 casos al azar acumulados: lo mismo que OpenSSL (lenta: dart test -t lento --run-skipped)',
    () {
      accumulated(10000, 'F959D18D3D1180121433BF0E05F11E7908CF9D03EDC150B2B07CB90BEF5BC1C1');
    },
    tags: 'lento',
    timeout: const Timeout(Duration(minutes: 10)),
  );

  test('cruzado con OpenSSL 3.5 en los dos sentidos (tool/gen_mlkem_openssl.dart)', () {
    final o = jsonDecode(File('test/fixtures/openssl-mlkem-768.json').readAsStringSync()) as Map<String, dynamic>;
    final cases = (o['cases'] as List).cast<Map<String, dynamic>>();
    expect(cases, hasLength(20));
    for (final t in cases) {
      final (ek, dk) = MlKem768.keyGen(hex(t['d']), hex(t['z']));
      expect(
        toHex(ek),
        (t['ek'] as String).toUpperCase(),
        reason: 'misma clave pública que OpenSSL con la misma semilla',
      );
      expect(
        toHex(MlKem768.decaps(dk, hex(t['ctOpenssl']))),
        (t['ssOpenssl'] as String).toUpperCase(),
        reason: 'lo que encapsula OpenSSL lo abrimos nosotros',
      );
      final (k, _) = MlKem768.encaps(ek, hex(t['m']));
      expect(toHex(k), (t['ssOpensslOfOurs'] as String).toUpperCase(), reason: 'lo que encapsulamos lo abre OpenSSL');
      expect(
        toHex(MlKem768.decaps(dk, hex(t['badCt']))),
        (t['ssOpensslBad'] as String).toUpperCase(),
        reason: 'mismo rechazo implícito que OpenSSL',
      );
    }
  });

  test('ida y vuelta, y un bit cambiado en el texto cifrado da otro secreto', () {
    final (ek, dk) = MlKem768.keyGen(Uint8List(32)..[0] = 1, Uint8List(32)..[0] = 2);
    final (k, c) = MlKem768.encaps(ek, Uint8List(32)..[5] = 9);
    expect(MlKem768.decaps(dk, c), k);
    final bad = Uint8List.fromList(c)..[100] ^= 1;
    expect(MlKem768.decaps(dk, bad), isNot(k));
  });
}
