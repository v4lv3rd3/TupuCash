import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:tupucash_core/tupucash_core.dart';
import 'package:tupucash_server/tupucash_server.dart';

import 'sharing_admin_test.dart' show C, P, ch;

/// Huchas cifradas en el servidor: guarda las claves envueltas sin poder abrirlas, no deja entrar datos a la vista en
/// una hucha cifrada, protege de las apps de antes y no deja compartirlas todavía.
void main() {
  late Directory dir;
  late Store store;
  late Api api;
  late AdminApi admin;
  late C anon;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('tupu-e2e');
    store = Store.open('${dir.path}/tupucash.sqlite');
    final settings = ServerSettings(store);
    api = Api(store, hasher: PasswordHasher.fast, settings: settings);
    admin = AdminApi(store,
        settings: settings, backups: Backups(store, '${dir.path}/b', settings: settings), dataDir: dir.path, hasher: PasswordHasher.fast, secureCookie: false);
    anon = C(api.handler);
  });
  tearDown(() {
    store.close();
    dir.deleteSync(recursive: true);
  });

  Future<C> setupAna() async {
    final (s, b) = await anon.call('POST', '/api/auth/setup', {'username': 'ana', 'password': 'contraseña1'});
    expect(s, 201);
    return C(api.handler, b['token'] as String);
  }

  final t = Hlc(1, 0, 'a');
  final k = E2e.random(32);
  Map<String, Object?> sealed(String table, String id, Map<String, Object?> d) => E2e.encryptRow(k, 'J', table, id, d);

  test('claves envueltas: la de la cuenta y la de cada hucha, solo para su dueño', () async {
    final ana = await setupAna();
    final (s0, _) = await ana.call('POST', '/api/admin/users', {'username': 'luis', 'password': 'contraseña2'});
    expect(s0, 201);
    final luis = await anon.login('luis', 'contraseña2');
    var (s, b) = await ana.call('GET', '/api/me/keys');
    expect((s, b['user']), (200, null));
    expect(b['jars'], isEmpty);
    (s, b) = await ana.call('PUT', '/api/me/keys', {'data': {'v': 1, 'pw': 'xxx', 'rec': 'yyy'}});
    expect(s, 200);
    (s, b) = await ana.call('PUT', '/api/me/keys', {'data': {'x': 'a' * (Api.maxKeyBytes + 1)}});
    expect(s, 413);
    // Una hucha que aún no existe: pasa a ser suya.
    (s, b) = await ana.call('PUT', '/api/jars/J/key', {'data': {'v': 1, 'wrapped': {'u': 'zzz'}}});
    expect(s, 200, reason: '$b');
    expect(store.roleIn('J', store.userByName('ana')!.id).role, 'owner');
    (s, b) = await ana.call('GET', '/api/me/keys');
    expect(b['user'], {'v': 1, 'pw': 'xxx', 'rec': 'yyy'});
    expect((b['jars'] as Map).keys, ['J']);
    // Otro no la ve ni la cambia.
    (s, b) = await luis.call('GET', '/api/me/keys');
    expect(b['jars'], {});
    (s, b) = await luis.call('PUT', '/api/jars/J/key', {'data': {'v': 1}});
    expect(s, 403);
    (s, b) = await luis.call('DELETE', '/api/jars/J/key');
    expect(s, 404, reason: 'como en el resto de lo que solo puede hacer el propietario');
  });

  test('hucha cifrada: solo entran valores cifrados; las apps de antes, a actualizarse; se puede saltar una hucha', () async {
    final ana = await setupAna();
    await ana.push([ch(Scope.jar('J'), 'jars', 'J', {'name': 'Casa'}, t)]);
    // La app de antes (protocolo 1) sincroniza mientras no haya huchas cifradas.
    var (s, b) = await ana.call('POST', '/api/sync/pull', {'protocol': 1, 'cursors': {}});
    expect(s, 200);
    (s, b) = await ana.call('PUT', '/api/jars/J/key', {'data': {'v': 1}});
    expect(s, 200);
    final r = await ana.push([
      ch(Scope.jar('J'), 'transactions', 'T1', {'amount': 5, 'note': 'a la vista'}, Hlc(2, 0, 'a')),
      SyncChange(
          scope: Scope.jar('J'),
          table: 'transactions',
          id: 'T2',
          row: SyncRow(sealed('transactions', 'T2', {'id': 'T2', 'jar_id': 'J', 'amount': 7, 'deleted_at': null}), {
            for (final f in ['id', 'jar_id', 'amount', 'deleted_at']) f: Hlc(2, 0, 'a').toString(),
          })),
    ]);
    expect(r['accepted'], 1);
    expect([for (final x in r['rejected'] as List) x['reason']], ['not_encrypted']);
    expect(File('${dir.path}/tupucash.sqlite').readAsStringSync(encoding: latin1), isNot(contains('a la vista')));
    // Ahora la app de antes no puede sincronizar (ni bajar ni subir).
    (s, b) = await ana.call('POST', '/api/sync/pull', {'protocol': 1, 'cursors': {}});
    expect((s, b['error']), (426, 'protocol'));
    (s, b) = await ana.call('POST', '/api/sync/push', {'protocol': 1, 'changes': []});
    expect(s, 426);
    // La de ahora sí; y si aún no puede abrir la hucha, la salta sin perder su sitio (ni dejar de verla).
    (s, b) = await ana.call('POST', '/api/sync/pull', {'protocol': 2, 'cursors': {}, 'skip': [Scope.jar('J')]});
    expect(s, 200);
    expect(b['changes'], isEmpty);
    expect(b['scopes'], contains(Scope.jar('J')));
    expect((b['cursors'] as Map)[Scope.jar('J')], 0);
    (s, b) = await ana.call('POST', '/api/sync/pull', {'protocol': 2, 'cursors': {}});
    expect([for (final c in b['changes'] as List) c['id']], containsAll(['J', 'T2']));
    // Quitar el cifrado (la app ya ha subido todo sin cifrar): se aceptan otra vez valores a la vista.
    (s, b) = await ana.call('DELETE', '/api/jars/J/key');
    expect(s, 200);
    expect((await ana.push([ch(Scope.jar('J'), 'transactions', 'T3', {'amount': 1}, Hlc(3, 0, 'a'))]))['accepted'], 1);
  });

  test('fase 4: una compartida se puede cifrar y a una cifrada se invita; claves públicas solo entre compañeros; el panel no ve el nombre', () async {
    final ana = await setupAna();
    await ana.call('POST', '/api/admin/users', {'username': 'luis', 'password': 'contraseña2'});
    await ana.call('POST', '/api/admin/users', {'username': 'marta', 'password': 'contraseña3'});
    final luis = await anon.login('luis', 'contraseña2');
    final marta = await anon.login('marta', 'contraseña3');
    await ana.push([ch(Scope.jar('J'), 'jars', 'J', {'name': 'Casa'}, t), ch(Scope.jar('S'), 'jars', 'S', {'name': 'Viaje'}, t)]);
    var (s, b) = await ana.call('POST', '/api/jars/S/members', {'username': 'luis', 'role': 'editor'});
    expect(s, 201);
    (s, b) = await ana.call('PUT', '/api/jars/S/key', {'data': {'v': 2}});
    expect(s, 200, reason: 'una compartida ya se puede cifrar');
    (s, b) = await luis.call('PUT', '/api/jars/S/key', {'data': {'v': 2}});
    expect(s, 403, reason: 'solo el propietario');
    // Claves públicas.
    (s, b) = await ana.call('PUT', '/api/me/pubkey', {'data': {'x': 'AAA', 'k': 'BBB'}});
    expect(s, 200);
    await luis.call('PUT', '/api/me/pubkey', {'data': {'x': 'LLL', 'k': 'MMM'}});
    await marta.call('PUT', '/api/me/pubkey', {'data': {'x': 'TTT', 'k': 'UUU'}});
    (s, b) = await ana.call('PUT', '/api/me/pubkey', {'data': {'x': 'a' * 5000, 'k': 'b'}});
    expect(s, 413);
    (s, b) = await ana.call('GET', '/api/me/keys');
    final anaId = await ana.myId(), luisId = await luis.myId(), martaId = await marta.myId();
    expect((b['pubs'] as Map).keys.toSet(), {anaId, luisId}, reason: 'la suya y la de quien comparte una hucha con ella; no la de marta');
    expect((b['pubs'] as Map).containsKey(martaId), isFalse);
    expect((b['members'] as Map)['S'], unorderedEquals([anaId, luisId]));
    // A una cifrada se invita y se añade.
    (s, b) = await ana.call('PUT', '/api/jars/J/key', {'data': {'v': 2}});
    final inv = (await ana.call('POST', '/api/invites', {'kind': 'jar', 'jarId': 'J', 'role': 'viewer'}));
    expect(inv.$1, 201);
    (s, b) = await marta.call('POST', '/api/invites/redeem', {'code': inv.$2['code']});
    expect(s, 200);
    (s, b) = await marta.call('GET', '/api/me/keys');
    expect((b['jars'] as Map).keys, contains('J'), reason: 've la clave (envuelta) de la hucha a la que ha entrado');
    expect((b['pubs'] as Map).keys, contains(anaId));
    await ana.push([
      SyncChange(scope: Scope.jar('J'), table: 'jars', id: 'J', row: SyncRow(E2e.encryptRow(k, 'J', 'jars', 'J', {'id': 'J', 'name': 'Casa'}), {'id': Hlc(5, 0, 'a').toString(), 'name': Hlc(5, 0, 'a').toString()})),
    ]);
    final p = P(admin.handler);
    await p.call('POST', '/admin/api/login', {'username': 'ana', 'password': 'contraseña1'});
    (s, b) = await p.call('GET', '/admin/api/jars');
    final j = (b['jars'] as List).cast<Map>().firstWhere((x) => x['id'] == 'J');
    expect((j['name'], j['encrypted']), ('', true));
    (s, b) = await p.call('GET', '/admin/api/users');
    expect((b['users'] as List).cast<Map>().firstWhere((u) => u['username'] == 'ana')['encryption'], isTrue);
  });
}
