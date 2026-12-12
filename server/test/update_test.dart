import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:basic_utils/basic_utils.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';
import 'package:tupucash_server/src/ml_dsa.dart';
import 'package:tupucash_server/tupucash_server.dart';

/// Actualizar el servidor desde el panel: comprobar versiones, y el actualizador (root) que solo instala versiones
/// más nuevas, firmadas con la clave del proyecto y con el SHA-256 correcto.
void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('tupu-upd'));
  tearDown(() => dir.deleteSync(recursive: true));

  final pair = CryptoUtils.generateEcKeyPair();
  final pub = CryptoUtils.encodeEcPublicKeyToPem(pair.publicKey as ECPublicKey);
  Uint8List sign(Uint8List data, [AsymmetricKeyPair? with_]) => base64.decode(CryptoUtils.ecSignatureToBase64(
      CryptoUtils.ecSign((with_ ?? pair).privateKey as ECPrivateKey, data, algorithmName: 'SHA-256/ECDSA')));

  /// Un «GitHub» de mentira con la versión [version], su paquete y sus sumas firmadas (ECDSA aquí mismo; ML-DSA-65 ya
  /// hecha con OpenSSL para el paquete fijo de la 9.9.9, con una clave de prueba: `fixtures/update`).
  const fx = 'test/fixtures/update';
  final pqPub = File('$fx/test-mldsa65.pub').readAsStringSync();
  ({Fetch fetch, List<String> asked}) github(String version,
      {Uint8List? tar, bool badSig = false, bool wrongSum = false, bool noSig = false, bool badPq = false, bool noPq = false,
      String? hostile}) {
    final fixed = version == '9.9.9';
    late Uint8List pkg, sums, pq;
    if (fixed) {
      pkg = tar ?? File('$fx/tupucash-server-9.9.9-linux-x64.tar.gz').readAsBytesSync();
      final name = wrongSum ? 'SHA256SUMS-wrong.txt' : 'SHA256SUMS.txt';
      sums = File('$fx/$name').readAsBytesSync();
      // La firma postcuántica de otras sumas: no vale para estas.
      pq = File('$fx/${badPq != wrongSum ? 'SHA256SUMS-wrong.txt' : 'SHA256SUMS.txt'}.mldsa65.sig').readAsBytesSync();
    } else {
      // Versiones que no se llegan a descargar (iguales o más viejas).
      pkg = tar ?? Uint8List(0);
      sums = Uint8List.fromList(utf8.encode('${'0' * 64}  tupucash-server-$version-linux-x64.tar.gz\n'));
      pq = Uint8List(0);
    }
    final sig = badSig ? sign(sums, CryptoUtils.generateEcKeyPair()) : sign(sums);
    final asked = <String>[];
    final release = jsonEncode({
      'tag_name': 'v$version',
      'body': '## Novedades',
      'html_url': 'javascript:alert(1)',
      'assets': [
        for (final n in [
          'tupucash-server-$version-linux-x64.tar.gz',
          'SHA256SUMS.txt',
          if (!noSig) 'SHA256SUMS.txt.sig',
          if (!noPq) 'SHA256SUMS.txt.mldsa65.sig',
        ])
          {'name': n, 'browser_download_url': (n == hostile ? 'https://192.168.1.1/' : 'https://github.com/$updateRepo/releases/download/v$version/') + n},
      ],
    });
    Future<Uint8List> fetch(Uri u, int max) async {
      asked.add(u.toString());
      if (u.host == 'api.github.com') return Uint8List.fromList(utf8.encode(release));
      final n = u.pathSegments.last;
      if (n == 'SHA256SUMS.txt') return sums;
      if (n == 'SHA256SUMS.txt.sig') return sig;
      if (n == 'SHA256SUMS.txt.mldsa65.sig') return pq;
      return pkg;
    }

    return (fetch: fetch, asked: asked);
  }

  test('versiones', () {
    expect(compareVersions('0.9.8', '0.9.7'), greaterThan(0));
    expect(compareVersions('0.9.5.1', '0.9.5'), greaterThan(0));
    expect(compareVersions('v1.0.0', '0.9.100'), greaterThan(0));
    expect(compareVersions('0.9.7', '0.9.7'), 0);
    expect(compareVersions('0.9.10', '0.9.9'), greaterThan(0));
  });

  test('instala la versión nueva, firmada y con el SHA-256 correcto', () async {
    final g = github('9.9.9');
    final installed = <String>[];
    final u = SelfUpdater(fetch: g.fetch, stateDir: '${dir.path}/state', publicKeyPem: pub, mlDsaPublicKeyPem: pqPub, current: '0.9.7', arch: 'x64', waitEvery: Duration.zero,
        install: (d) async {
      installed.add(File('$d/install.sh').readAsStringSync().trim());
      return 0;
    });
    expect(await u.run(), '9.9.9');
    expect(installed, ['echo instalado']);
    final st = jsonDecode(File('${dir.path}/state/status.json').readAsStringSync());
    expect((st['state'], st['to']), ('done', '9.9.9'));
    expect(Directory('${dir.path}/state/work').existsSync(), isFalse);
  });

  for (final (what, args, msg) in [
    ('firma de otra clave', (badSig: true, wrongSum: false, noSig: false, tamper: false, badPq: false, noPq: false), 'firma'),
    ('sin firma', (badSig: false, wrongSum: false, noSig: true, tamper: false, badPq: false, noPq: false), 'SHA256SUMS.txt.sig'),
    ('firma postcuántica que no es de estas sumas', (badSig: false, wrongSum: false, noSig: false, tamper: false, badPq: true, noPq: false),
      'postcuántica'),
    ('sin firma postcuántica (solo la de siempre)', (badSig: false, wrongSum: false, noSig: false, tamper: false, badPq: false, noPq: true),
      'SHA256SUMS.txt.mldsa65.sig'),
    ('paquete cambiado por el camino', (badSig: false, wrongSum: false, noSig: false, tamper: true, badPq: false, noPq: false), 'SHA-256'),
    ('suma que no es la del paquete', (badSig: false, wrongSum: true, noSig: false, tamper: false, badPq: false, noPq: false), 'SHA-256'),
  ]) {
    test('no instala nada con $what', () async {
      final g = github('9.9.9',
          badSig: args.badSig,
          wrongSum: args.wrongSum,
          noSig: args.noSig,
          badPq: args.badPq,
          noPq: args.noPq,
          tar: args.tamper ? Uint8List.fromList([1, 2, 3]) : null);
      var called = false;
      final u = SelfUpdater(fetch: g.fetch, stateDir: '${dir.path}/state', publicKeyPem: pub, mlDsaPublicKeyPem: pqPub, current: '0.9.7', arch: 'x64', waitEvery: Duration.zero,
          install: (_) async {
        called = true;
        return 0;
      });
      await expectLater(u.run(), throwsA(isA<StateError>().having((e) => e.message, 'message', contains(msg))));
      expect(called, isFalse);
      expect(jsonDecode(File('${dir.path}/state/status.json').readAsStringSync())['state'], 'error');
    });
  }

  test('solo descarga de las versiones del proyecto en GitHub', () async {
    final g = github('9.9.9', hostile: 'SHA256SUMS.txt');
    final u = SelfUpdater(fetch: g.fetch, stateDir: '${dir.path}/state', publicKeyPem: pub, mlDsaPublicKeyPem: pqPub, current: '0.9.7', arch: 'x64', waitEvery: Duration.zero,
        install: (_) async => 0);
    await expectLater(u.run(), throwsA(isA<StateError>()));
    expect(g.asked.where((a) => a.contains('192.168')), isEmpty, reason: 'ni se llega a pedir');
  });

  test('nunca vuelve a una versión igual o más vieja', () async {
    for (final v in ['0.9.7', '0.9.6']) {
      final g = github(v);
      var called = false;
      final u = SelfUpdater(fetch: g.fetch, stateDir: '${dir.path}/state', publicKeyPem: pub, mlDsaPublicKeyPem: pqPub, current: '0.9.7', arch: 'x64', waitEvery: Duration.zero,
          install: (_) async {
        called = true;
        return 0;
      });
      expect(await u.run(), isNull);
      expect(called, isFalse);
      expect(g.asked.length, 1, reason: 'ni se descarga');
    }
  });

  test('la clave pública del proyecto es válida', () {
    expect(() => CryptoUtils.ecPublicKeyFromPem(releasePublicKey), returnsNormally);
    expect(File('deploy/tupucash-release.pub').readAsStringSync().trim(), releasePublicKey.trim(),
        reason: 'la que se publica para comprobar a mano es la misma');
    expect(verifySums(Uint8List.fromList([1]), Uint8List.fromList([1, 2])), isFalse);
    // La postcuántica: también la misma en el código y en deploy/, y es una ML-DSA-65.
    expect(MlDsa65.publicKeyFromPem(releaseMlDsaPublicKey), hasLength(MlDsa65.publicKeyBytes));
    expect(File('deploy/tupucash-release-mldsa65.pub').readAsStringSync().trim(), releaseMlDsaPublicKey.trim());
    expect(verifySumsMlDsa(Uint8List.fromList([1]), Uint8List(MlDsa65.signatureBytes)), isFalse);
  });

  test('panel: comprobar, ver novedades y pedir la actualización solo si se puede', () async {
    final store = Store.memory();
    addTearDown(store.close);
    final g = github('9.9.9');
    final updates = UpdateChecker(dataDir: dir.path, enabled: () => true, fetch: g.fetch, stateDir: '${dir.path}/nostate');
    final admin = AdminApi(store,
        settings: ServerSettings(store), backups: Backups(store, '${dir.path}/b'), updates: updates, dataDir: dir.path,
        hasher: PasswordHasher.fast, secureCookie: false);
    store.addUser('u1', 'ana', PasswordHasher.fast.hash('contraseña1'), admin: true);
    final login = await admin.handler(Request('POST', Uri.parse('http://x/admin/api/login'),
        body: jsonEncode({'username': 'ana', 'password': 'contraseña1'}), headers: {'x-tupucash-admin': '1'}));
    final cookie = login.headers['set-cookie']!.split(';').first;
    Future<(int, Map)> call(String m, String p) async {
      final r = await admin.handler(Request(m, Uri.parse('http://x/admin/api/$p'), headers: {'cookie': cookie, 'x-tupucash-admin': '1'}));
      return (r.statusCode, jsonDecode(await r.readAsString()) as Map);
    }

    var (s, b) = await call('POST', 'update/check');
    expect(s, 200);
    expect((b['latest'], b['available'], b['notes']), ('9.9.9', true, '## Novedades'));
    expect(b['url'], startsWith('https://github.com/'));
    // Sin el servicio de actualización instalado (Docker, a mano…), no se puede pedir.
    (s, b) = await call('POST', 'update/apply');
    expect(s, 409);
    expect(File('${dir.path}/$updateRequestName').existsSync(), isFalse);
  });

  test('recién publicada, aún sin todos sus ficheros: espera y vuelve a mirar (no da error)', () async {
    final g = github('9.9.9');
    var calls = 0;
    final states = <String>[];
    Future<Uint8List> fetch(Uri u, int max) async {
      if (u.host == 'api.github.com' && calls++ < 2) {
        // Las dos primeras veces, la versión aún no trae sus ficheros.
        return Uint8List.fromList(utf8.encode(jsonEncode({'tag_name': 'v9.9.9', 'body': '', 'html_url': '', 'assets': []})));
      }
      return g.fetch(u, max);
    }

    final u = SelfUpdater(
        fetch: fetch,
        stateDir: '${dir.path}/state',
        publicKeyPem: pub,
        mlDsaPublicKeyPem: pqPub,
        current: '0.9.7',
        arch: 'x64',
        waitEvery: const Duration(milliseconds: 5),
        install: (_) async {
          states.add(jsonDecode(File('${dir.path}/state/status.json').readAsStringSync())['state'] as String);
          return 0;
        });
    expect(await u.run(), '9.9.9');
    expect(calls, greaterThanOrEqualTo(3));
  });

  test('si tras esperar sigue sin sus ficheros, entonces sí lo dice', () async {
    Future<Uint8List> fetch(Uri u, int max) async =>
        Uint8List.fromList(utf8.encode(jsonEncode({'tag_name': 'v9.9.9', 'body': '', 'html_url': '', 'assets': []})));
    final u = SelfUpdater(
        fetch: fetch, stateDir: '${dir.path}/state', current: '0.9.7', arch: 'x64', waitEvery: Duration.zero, maxWaits: 2, install: (_) async => 0);
    await expectLater(u.run(), throwsA(isA<StateError>().having((e) => e.message, 'message', contains('no trae'))));
  });
}
