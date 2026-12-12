import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:tupucash_core/src/ml_kem.dart';

/// ML-KEM-768 con los vectores oficiales de NIST (ACVP, FIPS 203).
void main() {
  final v = jsonDecode(File('test/fixtures/acvp-mlkem-768.json').readAsStringSync()) as Map<String, dynamic>;
  Uint8List hex(String h) => Uint8List.fromList([for (var i = 0; i < h.length; i += 2) int.parse(h.substring(i, i + 2), radix: 16)]);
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

  test('ida y vuelta, y un bit cambiado en el texto cifrado da otro secreto', () {
    final (ek, dk) = MlKem768.keyGen(Uint8List(32)..[0] = 1, Uint8List(32)..[0] = 2);
    final (k, c) = MlKem768.encaps(ek, Uint8List(32)..[5] = 9);
    expect(MlKem768.decaps(dk, c), k);
    final bad = Uint8List.fromList(c)..[100] ^= 1;
    expect(MlKem768.decaps(dk, bad), isNot(k));
  });
}
