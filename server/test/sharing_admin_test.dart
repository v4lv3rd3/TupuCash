import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:test/test.dart';
import 'package:tupucash_core/tupucash_core.dart';
import 'package:tupucash_server/tupucash_server.dart';

/// Cliente de la API de sincronización (token de dispositivo), sin red.
class C {
  final Handler h;
  String? token;
  C(this.h, [this.token]);

  Future<(int, Map<String, dynamic>)> call(String method, String path, [Object? body]) async {
    final r = await h(Request(method, Uri.parse('http://x$path'),
        body: body == null ? null : jsonEncode(body),
        headers: {if (token != null) 'authorization': 'Bearer $token', 'content-type': 'application/json'}));
    final text = await r.readAsString();
    return (r.statusCode, text.startsWith('{') ? jsonDecode(text) as Map<String, dynamic> : <String, dynamic>{});
  }

  Future<C> login(String u, String p) async {
    final (s, b) = await call('POST', '/api/auth/login', {'username': u, 'password': p, 'device': {'name': 'móvil', 'platform': 'android'}});
    expect(s, 200, reason: '$b');
    return C(h, b['token'] as String);
  }

  Future<Map<String, dynamic>> push(List<SyncChange> cs) async =>
      (await call('POST', '/api/sync/push', {'protocol': syncProtocolVersion, 'changes': [for (final c in cs) c.toJson()]})).$2;

  Future<Map<String, dynamic>> pull() async => (await call('POST', '/api/sync/pull', {'protocol': syncProtocolVersion, 'cursors': {}})).$2;

  Future<String> myId() async => (await call('GET', '/api/me')).$2['user']['id'] as String;
}

/// Cliente del panel: guarda la cookie de sesión y manda la cabecera propia.
class P {
  final Handler h;
  String? cookie;
  bool csrf = true;
  P(this.h);

  Future<(int, Map<String, dynamic>)> call(String method, String path, [Object? body]) async {
    final r = await h(Request(method, Uri.parse('http://x$path'),
        body: body == null ? null : (body is List<int> ? body : jsonEncode(body)),
        headers: {
          if (cookie != null) 'cookie': '${AdminApi.cookieName}=$cookie',
          if (csrf) AdminApi.csrfHeader: '1',
          'content-type': 'application/json',
        }));
    final set = r.headers['set-cookie'];
    if (set != null && set.startsWith('${AdminApi.cookieName}=')) {
      final v = set.substring(AdminApi.cookieName.length + 1).split(';').first;
      cookie = v.isEmpty ? null : v;
    }
    final text = await r.readAsString();
    return (r.statusCode, text.startsWith('{') ? jsonDecode(text) as Map<String, dynamic> : <String, dynamic>{'raw': text});
  }
}

SyncChange ch(String scope, String table, String id, Map<String, Object?> data, Hlc clock) {
  // Como la app: cada fila de una hucha dice de cuál es.
  final d = {if (Scope.isJar(scope) && table != 'jars') 'jar_id': Scope.idOf(scope), ...data};
  return SyncChange(scope: scope, table: table, id: id, row: SyncRow(d, {for (final k in d.keys) k: clock.toString()}));
}

void main() {
  late Directory dir;
  late Store store;
  late Api api;
  late AdminApi admin;
  late C anon;
  late Backups backups;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('tupu-share');
    store = Store.open('${dir.path}/tupucash.sqlite');
    final settings = ServerSettings(store);
    api = Api(store, hasher: PasswordHasher.fast, settings: settings);
    backups = Backups(store, '${dir.path}/backups', settings: settings);
    admin = AdminApi(store, settings: settings, backups: backups, dataDir: dir.path, hasher: PasswordHasher.fast, secureCookie: false);
    anon = C(api.handler);
  });
  tearDown(() {
    store.close();
    dir.deleteSync(recursive: true);
  });

  Future<C> setupAna() async {
    final (s, b) = await anon.call('POST', '/api/auth/setup', {'username': 'ana', 'password': 'contraseña1'});
    expect(s, 201, reason: '$b');
    return C(api.handler, b['token'] as String);
  }

  Future<C> user(C adminClient, String name) async {
    final (s, b) = await adminClient.call('POST', '/api/admin/users', {'username': name, 'password': 'contraseña2'});
    expect(s, 201, reason: '$b');
    return anon.login(name, 'contraseña2');
  }

  final t = Hlc(1, 0, 'a');

  test('compartir una hucha: lector, editor, invitación, pasar la propiedad, salir y quitar', () async {
    final ana = await setupAna();
    final luis = await user(ana, 'luis');
    final marta = await user(ana, 'marta');
    final luisId = await luis.myId(), anaId = await ana.myId(), martaId = await marta.myId();
    await ana.push([ch(Scope.jar('J'), 'jars', 'J', {'name': 'Casa'}, t), ch(Scope.jar('J'), 'transactions', 'T1', {'amount': 5}, t)]);

    // Solo el propietario añade miembros; Luis entra como lector.
    var (s, b) = await luis.call('POST', '/api/jars/J/members', {'username': 'luis', 'role': 'editor'});
    expect(s, 404, reason: 'quien no es miembro no ve la hucha');
    (s, b) = await ana.call('POST', '/api/jars/J/members', {'username': 'luis', 'role': 'viewer'});
    expect(s, 201, reason: '$b');
    (s, b) = await ana.call('POST', '/api/jars/J/members', {'username': 'nadie', 'role': 'viewer'});
    expect(s, 404);
    (s, b) = await ana.call('POST', '/api/jars/J/members', {'username': 'luis', 'role': 'viewer'});
    expect(s, 409);

    // Luis la baja entera y, como lector, no puede escribir.
    final p = await luis.pull();
    expect([for (final c in p['changes'] as List) c['id']], containsAll(['J', 'T1']));
    var r = await luis.push([ch(Scope.jar('J'), 'transactions', 'T2', {'amount': 1}, t)]);
    expect([for (final x in r['rejected'] as List) x['reason']], ['read_only']);

    // /api/me: la hucha con su rol y sus miembros.
    final me = (await luis.call('GET', '/api/me')).$2;
    final jar = (me['jars'] as List).single as Map;
    expect(jar['role'], 'viewer');
    expect([for (final m in jar['members'] as List) '${m['username']}:${m['role']}'], ['ana:owner', 'luis:viewer']);

    // Pasa a editor y ya puede.
    (s, b) = await ana.call('PATCH', '/api/jars/J/members/$luisId', {'role': 'editor'});
    expect(s, 200);
    r = await luis.push([ch(Scope.jar('J'), 'transactions', 'T2', {'amount': 1}, t)]);
    expect(r['accepted'], 1);
    (s, b) = await luis.call('PATCH', '/api/jars/J/members/$anaId', {'role': 'viewer'});
    expect(s, 403, reason: 'un editor no gestiona miembros');

    // Marta entra con un código del propietario (un solo uso).
    (s, b) = await luis.call('POST', '/api/invites', {'kind': 'jar', 'jarId': 'J', 'role': 'viewer'});
    expect(s, 403, reason: 'solo el propietario invita');
    (s, b) = await ana.call('POST', '/api/invites', {'kind': 'jar', 'jarId': 'J', 'role': 'viewer'});
    expect(s, 201);
    final code = b['code'] as String;
    expect(code.length, 8);
    (s, b) = await marta.call('POST', '/api/invites/redeem', {'code': '${code.substring(0, 4).toLowerCase()}-${code.substring(4)}'});
    expect(s, 200, reason: 'el código vale en minúsculas y con guion: $b');
    expect((b['role'], b['name']), ('viewer', 'Casa'));
    (s, b) = await luis.call('POST', '/api/invites/redeem', {'code': code});
    expect(s, 404, reason: 'ya se ha usado');

    // El propietario no puede salir sin pasarla; la pasa a Luis y queda como editor.
    (s, b) = await ana.call('POST', '/api/jars/J/leave');
    expect(s, 409);
    (s, b) = await ana.call('POST', '/api/jars/J/owner', {'userId': luisId});
    expect(s, 200);
    expect({for (final m in b['members'] as List) m['username']: m['role']}, {'luis': 'owner', 'ana': 'editor', 'marta': 'viewer'});
    (s, b) = await ana.call('POST', '/api/jars/J/leave');
    expect(s, 200);
    expect((await ana.pull())['scopes'], isNot(contains(Scope.jar('J'))), reason: 'ya no le baja');

    // Luis quita a Marta: deja de verla.
    (s, b) = await luis.call('DELETE', '/api/jars/J/members/$martaId');
    expect(s, 200);
    expect((await marta.pull())['scopes'], isNot(contains(Scope.jar('J'))));
    (s, b) = await luis.call('DELETE', '/api/jars/J/members/$luisId');
    expect(s, 409, reason: 'el propietario no se quita a sí mismo');
  });

  test('alta con código de invitación aunque el registro esté cerrado, y entra en la hucha', () async {
    final ana = await setupAna();
    await ana.push([ch(Scope.jar('J'), 'jars', 'J', {'name': 'Casa'}, t)]);
    var (s, b) = await anon.call('POST', '/api/auth/register', {'username': 'pepe', 'password': 'contraseña3'});
    expect(s, 403, reason: 'registro cerrado');
    (s, b) = await ana.call('POST', '/api/invites', {'kind': 'signup', 'jarId': 'J', 'role': 'editor'});
    expect(s, 201);
    final code = b['code'] as String;
    (s, b) = await anon.call('POST', '/api/auth/register', {'username': 'pepe', 'password': 'contraseña3', 'invite': 'XXXXXXXX'});
    expect(s, 403);
    (s, b) = await anon.call('POST', '/api/auth/register', {'username': 'pepe', 'password': 'contraseña3', 'invite': code});
    expect(s, 201, reason: '$b');
    final pepe = C(api.handler, b['token'] as String);
    expect(((await pepe.call('GET', '/api/me')).$2['jars'] as List).single['role'], 'editor');
    (s, b) = await anon.call('POST', '/api/auth/register', {'username': 'otro', 'password': 'contraseña3', 'invite': code});
    expect(s, 403, reason: 'un solo uso');
  });

  test('panel: acceso solo de administradores, con su cabecera, y registro de lo que se hace', () async {
    final ana = await setupAna();
    await user(ana, 'luis');
    final p = P(admin.handler);
    var (s, b) = await p.call('GET', '/admin/api/summary');
    expect(s, 401);
    (s, b) = await p.call('POST', '/admin/api/login', {'username': 'luis', 'password': 'contraseña2'});
    expect(s, 401, reason: 'no es administrador: mismo error que una contraseña mala');
    p.csrf = false;
    (s, b) = await p.call('POST', '/admin/api/login', {'username': 'ana', 'password': 'contraseña1'});
    expect(s, 403, reason: 'sin la cabecera propia no');
    p.csrf = true;
    (s, b) = await p.call('POST', '/admin/api/login', {'username': 'ana', 'password': 'contraseña1'});
    expect(s, 200);
    expect(p.cookie, isNotNull);
    (s, b) = await p.call('GET', '/admin/api/summary');
    expect((s, b['users'], b['admins'], b['version']), (200, 2, 1, serverVersion));

    // Crear, editar y la protección del último administrador.
    (s, b) = await p.call('POST', '/admin/api/users', {'username': 'marta', 'password': 'contraseña4', 'displayName': 'Marta'});
    expect(s, 201);
    final martaId = b['user']['id'] as String;
    final anaId = (await ana.myId());
    (s, b) = await p.call('PATCH', '/admin/api/users/$anaId', {'isAdmin': false});
    expect(s, 409, reason: 'último administrador');
    (s, b) = await p.call('PATCH', '/admin/api/users/$martaId', {'isAdmin': true, 'displayName': 'Marta G.'});
    expect((s, b['user']['isAdmin'], b['user']['displayName']), (200, true, 'Marta G.'));

    // Sin la cabecera, nada que cambie algo (aunque tenga la cookie).
    p.csrf = false;
    (s, b) = await p.call('DELETE', '/admin/api/users/$martaId');
    expect(s, 403);
    p.csrf = true;

    final audit = (await p.call('GET', '/admin/api/audit')).$2['audit'] as List;
    expect([for (final a in audit) a['action']], containsAll(['login', 'user.create', 'user.edit']));
    expect(jsonEncode(audit), isNot(contains('contraseña4')), reason: 'sin contraseñas');

    (s, b) = await p.call('POST', '/admin/api/logout');
    expect(p.cookie, isNull);
    (s, b) = await p.call('GET', '/admin/api/summary');
    expect(s, 401);
  });

  test('panel: borrar un usuario pasa sus huchas compartidas y borra las que solo son suyas', () async {
    final ana = await setupAna();
    final luis = await user(ana, 'luis');
    await user(ana, 'marta');
    final luisId = await luis.myId();
    await luis.push([ch(Scope.jar('A'), 'jars', 'A', {'name': 'Compartida'}, t), ch(Scope.jar('B'), 'jars', 'B', {'name': 'Solo mía'}, t)]);
    await luis.call('POST', '/api/jars/A/members', {'username': 'ana', 'role': 'viewer'});
    await luis.call('POST', '/api/jars/A/members', {'username': 'marta', 'role': 'editor'});
    final p = P(admin.handler);
    await p.call('POST', '/admin/api/login', {'username': 'ana', 'password': 'contraseña1'});
    var (s, b) = await p.call('GET', '/admin/api/users/$luisId/impact');
    expect([for (final j in b['shared'] as List) j['name']], ['Compartida']);
    expect([for (final j in b['deleted'] as List) j['name']], ['Solo mía']);
    (s, b) = await p.call('DELETE', '/admin/api/users/$luisId', {});
    expect(s, 200);
    final jars = (await p.call('GET', '/admin/api/jars')).$2['jars'] as List;
    final a = jars.single as Map;
    expect(a['name'], 'Compartida');
    expect({for (final m in a['members'] as List) m['username']: m['role']}, {'marta': 'owner', 'ana': 'viewer'},
        reason: 'por defecto pasa al editor más antiguo');
    expect(store.row(Scope.jar('B'), 'jars', 'B'), isNull, reason: 'la hucha solo suya se borra del servidor');
    expect(store.userByName('luis'), isNull);
  });

  test('panel: ajustes con el entorno mandando, invitaciones y registro abierto al momento', () async {
    final ana = await setupAna();
    final p = P(admin.handler);
    await p.call('POST', '/admin/api/login', {'username': 'ana', 'password': 'contraseña1'});
    var (s, b) = await p.call('PUT', '/admin/api/settings', {'registration': '1', 'backup_keep': '30'});
    expect(s, 200);
    (s, b) = await anon.call('POST', '/api/auth/register', {'username': 'pepe', 'password': 'contraseña3'});
    expect(s, 201, reason: 'el registro se abre sin reiniciar');
    expect(backups.keep, 30);
    (s, b) = await p.call('PUT', '/admin/api/settings', {'backup_hour': '25'});
    expect(s, 400);
    // Bajar cuántas copias se guardan borra al momento las automáticas que sobran (las demás no se tocan).
    Directory('${dir.path}/backups').createSync(recursive: true);
    for (final d in ['01', '02', '03', '04']) {
      File('${dir.path}/backups/tupucash-202612$d-030000.sqlite').writeAsStringSync('x');
    }
    File('${dir.path}/backups/subida.sqlite').writeAsStringSync('x');
    (s, b) = await p.call('PUT', '/admin/api/settings', {'backup_keep': '2'});
    expect(s, 200);
    expect([for (final f in backups.list()) f.uri.pathSegments.last], ['tupucash-20261203-030000.sqlite', 'tupucash-20261204-030000.sqlite']);
    expect(File('${dir.path}/backups/subida.sqlite').existsSync(), isTrue);
    // Lo del entorno es solo el valor inicial: en cuanto se cambia en el panel, manda el panel.
    store.setSetting('log', null);
    final env = AdminApi(store, settings: ServerSettings(store, fixed: {'log': 'debug'}), backups: backups, dataDir: dir.path, hasher: PasswordHasher.fast);
    final p2 = P(env.handler);
    await p2.call('POST', '/admin/api/login', {'username': 'ana', 'password': 'contraseña1'});
    (s, b) = await p2.call('GET', '/admin/api/settings');
    expect(b['settings']['log'], {'value': 'debug', 'fromEnv': true});
    (s, b) = await p2.call('PUT', '/admin/api/settings', {'log': 'info'});
    expect(s, 200);
    expect(b['settings']['log'], {'value': 'info', 'fromEnv': false}, reason: 'manda el panel');

    await ana.push([ch(Scope.jar('J'), 'jars', 'J', {'name': 'Casa'}, t)]);
    (s, b) = await p.call('POST', '/admin/api/invites', {'kind': 'jar', 'jarId': 'J', 'role': 'viewer', 'days': 2});
    expect(s, 201);
    final code = b['code'] as String;
    var list = (await p.call('GET', '/admin/api/invites')).$2['invites'] as List;
    expect((list.single['state'], list.single['jarName'], list.single['role']), ('active', 'Casa', 'viewer'));
    await p.call('DELETE', '/admin/api/invites/$code');
    list = (await p.call('GET', '/admin/api/invites')).$2['invites'] as List;
    expect(list.single['state'], 'cancelled');
  });

  test('panel: recuperar una copia en caliente conserva la sesión, el id del servidor y cambia la época', () async {
    final ana = await setupAna();
    await ana.push([ch(Scope.jar('J'), 'jars', 'J', {'name': 'Antes'}, t)]);
    final p = P(admin.handler);
    await p.call('POST', '/admin/api/login', {'username': 'ana', 'password': 'contraseña1'});
    var (s, b) = await p.call('POST', '/admin/api/backups');
    expect(s, 201);
    final name = b['name'] as String;
    await ana.push([ch(Scope.jar('J'), 'jars', 'J', {'name': 'Después'}, Hlc(2, 0, 'a'))]);
    await p.call('PUT', '/admin/api/settings', {'backup_keep': '20'});
    final id = store.serverId, epoch = store.epoch;
    (s, b) = await p.call('POST', '/admin/api/backups/$name/restore');
    expect(s, 200, reason: '$b');
    expect(store.jarName('J'), 'Antes');
    expect(store.serverId, id);
    expect(store.epoch, isNot(epoch));
    expect(store.setting('backup_keep'), '20', reason: 'la configuración no vuelve atrás');
    (s, b) = await p.call('GET', '/admin/api/summary');
    expect(s, 200, reason: 'la sesión del panel sigue');
    final all = (await p.call('GET', '/admin/api/backups')).$2['backups'] as List;
    expect([for (final x in all) x['kind']], containsAll(['auto', 'before_restore']));
    // Subir algo que no es una copia: rechazado y no se guarda.
    (s, b) = await p.call('POST', '/admin/api/backups/upload', utf8.encode('no soy una copia'));
    expect(s, 400);
    expect(backups.all().where((x) => x.kind == 'upload'), isEmpty);
    (s, b) = await p.call('GET', '/admin/api/backups/..%2Ftupucash.sqlite');
    expect(s, 404, reason: 'nada fuera de la carpeta de copias');
  });

  test('panel: borrar una hucha compacta la base (el fichero encoge) y se puede compactar a mano', () async {
    final ana = await setupAna();
    await ana.push([ch(Scope.jar('J'), 'jars', 'J', {'name': 'Grande'}, t)]);
    final rows = [for (var i = 0; i < 3000; i++) ch(Scope.jar('J'), 'transactions', 'T$i', {'note': 'x' * 200, 'amount': i}, t)];
    for (var i = 0; i < rows.length; i += 1000) {
      await ana.push(rows.sublist(i, i + 1000));
    }
    store.db.execute('PRAGMA wal_checkpoint(TRUNCATE)');
    final file = File('${dir.path}/tupucash.sqlite');
    final big = file.lengthSync();
    final p = P(admin.handler);
    await p.call('POST', '/admin/api/login', {'username': 'ana', 'password': 'contraseña1'});
    var (s, b) = await p.call('DELETE', '/admin/api/jars/J', {'confirm': 'Grande'});
    expect(s, 200);
    expect(file.lengthSync(), lessThan(big ~/ 2), reason: 'tras borrar, el fichero encoge');
    expect(store.reclaimableBytes(), 0);
    (s, b) = await p.call('GET', '/admin/api/summary');
    expect(b['reclaimableBytes'], 0);
    (s, b) = await p.call('POST', '/admin/api/compact');
    expect((s, b['freedBytes']), (200, 0));
  });

  test('panel: borrar dispositivos con la sesión cerrada (no los conectados) y el acento de cada administrador', () async {
    final ana = await setupAna();
    await anon.login('ana', 'contraseña1');
    final p = P(admin.handler);
    await p.call('POST', '/admin/api/login', {'username': 'ana', 'password': 'contraseña1'});
    final user = store.userByName('ana')!;
    final devs = store.devicesOf(user.id);
    expect(devs, hasLength(2));
    // Conectado: no se borra.
    var (s, b) = await p.call('DELETE', '/admin/api/devices/${devs.first.id}/record');
    expect(s, 409);
    await p.call('DELETE', '/admin/api/devices/${devs.first.id}');
    (s, b) = await p.call('DELETE', '/admin/api/devices/${devs.first.id}/record');
    expect(s, 200);
    expect(store.devicesOf(user.id), hasLength(1));
    // Todos los cerrados de una vez.
    await p.call('DELETE', '/admin/api/devices/${store.devicesOf(user.id).single.id}');
    (s, b) = await p.call('DELETE', '/admin/api/users/${user.id}/revoked-devices');
    expect((s, b['deleted']), (200, 1));
    expect(store.devicesOf(user.id), isEmpty);
    (s, _) = await ana.call('GET', '/api/me');
    expect(s, 401);
    // Acento: verde por defecto, se guarda por administrador.
    (s, b) = await p.call('GET', '/admin/api/session');
    expect(b['accent'], 'green');
    (s, b) = await p.call('PUT', '/admin/api/me/accent', {'accent': 'violet'});
    expect(s, 200);
    (s, b) = await p.call('GET', '/admin/api/session');
    expect(b['accent'], 'violet');
    (s, _) = await p.call('PUT', '/admin/api/me/accent', {'accent': '<script>'});
    expect(s, 400);
  });

  test('quién entra al panel por IP', () {
    final priv = IpAllow.parse('private');
    expect(priv.allows(InternetAddress('192.168.1.20')), isTrue);
    expect(priv.allows(InternetAddress('10.8.0.5')), isTrue);
    expect(priv.allows(InternetAddress('::ffff:192.168.1.20')), isTrue);
    expect(priv.allows(InternetAddress('8.8.8.8')), isFalse);
    expect(priv.allows(InternetAddress('2a00:1450::1')), isFalse);
    final list = IpAllow.parse('192.168.1.0/24, 100.64.0.7');
    expect(list.allows(InternetAddress('192.168.1.200')), isTrue);
    expect(list.allows(InternetAddress('192.168.2.1')), isFalse);
    expect(list.allows(InternetAddress('100.64.0.7')), isTrue);
    expect(IpAllow.parse('off').allows(InternetAddress('127.0.0.1')), isFalse);
    expect(IpAllow.parse('any').allows(InternetAddress('8.8.8.8')), isTrue);
    expect(() => IpAllow.parse('300.1.1.1'), throwsFormatException);
  });

  test('rendimiento: cada app envía sus resúmenes, el panel los ve, descarga y borra; con topes', () async {
    final ana = await setupAna();
    final luis = await user(ana, 'luis');
    Map<String, Object?> rep(int i) => {
          'v': 1, 'from': i, 'to': i + 1, 'context': {'os': 'web', 'pwa': true},
          'timings': {'pantalla:Saldo': {'n': 1, 'p50': 120, 'p90': 300, 'max': 410}},
          'frames': {'n': 100, 'slow': 3, 'verySlow': 1}, 'memory': {'kind': null, 'samples': []}, 'events': ['x'],
        };
    var (s, b) = await luis.call('POST', '/api/perf', {'app': '0.9.21', 'platform': 'web', 'reports': [rep(1), rep(2)]});
    expect(s, 200, reason: '$b');
    // Sin sesión, vacío, demasiados, no objetos o uno enorme: no.
    (s, _) = await anon.call('POST', '/api/perf', {'reports': [rep(1)]});
    expect(s, 401);
    (s, _) = await luis.call('POST', '/api/perf', {'reports': []});
    expect(s, 400);
    (s, _) = await luis.call('POST', '/api/perf', {'reports': [for (var i = 0; i < Api.maxPerfReports + 1; i++) rep(i)]});
    expect(s, 413);
    (s, _) = await luis.call('POST', '/api/perf', {'reports': ['texto']});
    expect(s, 400);
    (s, _) = await luis.call('POST', '/api/perf', {'reports': [{'events': ['x' * (Api.maxPerfReport + 1)]}]});
    expect(s, 413);

    final p = P(admin.handler);
    await p.call('POST', '/admin/api/login', {'username': 'ana', 'password': 'contraseña1'});
    (s, b) = await p.call('GET', '/admin/api/perf');
    final d = (b['devices'] as List).single as Map;
    expect((d['user'], d['app'], d['platform'], d['reports']), ('luis', '0.9.21', 'web', 2));
    final dev = d['deviceId'] as String;
    (s, b) = await p.call('GET', '/admin/api/perf/$dev');
    final reports = b['reports'] as List;
    expect(reports, hasLength(2));
    expect(((reports.first as Map)['report'] as Map)['from'], 2, reason: 'el más nuevo primero');
    // Descarga: un JSON con todo.
    final r = await admin.handler(Request('GET', Uri.parse('http://x/admin/api/perf/$dev/download'),
        headers: {'cookie': '${AdminApi.cookieName}=${p.cookie}', AdminApi.csrfHeader: '1'}));
    expect(r.statusCode, 200);
    expect(r.headers['content-disposition'], contains('attachment'));
    expect((jsonDecode(await r.readAsString()) as Map)['reports'], hasLength(2));
    // Sin sesión del panel, nada.
    (s, _) = await P(admin.handler).call('GET', '/admin/api/perf');
    expect(s, 401);
    (s, _) = await p.call('DELETE', '/admin/api/perf/$dev');
    expect(s, 200);
    expect(store.perfDevices(), isEmpty);

    // Como mucho [Store.perfPerDevice] por dispositivo (los más nuevos).
    for (var i = 0; i < Store.perfPerDevice + 40; i += Api.maxPerfReports) {
      await luis.call('POST', '/api/perf', {'reports': [for (var j = i; j < i + Api.maxPerfReports; j++) rep(j)]});
    }
    expect(store.perfDevices().single['reports'], Store.perfPerDevice);
    // Al borrar el usuario, se van con él.
    store.deleteUser(store.userByName('luis')!.id);
    expect(store.perfDevices(), isEmpty);
  });
}
