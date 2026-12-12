import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tupucash/data/db.dart';
import 'package:tupucash/data/repository.dart';
import 'package:tupucash/platform/session_store.dart';
import 'package:tupucash/sync/e2e_keyring.dart';
import 'package:tupucash/sync/sync_api.dart';
import 'package:tupucash/sync/sync_db.dart';
import 'package:tupucash/sync/sync_engine.dart';
import 'package:tupucash_core/tupucash_core.dart';
import 'package:tupucash_server/tupucash_server.dart' as srv;

/// Cifrado de extremo a extremo, de punta a punta: un servidor de verdad y varios «móviles».
class Phone {
  final AppDatabase db = AppDatabase(NativeDatabase.memory());
  late final Repository repo = Repository(db);
  late final SyncDb sdb = SyncDb(db);
  final keys = E2eKeyring(MemorySessionStore());
  late SyncSession session;
  late SyncApi api;

  Future<SyncReport> sync() async {
    await api.negotiate();
    await keys.refresh(api, session.userId);
    final r = await SyncEngine(sdb, api, userId: session.userId, node: session.node, keys: keys).run();
    if (await sdb.meta('replaceLocal') == '1') {
      await sdb.dropUnsynced();
      await sdb.setMeta('replaceLocal', '0');
    }
    return r;
  }

  Future<Map<String, List<Map<String, Object?>>>> dump() async => {
        for (final t in sdb.dataTables)
          t: [for (final r in await db.customSelect('SELECT * FROM "$t" ORDER BY id').get()) Map.of(r.data)..remove('clock')],
      };
}

Future<Uint8List> fastMaster(String pw, Uint8List salt, int m, int t, int p) async => E2e.masterKey(pw, salt, memoryKiB: m, iterations: t, lanes: p);

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late Directory dir;
  late ({HttpServer http, HttpServer? admin, String? fingerprint, srv.Store store, srv.Backups backups}) server;
  late Uri base;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('tupu-e2e');
    server = await srv.startServer(srv.ServerConfig(dataDir: dir.path, port: 0, bind: '127.0.0.1', adminAllow: 'off'));
    base = parseServerAddress('127.0.0.1:${server.http.port}');
  });
  tearDown(() async {
    server.backups.cancel();
    await server.http.close(force: true);
    server.store.close();
    dir.deleteSync(recursive: true);
  });

  /// Entra como la app: saca la clave de la contraseña (el servidor no la ve) y abre la clave de la cuenta.
  Future<Phone> signIn(Phone p, String password, {bool setup = false, bool unlock = true}) async {
    final probe = await SyncApi.probe(base);
    final api = SyncApi(base, pin: probe.fingerprint);
    await api.negotiate();
    expect(api.e2e, isTrue);
    final cred = await Credential.derive(api, 'ana', password, fastMaster);
    if (setup) expect(cred.body.keys, ['authKey'], reason: 'la contraseña no sale del móvil');
    final r = setup ? await api.setup('ana', cred.body, 'test') : await api.login('ana', cred.body, 'test');
    p.session = SyncSession.fromLogin(base, probe.fingerprint, r, serverId: probe.serverId);
    p.api = p.session.api();
    await p.sdb.install();
    if (unlock) expect(await p.keys.unlock(p.api..protocol = api.protocol, p.session.userId, cred.master!), isTrue);
    return p;
  }

  String serverDb() => File('${dir.path}/tupucash.sqlite').readAsStringSync(encoding: latin1) +
      (File('${dir.path}/tupucash.sqlite-wal').existsSync() ? File('${dir.path}/tupucash.sqlite-wal').readAsStringSync(encoding: latin1) : '');

  test('cifrar una hucha: el servidor no ve nada; otro móvil la abre con la contraseña; editar y borrar', () async {
    final a = Phone();
    final jar = await a.repo.ensureDefaultJar('es');
    await a.db.customStatement("UPDATE jars SET name = 'Hucha secreta' WHERE id = ?", [jar]);
    final acc = await a.repo.createAccount(jarId: jar, name: 'Cuenta del Banco Raro', group: 'available', currency: 'EUR', openingMinor: 123456, locale: 'es');
    final cat = (await a.db.select(a.db.categories).get()).firstWhere((c) => c.kind == 'expense').id;
    await a.repo.addIncomeExpense(jarId: jar, kind: 'expense', accountId: acc, currency: 'EUR', split: [(cat, 4321)], date: '2026-12-01', note: 'Regalo sorpresa');
    await signIn(a, 'contraseña1', setup: true);
    await a.sdb.enqueueAll();
    expect((await a.sync()).rejected, 0);
    expect(serverDb(), contains('Regalo sorpresa'), reason: 'antes de cifrar, a la vista');
    // Cifrar: se vuelve a subir entera, cifrada (con relojes nuevos el servidor sustituye lo de antes).
    await a.keys.newRecovery(a.api, a.session.userId);
    await a.keys.encryptJar(a.api, jar);
    var r = await a.sync();
    expect(r.rejected, 0);
    expect(a.keys.rekey, isEmpty, reason: 'subida entera');
    // Sin compactar: lo de antes se ha sobrescrito (secure_delete), no se queda en el fichero.
    server.store.db.execute('PRAGMA wal_checkpoint(TRUNCATE)');
    final db = serverDb();
    for (final secret in ['Regalo sorpresa', 'Cuenta del Banco Raro', 'Hucha secreta', '123456', '4321']) {
      expect(db, isNot(contains(secret)), reason: secret);
    }
    expect(srv.Store.open('${dir.path}/tupucash.sqlite').jars().map((j) => (j.name, j.encrypted)), [('', true)]);

    // Otro móvil: entra con la misma contraseña y lo ve igual.
    final b = Phone();
    await b.repo.ensureDefaultJar('es');
    await signIn(b, 'contraseña1');
    await b.sdb.setMeta('replaceLocal', '1');
    r = await b.sync();
    expect(r.skipped, 0);
    expect(await b.dump(), await a.dump());
    // B edita y borra; A lo recibe.
    final t = (await b.db.select(b.db.txns).get()).firstWhere((x) => x.kind == 'expense');
    await b.db.customStatement('UPDATE transactions SET note = ?, updated_at = updated_at + 1000 WHERE id = ?', ['Regalo cambiado', t.id]);
    expect((await b.sync()).rejected, 0);
    await a.sync();
    expect(await a.dump(), await b.dump());
    expect(serverDb(), isNot(contains('Regalo cambiado')));
  });

  test('un móvil sin la clave no escribe nada cifrado en su base; con la contraseña se abre; cambiar la contraseña y recuperar', () async {
    final a = Phone();
    final jar = await a.repo.ensureDefaultJar('es');
    await signIn(a, 'contraseña1', setup: true);
    await a.sdb.enqueueAll();
    await a.sync();
    final rec = await a.keys.newRecovery(a.api, a.session.userId);
    await a.keys.encryptJar(a.api, jar);
    await a.sync();

    // C entró sin abrir la clave (como un móvil que ya estaba conectado antes de actualizar).
    final c = Phone();
    await c.repo.ensureDefaultJar('es');
    await signIn(c, 'contraseña1', unlock: false);
    await c.sdb.setMeta('replaceLocal', '1');
    var r = await c.sync();
    expect(c.keys.state, E2eLock.needsPassword);
    expect(c.keys.locked, {jar});
    for (final rows in (await c.dump()).values) {
      expect(jsonEncode(rows), isNot(contains(E2e.prefix)), reason: 'nada cifrado en la base');
    }
    expect(r.skipped, 0, reason: 'ni se baja: se salta la hucha');
    // Con la contraseña, se abre y se baja.
    final cred = await Credential.derive(c.api, 'ana', 'contraseña1', fastMaster);
    expect(await c.keys.unlock(c.api, c.session.userId, cred.master!), isTrue);
    await c.sync();
    expect(await c.dump(), await a.dump());

    // Un administrador le cambia la contraseña desde el panel: la nueva no abre la clave de la cuenta...
    final user = server.store.userByName('ana')!;
    await srv.Credentials(server.store, srv.Passwords(const srv.PasswordHasher(memoryKiB: 64, iterations: 1)))
        .set(user.id, 'ana', password: 'contraseña nueva', newSalt: true);
    final d = Phone();
    await d.repo.ensureDefaultJar('es');
    await signIn(d, 'contraseña nueva', unlock: false);
    final cred2 = await Credential.derive(d.api, 'ana', 'contraseña nueva', fastMaster);
    expect(await d.keys.unlock(d.api, d.session.userId, cred2.master!), isFalse);
    expect(d.keys.state, E2eLock.needsRecovery);
    // ... la clave de recuperación sí (y queda guardada con la nueva).
    expect(await d.keys.recover(d.api, d.session.userId, E2e.recoveryFromText('${rec.substring(0, 10)}X${rec.substring(11)}') ?? Uint8List(32), cred2.master!), isFalse);
    expect(await d.keys.recover(d.api, d.session.userId, E2e.recoveryFromText(rec)!, cred2.master!), isTrue);
    await d.sdb.setMeta('replaceLocal', '1');
    await d.sync();
    expect(await d.dump(), await a.dump());
    final e = Phone();
    await e.repo.ensureDefaultJar('es');
    await signIn(e, 'contraseña nueva');
    expect(e.keys.state, isNot(E2eLock.needsRecovery), reason: 'ya se abre con la contraseña nueva');
  });

  test('dejar de cifrar: vuelve a estar a la vista; la app de antes no sincroniza mientras haya huchas cifradas', () async {
    final a = Phone();
    final jar = await a.repo.ensureDefaultJar('es');
    await a.db.customStatement("UPDATE jars SET name = 'Hucha visible' WHERE id = ?", [jar]);
    await signIn(a, 'contraseña1', setup: true);
    await a.sdb.enqueueAll();
    await a.sync();
    await a.keys.encryptJar(a.api, jar);
    await a.sync();
    final old = SyncApi(base, pin: server.fingerprint, token: a.session.token)..protocol = 1;
    await expectLater(old.pull({}), throwsA(isA<SyncError>().having((e) => e.code, 'code', 'protocol')));
    // Si la clave desaparece del servidor sin la marca firmada (alguien con el servidor o una sesión robada), los
    // dispositivos no bajan la guardia: lo nuevo se sigue subiendo cifrado.
    server.store.deleteJarKey(jar);
    await a.db.customStatement("UPDATE jars SET name = 'Nombre tras borrar la clave', updated_at = updated_at + 1000 WHERE id = ?", [jar]);
    expect((await a.sync()).rejected, 0);
    expect(a.keys.tampered, {jar});
    expect(a.keys.jars.keys, contains(jar));
    server.store.db.execute('PRAGMA wal_checkpoint(TRUNCATE)');
    expect(serverDb(), isNot(contains('Nombre tras borrar la clave')));
    // Una marca falsa (sin la clave de la cuenta) tampoco vale.
    server.store.setJarKey(jar, jsonEncode({'v': 1, 'disabled': true, 'mac': base64.encode(List.filled(32, 7))}), 'x');
    await a.sync();
    expect(a.keys.tampered, {jar});
    // Volver a ponerla (como al cifrar) para seguir con la prueba.
    await a.keys.encryptJar(a.api, jar);
    await a.sync();
    await a.keys.decryptJar(a.api, jar);
    final r = await a.sync();
    expect(r.rejected, 0);
    expect(a.keys.rekey, isEmpty);
    expect((await old.pull({})).changes.map((c) => c.row.data['name']).whereType<String>(), contains('Nombre tras borrar la clave'));
  });
}
