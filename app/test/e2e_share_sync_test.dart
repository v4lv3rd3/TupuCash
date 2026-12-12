import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:tupucash/sync/e2e_keyring.dart';
import 'package:tupucash/sync/sync_api.dart';
import 'package:tupucash/sync/sync_engine.dart';
import 'package:tupucash_core/tupucash_core.dart';
import 'package:tupucash_server/tupucash_server.dart' as srv;

import 'e2e_sync_test.dart' show Phone, fastMaster;

/// Huchas compartidas cifradas (fase 4), de punta a punta: tres personas, un servidor de verdad.
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late Directory dir;
  late ({HttpServer http, HttpServer? admin, String? fingerprint, srv.Store store, srv.Backups backups}) server;
  late Uri base;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('tupu-share');
    server = await srv.startServer(srv.ServerConfig(dataDir: dir.path, port: 0, bind: '127.0.0.1', adminAllow: 'off'));
    base = parseServerAddress('127.0.0.1:${server.http.port}');
  });
  tearDown(() async {
    server.backups.cancel();
    await server.http.close(force: true);
    server.store.close();
    dir.deleteSync(recursive: true);
  });

  Future<Phone> signIn(String user, String password, {bool setup = false, bool unlock = true}) async {
    final p = Phone();
    await p.repo.ensureDefaultJar('es');
    final api = SyncApi(base, pin: server.fingerprint);
    await api.negotiate();
    final cred = await Credential.derive(api, user, password, fastMaster);
    final r = setup ? await api.setup(user, cred.body, 'test') : await api.login(user, cred.body, 'test');
    p.session = SyncSession.fromLogin(base, server.fingerprint, r);
    p.api = p.session.api()..protocol = api.protocol;
    await p.sdb.install();
    await p.sdb.enqueueAll();
    if (unlock) expect(await p.keys.unlock(p.api, p.session.userId, cred.master!), isTrue);
    return p;
  }

  Future<List<Map<String, Object?>>> rowsOf(Phone p, String jar) async => [
        for (final t in p.sdb.dataTables)
          for (final r in await p.db.customSelect('SELECT * FROM "$t" WHERE ${t == 'jars' ? 'id' : 'jar_id'} = ? ORDER BY id', variables: [Variable(jar)]).get())
            Map.of(r.data)..remove('clock'),
      ];

  String serverDb() {
    server.store.db.execute('PRAGMA wal_checkpoint(TRUNCATE)');
    return File('${dir.path}/tupucash.sqlite').readAsStringSync(encoding: latin1);
  }

  test('compartida cifrada: dar la clave, miembro que llega sin clave, quitar a alguien (clave nueva) y clave pública cambiada', () async {
    final ana = await signIn('ana', 'contraseña1', setup: true);
    final adminApi = ana.api;
    await adminApi.call('POST', '/api/admin/users', {'username': 'luis', 'password': 'contraseña2'});
    await adminApi.call('POST', '/api/admin/users', {'username': 'marta', 'password': 'contraseña3'});
    final jar = await ana.repo.createJar('Viaje a Japón', locale: 'es');
    await ana.sync();
    await ana.api.call('POST', '/api/jars/$jar/members', {'username': 'luis', 'role': 'editor'});

    // Luis entra y activa el cifrado (publica su clave pública).
    final luis = await signIn('luis', 'contraseña2');
    await luis.sync();
    // Ana cifra la compartida: la clave va envuelta para ella y para Luis.
    await ana.keys.newRecovery(ana.api, ana.session.userId);
    await ana.keys.encryptJar(ana.api, jar);
    expect((await ana.sync()).rejected, 0);
    expect(serverDb(), isNot(contains('Viaje a Japón')));
    var r = await luis.sync();
    expect(luis.keys.jars.keys, contains(jar));
    expect(r.skipped, 0);
    expect(await rowsOf(luis, jar), await rowsOf(ana, jar));
    // Luis edita (cifrado con la misma clave) y Ana lo recibe.
    await luis.db.customStatement("UPDATE jars SET name = 'Viaje a Japón y Corea', updated_at = updated_at + 1000 WHERE id = ?", [jar]);
    expect((await luis.sync()).rejected, 0);
    await ana.sync();
    expect((await rowsOf(ana, jar)).first['name'], 'Viaje a Japón y Corea');
    expect(serverDb(), isNot(contains('Corea')));

    // Marta entra con una invitación sin haber activado el cifrado: la ve cerrada.
    final code = (await ana.api.call('POST', '/api/invites', {'kind': 'jar', 'jarId': jar, 'role': 'viewer'}))['code'] as String;
    final marta = await signIn('marta', 'contraseña3', unlock: false);
    await marta.api.call('POST', '/api/invites/redeem', {'code': code});
    await marta.sync();
    expect(marta.keys.locked, contains(jar));
    expect(await rowsOf(marta, jar), isEmpty);
    await ana.sync();
    expect(ana.keys.waiting[jar], {marta.session.userId}, reason: 'esperando a que active el cifrado');
    // Marta lo activa; en la siguiente vuelta de Ana, recibe la clave.
    final cm = await Credential.derive(marta.api, 'marta', 'contraseña3', fastMaster);
    await marta.keys.unlock(marta.api, marta.session.userId, cm.master!);
    await ana.sync();
    expect(ana.keys.waiting[jar], isNull);
    await marta.sync();
    expect(marta.keys.jars.keys, contains(jar));
    expect(await rowsOf(marta, jar), await rowsOf(ana, jar));

    // Ana quita a Luis: clave nueva y la hucha se vuelve a subir con ella. Luis ya no puede leer lo nuevo.
    final oldKey = luis.keys.jars[jar]!;
    await ana.api.call('DELETE', '/api/jars/$jar/members/${luis.session.userId}');
    await ana.sync();
    expect(ana.keys.rekey, isEmpty, reason: 'subida entera con la clave nueva');
    final newKey = ana.keys.jars[jar]!;
    expect(newKey, isNot(oldKey));
    await ana.db.customStatement("UPDATE jars SET name = 'Solo para Ana y Marta', updated_at = updated_at + 5000 WHERE id = ?", [jar]);
    await ana.sync();
    final row = server.store.db.select("SELECT data FROM rows WHERE tbl = 'jars' AND id = ?", [jar]).single['data'] as String;
    final data = (jsonDecode(row) as Map).cast<String, Object?>();
    expect(() => E2e.decryptRow(oldKey, jar, 'jars', jar, data), throwsA(isA<E2eError>()), reason: 'la clave vieja no abre lo nuevo');
    expect(E2e.decryptRow(newKey, jar, 'jars', jar, data)['name'], 'Solo para Ana y Marta');
    await marta.sync();
    expect((await rowsOf(marta, jar)).first['name'], 'Solo para Ana y Marta', reason: 'Marta sigue leyendo (recibe la clave nueva)');

    // El servidor cambia la clave pública de Marta por otra: Ana no se la acepta (fijada la primera vez).
    final fake = await ShareKeys.fromAccount(E2e.random(32));
    server.store.setUserPub(marta.session.userId, jsonEncode(fake.public));
    await ana.sync();
    expect(ana.keys.keyChanged, contains(marta.session.userId));
  });
}
