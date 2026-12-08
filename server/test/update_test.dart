import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:basic_utils/basic_utils.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';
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

  /// Un «GitHub» de mentira con la versión [version], su paquete y sus sumas firmadas.
  ({Fetch fetch, List<String> asked}) github(String version,
      {Uint8List? tar, bool badSig = false, bool wrongSum = false, bool noSig = false, String? hostile}) {
    final pkgDir = Directory('${dir.path}/src/tupucash-server-$version-linux-x64')..createSync(recursive: true);
    File('${pkgDir.path}/install.sh').writeAsStringSync('echo instalado');
    final tarFile = '${dir.path}/tupucash-server-$version-linux-x64.tar.gz';
    Process.runSync('tar', ['-czf', tarFile, '-C', '${dir.path}/src', 'tupucash-server-$version-linux-x64']);
    final pkg = tar ?? File(tarFile).readAsBytesSync();
    final sum = wrongSum ? '0' * 64 : sha256Hex(File(tarFile).readAsBytesSync());
    final sums = Uint8List.fromList(utf8.encode('$sum  tupucash-server-$version-linux-x64.tar.gz\n'));
    final sig = badSig ? sign(sums, CryptoUtils.generateEcKeyPair()) : sign(sums);
    final asked = <String>[];
    final release = jsonEncode({
      'tag_name': 'v$version',
      'body': '## Novedades',
      'html_url': 'javascript:alert(1)',
      'assets': [
        for (final n in ['tupucash-server-$version-linux-x64.tar.gz', 'SHA256SUMS.txt', if (!noSig) 'SHA256SUMS.txt.sig'])
          {'name': n, 'browser_download_url': (n == hostile ? 'https://192.168.1.1/' : 'https://github.com/$updateRepo/releases/download/v$version/') + n},
      ],
    });
    Future<Uint8List> fetch(Uri u, int max) async {
      asked.add(u.toString());
      if (u.host == 'api.github.com') return Uint8List.fromList(utf8.encode(release));
      final n = u.pathSegments.last;
      if (n == 'SHA256SUMS.txt') return sums;
      if (n == 'SHA256SUMS.txt.sig') return sig;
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
    final u = SelfUpdater(fetch: g.fetch, stateDir: '${dir.path}/state', publicKeyPem: pub, current: '0.9.7', arch: 'x64',
        install: (d) async {
      installed.add(File('$d/install.sh').readAsStringSync());
      return 0;
    });
    expect(await u.run(), '9.9.9');
    expect(installed, ['echo instalado']);
    final st = jsonDecode(File('${dir.path}/state/status.json').readAsStringSync());
    expect((st['state'], st['to']), ('done', '9.9.9'));
    expect(Directory('${dir.path}/state/work').existsSync(), isFalse);
  });

  for (final (what, args, msg) in [
    ('firma de otra clave', (badSig: true, wrongSum: false, noSig: false, tamper: false), 'firma'),
    ('sin firma', (badSig: false, wrongSum: false, noSig: true, tamper: false), 'SHA256SUMS.txt.sig'),
    ('paquete cambiado por el camino', (badSig: false, wrongSum: false, noSig: false, tamper: true), 'SHA-256'),
    ('suma que no es la del paquete', (badSig: false, wrongSum: true, noSig: false, tamper: false), 'SHA-256'),
  ]) {
    test('no instala nada con $what', () async {
      final g = github('9.9.9',
          badSig: args.badSig, wrongSum: args.wrongSum, noSig: args.noSig, tar: args.tamper ? Uint8List.fromList([1, 2, 3]) : null);
      var called = false;
      final u = SelfUpdater(fetch: g.fetch, stateDir: '${dir.path}/state', publicKeyPem: pub, current: '0.9.7', arch: 'x64',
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
    final u = SelfUpdater(fetch: g.fetch, stateDir: '${dir.path}/state', publicKeyPem: pub, current: '0.9.7', arch: 'x64',
        install: (_) async => 0);
    await expectLater(u.run(), throwsA(isA<StateError>()));
    expect(g.asked.where((a) => a.contains('192.168')), isEmpty, reason: 'ni se llega a pedir');
  });

  test('nunca vuelve a una versión igual o más vieja', () async {
    for (final v in ['0.9.7', '0.9.6']) {
      final g = github(v);
      var called = false;
      final u = SelfUpdater(fetch: g.fetch, stateDir: '${dir.path}/state', publicKeyPem: pub, current: '0.9.7', arch: 'x64',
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
}
