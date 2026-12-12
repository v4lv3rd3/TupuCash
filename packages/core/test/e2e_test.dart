import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:tupucash_core/tupucash_core.dart';

/// Las piezas del cifrado de extremo a extremo frente a referencias: `fixtures/e2e-vectors.json` lo hizo la librería
/// `cryptography` de Python (OpenSSL por dentro) y `argon2-cffi` (el código de referencia de Argon2).
void main() {
  final v = jsonDecode(File('test/fixtures/e2e-vectors.json').readAsStringSync()) as Map<String, dynamic>;
  Uint8List hex(String h) => Uint8List.fromList([for (var i = 0; i < h.length; i += 2) int.parse(h.substring(i, i + 2), radix: 16)]);
  String toHex(List<int> b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

  test('AES-256-GCM: igual que OpenSSL, y no se abre con otra clave, otro sitio o un bit cambiado', () {
    for (final t in (v['aesgcm'] as List).cast<Map<String, dynamic>>()) {
      final key = hex(t['key']), nonce = hex(t['nonce']), aad = hex(t['aad']), pt = hex(t['pt']);
      final box = E2e.seal(key, pt, aad, nonce: nonce);
      expect(toHex(box.sublist(12)), t['ct']);
      expect(toHex(E2e.open(key, box, aad)!), t['pt']);
      expect(E2e.open(hex('00' * 32), box, aad), isNull);
      expect(E2e.open(key, box, Uint8List.fromList([...aad, 1])), isNull);
      final bad = Uint8List.fromList(box)..[box.length - 1] ^= 1;
      expect(E2e.open(key, bad, aad), isNull);
    }
    expect(E2e.open(hex('00' * 32), Uint8List(10), Uint8List(0)), isNull);
  });

  test('HKDF-SHA256: igual que la referencia (y el caso 1 del RFC 5869)', () {
    for (final t in (v['hkdf'] as List).cast<Map<String, dynamic>>()) {
      final salt = hex(t['salt']);
      expect(toHex(E2e.hkdf(hex(t['ikm']), hex(t['info']), length: t['len'] as int, salt: salt.isEmpty ? null : salt)), t['okm']);
    }
    expect(
        toHex(E2e.hkdf(hex('0b' * 22), hex('f0f1f2f3f4f5f6f7f8f9'), length: 42, salt: hex('000102030405060708090a0b0c'))),
        '3cb25f25faacd57a90434f64d0362f2a2d2d0a90cf1a5a4c5db02d56ecc4c5bf34007208d5b887185865');
  });

  test('Argon2id con los parámetros de la app: igual que la referencia', () {
    for (final t in (v['argon2id'] as List).cast<Map<String, dynamic>>()) {
      expect(toHex(E2e.masterKey(t['password'] as String, hex(t['salt']))), t['out'], reason: t['password'] as String);
    }
  });

  test('claves: la de entrar y la de envolver son distintas; envolver y desenvolver', () {
    final m = E2e.masterKey('contraseña', Uint8List(16));
    final auth = E2e.authKeyOf(m), wrapK = E2e.wrapKeyOf(m);
    expect(toHex(auth), isNot(toHex(wrapK)));
    final account = E2e.random(32);
    final w = E2e.wrap(wrapK, account, E2e.aadAccountKey('u1', 'pw'));
    expect(E2e.unwrap(wrapK, w, E2e.aadAccountKey('u1', 'pw')), account);
    expect(E2e.unwrap(auth, w, E2e.aadAccountKey('u1', 'pw')), isNull, reason: 'otra clave');
    expect(E2e.unwrap(wrapK, w, E2e.aadAccountKey('u2', 'pw')), isNull, reason: 'otro usuario');
    expect(E2e.unwrap(wrapK, 'no es base64', E2e.aadAccountKey('u1', 'pw')), isNull);
  });

  test('filas: todo cifrado salvo id, jar_id y deleted_at; atado a su sitio; lo de antes de cifrar pasa tal cual', () {
    final k = E2e.random(32);
    final row = {'id': 'T1', 'jar_id': 'J', 'deleted_at': null, 'amount': 1250, 'note': 'Cena con Ana', 'paid': true, 'x': null, 'r': 0.5};
    final enc = E2e.encryptRow(k, 'J', 'transactions', 'T1', row);
    expect((enc['id'], enc['jar_id'], enc['deleted_at']), ('T1', 'J', null));
    for (final f in ['amount', 'note', 'paid', 'x', 'r']) {
      expect(E2e.isSealed(enc[f]), isTrue, reason: f);
    }
    expect(jsonEncode(enc), isNot(contains('Ana')));
    expect(E2e.decryptRow(k, 'J', 'transactions', 'T1', enc), row);
    // Mismo valor, cifrado distinto cada vez (no se puede saber si dos campos son iguales).
    expect(E2e.encryptRow(k, 'J', 'transactions', 'T1', row)['amount'], isNot(enc['amount']));
    // Movido a otro campo, otra fila u otra hucha: no se abre.
    expect(() => E2e.decryptRow(k, 'J', 'transactions', 'T1', {'note': enc['amount']}), throwsA(isA<E2eError>()));
    expect(() => E2e.decryptRow(k, 'J', 'transactions', 'T2', {'amount': enc['amount']}), throwsA(isA<E2eError>()));
    expect(() => E2e.decryptRow(k, 'K', 'transactions', 'T1', {'amount': enc['amount']}), throwsA(isA<E2eError>()));
    expect(() => E2e.decryptRow(E2e.random(32), 'J', 'transactions', 'T1', enc), throwsA(isA<E2eError>()));
    expect(() => E2e.decryptRow(k, 'J', 'transactions', 'T1', {'note': 'e1:@@@'}), throwsA(isA<E2eError>()));
    expect(E2e.decryptRow(k, 'J', 'transactions', 'T1', {'note': 'de antes'}), {'note': 'de antes'});
  });

  test('clave de recuperación: ida y vuelta, tolera minúsculas, espacios y O/I/L; rechaza un carácter cambiado', () {
    var caught = 0;
    for (var i = 0; i < 200; i++) {
      final k = E2e.random(32);
      final t = E2e.recoveryToText(k);
      expect(t, matches(RegExp(r'^([0-9A-HJKMNP-TV-Z]{4}-){13}[0-9A-HJKMNP-TV-Z]{2}$')));
      expect(E2e.recoveryFromText(t), k);
      expect(E2e.recoveryFromText(t.toLowerCase().replaceAll('-', ' ')), k);
      // Un carácter mal copiado: la comprobación (10 bits) lo detecta casi siempre; si no, sale otra clave (que no abre
      // nada y la app dice que no es la buena).
      final wrong = t.substring(0, 5) + (t[5] == '7' ? '8' : '7') + t.substring(6);
      final got = E2e.recoveryFromText(wrong);
      expect(got, isNot(k));
      if (got == null) caught++;
    }
    expect(caught, greaterThan(190));
    expect(E2e.recoveryFromText('hola'), isNull);
  });
}
