// Genera test/fixtures/openssl-mlkem-768.json: casos de ML-KEM-768 cruzados con OpenSSL (≥ 3.5) en los dos sentidos,
// para comparar nuestra implementación con otra independiente y conocida.
//
//   cd packages/core && dart run tool/gen_mlkem_openssl.dart
//
// Por cada caso, con una semilla al azar d ‖ z:
//   · OpenSSL genera la clave con esa semilla: nuestra clave pública debe ser la misma.
//   · OpenSSL encapsula: nosotros desencapsulamos y debe salir su secreto.
//   · Nosotros encapsulamos (con m al azar): OpenSSL desencapsula y debe salir nuestro secreto.
//   · Un texto cifrado manipulado: OpenSSL da su secreto de rechazo implícito y el nuestro debe ser el mismo.
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:tupucash_core/src/ml_kem.dart';

String hex(List<int> b) => b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

Uint8List rnd(int n) {
  final r = Random.secure();
  return Uint8List.fromList([for (var i = 0; i < n; i++) r.nextInt(256)]);
}

void openssl(List<String> args) {
  final r = Process.runSync('openssl', args);
  if (r.exitCode != 0) throw StateError('openssl ${args.join(' ')}: ${r.stderr}');
}

void main() {
  final version = (Process.runSync('openssl', ['version']).stdout as String).trim();
  final dir = Directory.systemTemp.createTempSync('mlkem-openssl-');
  String f(String name) => '${dir.path}/$name';
  final cases = <Map<String, String>>[];
  try {
    for (var i = 0; i < 20; i++) {
      final d = rnd(32), z = rnd(32);
      openssl([
        'genpkey',
        '-algorithm',
        'ML-KEM-768',
        '-pkeyopt',
        'hexseed:${hex([...d, ...z])}',
        '-out',
        f('k.pem'),
      ]);
      openssl(['pkey', '-in', f('k.pem'), '-pubout', '-outform', 'DER', '-out', f('pub.der')]);
      openssl(['pkey', '-in', f('k.pem'), '-pubout', '-out', f('pub.pem')]);
      final spki = File(f('pub.der')).readAsBytesSync();
      final ek = spki.sublist(spki.length - MlKem768.ekBytes);

      openssl(['pkeyutl', '-encap', '-inkey', f('pub.pem'), '-pubin', '-out', f('ct.bin'), '-secret', f('ss.bin')]);
      final ctOpenssl = File(f('ct.bin')).readAsBytesSync(), ssOpenssl = File(f('ss.bin')).readAsBytesSync();

      final m = rnd(32);
      final (_, ctOurs) = MlKem768.encaps(Uint8List.fromList(ek), m);
      File(f('ours.bin')).writeAsBytesSync(ctOurs);
      openssl(['pkeyutl', '-decap', '-inkey', f('k.pem'), '-in', f('ours.bin'), '-secret', f('ss2.bin')]);
      final ssOfOurs = File(f('ss2.bin')).readAsBytesSync();

      final bad = Uint8List.fromList(ctOpenssl)..[i * 50 % MlKem768.ctBytes] ^= 1 << (i % 8);
      File(f('bad.bin')).writeAsBytesSync(bad);
      openssl(['pkeyutl', '-decap', '-inkey', f('k.pem'), '-in', f('bad.bin'), '-secret', f('ss3.bin')]);
      final ssBad = File(f('ss3.bin')).readAsBytesSync();

      cases.add({
        'd': hex(d),
        'z': hex(z),
        'ek': hex(ek),
        'ctOpenssl': hex(ctOpenssl),
        'ssOpenssl': hex(ssOpenssl),
        'm': hex(m),
        'ssOpensslOfOurs': hex(ssOfOurs),
        'badCt': hex(bad),
        'ssOpensslBad': hex(ssBad),
      });
    }
  } finally {
    dir.deleteSync(recursive: true);
  }
  final out = {
    'source': 'Generado con tool/gen_mlkem_openssl.dart y $version (semillas y m al azar; no protegen nada).',
    'cases': cases,
  };
  File('test/fixtures/openssl-mlkem-768.json').writeAsStringSync(const JsonEncoder.withIndent(' ').convert(out));
  stdout.writeln('${cases.length} casos con $version');
}
