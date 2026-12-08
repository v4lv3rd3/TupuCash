import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tupucash/data/db.dart';
import 'package:tupucash/data/repository.dart';
import 'package:tupucash/data/updates.dart';

Map<String, dynamic> release(String tag) => {
      'tag_name': tag,
      'body': '## Novedades\n- Algo',
      'html_url': 'https://github.com/$updateRepo/releases/tag/$tag',
      'draft': false,
      'prerelease': false,
      'assets': [
        {'name': 'TupuCash-${tag.substring(1)}-arm64.apk', 'browser_download_url': 'https://x/a.apk', 'size': 10, 'digest': 'sha256:${'A' * 64}'},
        {'name': 'TupuCash-${tag.substring(1)}-universal.apk', 'browser_download_url': 'https://x/u.apk', 'size': 30},
      ],
    };

void main() {
  test('la versión de la app coincide con la de pubspec.yaml', () {
    final v = RegExp(r'^version:\s*([0-9.]+)', multiLine: true).firstMatch(File('pubspec.yaml').readAsStringSync())!.group(1);
    // Un arreglo lleva un cuarto número (0.9.9.1) que pubspec no admite: allí va la versión base.
    expect(appVersion == v || appVersion.startsWith('$v.'), isTrue, reason: '$appVersion / $v');
  });

  test('un arreglo de cuatro números es más nuevo que su versión', () {
    expect(compareVersions('0.9.9.1', '0.9.9'), greaterThan(0));
    expect(compareVersions('0.9.10', '0.9.9.1'), greaterThan(0));
    expect(compareVersions('0.9.9', '0.9.9.0'), 0);
  });

  test('comparar versiones', () {
    expect(compareVersions('0.8.10', '0.8.9'), greaterThan(0));
    expect(compareVersions('0.9.0', '0.8.99'), greaterThan(0));
    expect(compareVersions('1.0.0', '1.0.0+5'), 0);
    expect(compareVersions('0.8.7', '0.8.8'), lessThan(0));
    expect(compareVersions('v0.8', '0.8.0'), 0);
  });

  test('elige la APK del procesador del móvil', () {
    final r = AppRelease.fromGitHub(release('v0.8.8'))!;
    expect(r.version, '0.8.8');
    expect(r.apkFor(['arm64-v8a', 'armeabi-v7a'])!.name, contains('arm64'));
    expect(r.apkFor(['x86_64'])!.name, contains('universal'));
    expect(AppRelease.fromGitHub({...release('v0.9.0'), 'prerelease': true}), isNull, reason: 'las de prueba no se ofrecen');
  });

  test('frecuencia, «Ahora no» y «Buscar ahora»', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final repo = Repository(db);
    var calls = 0;
    var latest = release('v0.8.8');
    final u = Updates(repo, current: '0.8.7', fetchLatest: () async {
      calls++;
      return latest;
    });
    final t0 = DateTime(2026, 12, 6, 10);
    var r = await u.check(now: t0);
    expect(r.release?.version, '0.8.8');
    expect(calls, 1);
    // Por defecto, una vez al día: dentro de un rato no se vuelve a consultar, pero se sigue ofreciendo.
    r = await u.check(now: t0.add(const Duration(hours: 2)));
    expect(calls, 1);
    expect(r.release?.version, '0.8.8');
    // «Ahora no»: deja de ofrecerse esa versión… salvo con «Buscar ahora».
    await u.skip('0.8.8');
    expect((await u.check(now: t0.add(const Duration(hours: 3)))).release, isNull);
    expect((await u.check(force: true, now: t0.add(const Duration(hours: 3)))).release?.version, '0.8.8');
    // Sale otra más nueva: sí se avisa.
    latest = release('v0.8.9');
    expect((await u.check(now: t0.add(const Duration(days: 1)))).release?.version, '0.8.9');
    // Nunca: no consulta sola.
    await repo.setPref('updateEvery', 'never');
    final before = calls;
    await u.check(now: t0.add(const Duration(days: 10)));
    expect(calls, before);
    // Ya actualizado: nada que ofrecer.
    final same = Updates(repo, current: '0.8.9', fetchLatest: () async => latest);
    expect((await same.check(force: true)).release, isNull);
    // Sin red: no rompe.
    final offline = Updates(repo, current: '0.8.7', fetchLatest: () async => null);
    expect((await offline.check(force: true)).checked, isFalse);
    await db.close();
  });

  test('SHA-256: el de GitHub, el de SHA256SUMS.txt y la comprobación de la descarga', () async {
    final r = AppRelease.fromGitHub(release('v0.8.8'))!;
    expect(r.apks.first.sha256, 'a' * 64);
    expect(r.apks.last.sha256, isNull);
    final sums = parseSha256Sums('${'b' * 64}  TupuCash-0.8.8-universal.apk\n${'c' * 64} *otro.apk\nbasura\n');
    expect(sums, {'TupuCash-0.8.8-universal.apk': 'b' * 64, 'otro.apk': 'c' * 64});
    final dir = await Directory.systemTemp.createTemp('sha');
    final f = File('${dir.path}/x')..writeAsStringSync('abc');
    expect(await sha256OfFile(f), 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
    // Una descarga servida localmente: la buena pasa; con otro hash, se borra y no se instala.
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      req.response.add('abc'.codeUnits);
      await req.response.close();
    });
    final url = 'http://127.0.0.1:${server.port}/app.apk';
    final ok = await Updates.download((name: 'ok.apk', url: url, size: 3, sha256: null), dir,
        sha256: 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
    expect(ok.existsSync(), isTrue);
    await expectLater(Updates.download((name: 'mal.apk', url: url, size: 3, sha256: 'f' * 64), dir), throwsA(isA<UpdateIntegrityException>()));
    expect(File('${dir.path}/mal.apk').existsSync(), isFalse, reason: 'lo que no coincide se borra');
    await expectLater(Updates.download((name: 'corta.apk', url: url, size: 99, sha256: null), dir), throwsA(isA<UpdateIntegrityException>()));
    await server.close(force: true);
    await dir.delete(recursive: true);
  });
}
