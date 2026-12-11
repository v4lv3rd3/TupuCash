import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';
import 'package:tupucash_core/tupucash_core.dart';
import 'package:tupucash_server/tupucash_server.dart';

/// Lo que se manda a mala fe: bombas de gzip, cuerpos enormes, filas gigantes, rutas fuera de la web, copias con
/// código dentro… El servidor tiene que contestar con un error y seguir en pie.
class _Conn implements HttpConnectionInfo {
  @override
  final InternetAddress remoteAddress;
  _Conn(String ip) : remoteAddress = InternetAddress(ip);
  @override
  int get remotePort => 40000;
  @override
  int get localPort => 8443;
}

Future<(int, String)> send(Handler h, String method, String path,
    {Object? json, List<int>? bytes, Map<String, String> headers = const {}, String? ip}) async {
  final body = bytes ?? (json == null ? null : utf8.encode(jsonEncode(json)));
  final r = await h(Request(method, Uri.parse('http://x$path'),
      body: body,
      headers: {'content-type': 'application/json', ...headers},
      context: {if (ip != null) 'shelf.io.connection_info': _Conn(ip)}));
  return (r.statusCode, await r.readAsString());
}

void main() {
  late Store store;
  late Api api;
  late Directory dir;

  setUp(() {
    store = Store.memory();
    api = Api(store, hasher: PasswordHasher.fast);
    dir = Directory.systemTemp.createTempSync('tupu-hard');
  });
  tearDown(() {
    store.close();
    dir.deleteSync(recursive: true);
  });

  Future<String> setup() async {
    final (s, b) = await send(api.handler, 'POST', '/api/auth/setup', json: {'username': 'ana', 'password': 'contraseña1'});
    expect(s, 201, reason: b);
    return jsonDecode(b)['token'] as String;
  }

  test('bomba de gzip: se corta enseguida, también sin sesión', () async {
    await setup();
    // 200 MB de ceros que comprimidos ocupan unos 200 KB.
    final bomb = gzip.encode(Uint8List(200 * 1024 * 1024));
    expect(bomb.length, lessThan(BodyLimit.sync.raw));
    final sw = Stopwatch()..start();
    var (s, _) = await send(api.handler, 'POST', '/api/auth/login', bytes: bomb, headers: {'content-encoding': 'gzip'});
    expect(s, 413, reason: 'sin sesión el tope del cuerpo es pequeño');
    final token = await _login(api);
    (s, _) = await send(api.handler, 'POST', '/api/sync/push',
        bytes: bomb, headers: {'content-encoding': 'gzip', 'authorization': 'Bearer $token'});
    expect(s, 413, reason: 'descomprimido pasa del tope');
    expect(sw.elapsed, lessThan(const Duration(seconds: 10)));
    // gzip roto o codificaciones raras.
    (s, _) = await send(api.handler, 'POST', '/api/sync/pull',
        bytes: [1, 2, 3, 4], headers: {'content-encoding': 'gzip', 'authorization': 'Bearer $token'});
    expect(s, 400);
    (s, _) = await send(api.handler, 'POST', '/api/sync/pull',
        bytes: [1, 2, 3], headers: {'content-encoding': 'br', 'authorization': 'Bearer $token'});
    expect(s, 415);
    // Un gzip normal sigue funcionando.
    (s, _) = await send(api.handler, 'POST', '/api/sync/pull',
        bytes: gzip.encode(utf8.encode(jsonEncode({'protocol': syncProtocolVersion, 'cursors': {}}))),
        headers: {'content-encoding': 'gzip', 'authorization': 'Bearer $token'});
    expect(s, 200);
  });

  test('cuerpos grandes sin sesión, token enorme y JSON que no es un objeto', () async {
    await setup();
    var (s, _) = await send(api.handler, 'POST', '/api/auth/login', bytes: Uint8List(200 * 1024));
    expect(s, 413);
    (s, _) = await send(api.handler, 'GET', '/api/me', headers: {'authorization': 'Bearer ${'x' * 5000}'});
    expect(s, 401);
    (s, _) = await send(api.handler, 'POST', '/api/auth/login', bytes: utf8.encode('[1,2,3]'));
    expect(s, 400);
    (s, _) = await send(api.handler, 'POST', '/api/auth/login', bytes: utf8.encode('{"username": 5, "password": []}'));
    expect(s, 400);
  });

  test('filas enormes se rechazan y el tope de huchas por cuenta', () async {
    await setup();
    final token = await _login(api);
    final t = Hlc(DateTime.now().millisecondsSinceEpoch, 0, 'dev1');
    SyncChange c(String scope, String table, String id, Map<String, Object?> d) {
      d = {if (table != 'jars') 'jar_id': Scope.idOf(scope), ...d};
      return SyncChange(scope: scope, table: table, id: id, row: SyncRow(d, {for (final k in d.keys) k: t.toString()}));
    }
    var (s, b) = await send(api.handler, 'POST', '/api/sync/push',
        json: {
          'protocol': syncProtocolVersion,
          'changes': [
            c(Scope.jar('J'), 'jars', 'J', {'name': 'Casa'}).toJson(),
            c(Scope.jar('J'), 'transactions', 'T1', {'note': 'x' * (Api.maxRowBytes + 10)}).toJson(),
            c(Scope.jar('J'), 'transactions', 'T2', {'note': 'normal'}).toJson(),
          ],
        },
        headers: {'authorization': 'Bearer $token'});
    expect(s, 200, reason: b);
    final r = jsonDecode(b);
    expect(r['accepted'], 2);
    expect((r['rejected'] as List).single, {'table': 'transactions', 'id': 'T1', 'reason': 'too_large'});
    // Más huchas de las permitidas: las que sobran, «quota».
    (s, b) = await send(api.handler, 'POST', '/api/sync/push',
        json: {
          'protocol': syncProtocolVersion,
          'changes': [for (var i = 0; i < Api.maxOwnedJars + 5; i++) c(Scope.jar('K$i'), 'jars', 'K$i', {'name': 'h$i'}).toJson()],
        },
        headers: {'authorization': 'Bearer $token'});
    final quota = (jsonDecode(b)['rejected'] as List).where((x) => x['reason'] == 'quota').length;
    expect(quota, 6, reason: 'ya tenía una; caben ${Api.maxOwnedJars}');
  });

  test('la primera cuenta solo desde la red de casa', () async {
    var (s, b) = await send(api.handler, 'POST', '/api/auth/setup',
        json: {'username': 'malo', 'password': 'contraseña1'}, ip: '8.8.8.8');
    expect(s, 403, reason: b);
    expect(jsonDecode(b)['error'], 'setup_local_only');
    (s, b) = await send(api.handler, 'POST', '/api/auth/setup',
        json: {'username': 'ana', 'password': 'contraseña1'}, ip: '192.168.1.20');
    expect(s, 201, reason: b);
  });

  test('altas por IP con tope y códigos de invitación probados a ciegas', () async {
    await setup();
    store.setSetting('registration', '1');
    var last = 0;
    for (var i = 0; i < 12; i++) {
      (last, _) = await send(api.handler, 'POST', '/api/auth/register',
          json: {'username': 'u$i', 'password': 'contraseña1'}, ip: '203.0.113.5');
    }
    expect(last, 429);
    // Otra IP sí puede.
    var (s, _) = await send(api.handler, 'POST', '/api/auth/register', json: {'username': 'otra', 'password': 'contraseña1'}, ip: '203.0.113.6');
    expect(s, 201);
    for (var i = 0; i < 5; i++) {
      await send(api.handler, 'POST', '/api/auth/register',
          json: {'username': 'x$i', 'password': 'contraseña1', 'invite': 'NOEXISTE$i'}, ip: '203.0.113.7');
    }
    (s, _) = await send(api.handler, 'POST', '/api/auth/register',
        json: {'username': 'y', 'password': 'contraseña1', 'invite': 'NOEXISTE9'}, ip: '203.0.113.7');
    expect(s, 429);
  });

  test('cambiar la contraseña cierra las otras sesiones; sesiones por cuenta con tope', () async {
    await setup();
    final a = await _login(api, 'móvil');
    final b = await _login(api, 'tablet');
    var (s, _) = await send(api.handler, 'POST', '/api/me/password',
        json: {'old': 'contraseña1', 'new': 'contraseña2'}, headers: {'authorization': 'Bearer $a'});
    expect(s, 200);
    (s, _) = await send(api.handler, 'GET', '/api/me', headers: {'authorization': 'Bearer $a'});
    expect(s, 200, reason: 'la de quien la cambia sigue');
    (s, _) = await send(api.handler, 'GET', '/api/me', headers: {'authorization': 'Bearer $b'});
    expect(s, 401, reason: 'las demás se cierran');
    // Probar contraseñas con una sesión robada también se frena.
    for (var i = 0; i < 5; i++) {
      await send(api.handler, 'POST', '/api/me/password', json: {'old': 'mala$i', 'new': 'contraseña3'}, headers: {'authorization': 'Bearer $a'});
    }
    (s, _) = await send(api.handler, 'POST', '/api/me/password',
        json: {'old': 'contraseña2', 'new': 'contraseña3'}, headers: {'authorization': 'Bearer $a'});
    expect(s, 429);

    final user = store.userByName('ana')!;
    for (var i = 0; i < Api.maxDevices + 3; i++) {
      await _login(api, 'd$i', 'contraseña2');
    }
    expect(store.activeDevices(user.id), Api.maxDevices);
  });

  test('el panel no sirve nada fuera de su carpeta', () async {
    final web = Directory('${dir.path}/web')..createSync();
    File('${web.path}/index.html').writeAsStringSync('INDEX');
    File('${web.path}/main.dart.js').writeAsStringSync('JS');
    File('${web.path}/.last_build_id').writeAsStringSync('OCULTO');
    File('${dir.path}/secreto.txt').writeAsStringSync('SECRETO');
    Link('${web.path}/enlace.txt').createSync('${dir.path}/secreto.txt');
    final admin = AdminApi(store,
        settings: ServerSettings(store), backups: Backups(store, '${dir.path}/b'), dataDir: dir.path, webDir: web.path, hasher: PasswordHasher.fast);
    Future<String> get(String path) async => (await send(admin.handler, 'GET', path)).$2;
    expect(await get('/main.dart.js'), 'JS');
    // Siempre se pregunta si ha cambiado (tras actualizar, nada del panel viejo); si no ha cambiado, 304.
    final first = await admin.handler(Request('GET', Uri.parse('http://x/main.dart.js')));
    expect(first.headers['cache-control'], 'no-cache');
    final again = await admin.handler(Request('GET', Uri.parse('http://x/main.dart.js'), headers: {'if-none-match': first.headers['etag']!}));
    expect(again.statusCode, 304);
    for (final p in [
      '/../secreto.txt',
      '/%2e%2e/secreto.txt',
      '/..%2fsecreto.txt',
      '/assets/..%5c..%5csecreto.txt',
      '/.last_build_id',
      '/enlace.txt',
      '/${'%2e%2e/' * 10}etc/passwd',
    ]) {
      expect(await get(p), 'INDEX', reason: p);
    }
  });

  test('cliente web en «/»: sus ficheros con cabeceras estrictas, nada fuera de su carpeta, y la API aparte', () async {
    final web = Directory('${dir.path}/client')..createSync();
    File('${web.path}/index.html').writeAsStringSync('APP');
    File('${web.path}/sqlite3.wasm').writeAsBytesSync([0, 97, 115, 109]);
    File('${dir.path}/secreto.txt').writeAsStringSync('SECRETO');
    final withWeb = Api(store, hasher: PasswordHasher.fast, clientWebDir: web.path);
    final root = await withWeb.handler(Request('GET', Uri.parse('http://x/')));
    expect(await root.readAsString(), 'APP');
    expect(root.headers['content-security-policy'], allOf(contains("default-src 'self'"), contains("frame-ancestors 'none'")));
    expect(root.headers['cross-origin-opener-policy'], 'same-origin');
    // Sin COEP: rompía el autorrelleno de los gestores de contraseñas (sus marcos de extensión).
    expect(root.headers['cross-origin-embedder-policy'], isNull);
    expect(root.headers['x-frame-options'], 'DENY');
    final wasm = await withWeb.handler(Request('GET', Uri.parse('http://x/sqlite3.wasm')));
    expect(wasm.headers['content-type'], 'application/wasm');
    // Rutas de la propia app (o intentos de salir): su index.html, nunca otro fichero.
    for (final p in ['/hoy', '/../secreto.txt', '/%2e%2e/secreto.txt', '/.oculto']) {
      expect(await (await withWeb.handler(Request('GET', Uri.parse('http://x$p')))).readAsString(), 'APP', reason: p);
    }
    // La API y el panel no caen en la web.
    for (final p in ['/api/nada', '/admin/api/summary']) {
      final (st, body) = await send(withWeb.handler, 'GET', p);
      expect(st, 404, reason: p);
      expect(body, isNot('APP'));
    }
    final (st, _) = await send(withWeb.handler, 'GET', '/api/info');
    expect(st, 200);
    final info = await withWeb.handler(Request('GET', Uri.parse('http://x/api/info')));
    expect(info.headers['cache-control'], 'no-store');
    expect(info.headers['content-security-policy'], isNull);
    // Sin cliente web, «/» dice que el servidor funciona.
    expect(await (await api.handler(Request('GET', Uri.parse('http://x/')))).readAsString(), contains('TupuCash'));
  });

  test('una copia subida con vistas o disparadores no se acepta', () async {
    final good = '${dir.path}/buena.sqlite';
    Store.open(good).close();
    checkBackupFile(good);
    final bad = '${dir.path}/mala.sqlite';
    File(good).copySync(bad);
    final db = sqlite3.open(bad);
    db.execute('CREATE TRIGGER t AFTER INSERT ON users BEGIN DELETE FROM rows; END');
    db.close();
    expect(() => checkBackupFile(bad), throwsFormatException);
  });

  test('contraseñas en un hilo aparte: no paran el resto de peticiones', () async {
    final pw = Passwords(const PasswordHasher());
    expect(pw.inline, isFalse);
    final ticks = <int>[];
    final timer = Stream.periodic(const Duration(milliseconds: 10)).listen((_) => ticks.add(1));
    final hashes = await Future.wait([for (var i = 0; i < 4; i++) pw.hash('contraseña$i')]);
    await timer.cancel();
    expect(await pw.verify('contraseña2', hashes[2]), isTrue);
    expect(await pw.verify('otra', hashes[2]), isFalse);
    // Mientras se calculaban, el hilo principal siguió atendiendo (el temporizador no se quedó parado).
    expect(ticks.length, greaterThan(5));
  });

  test('el limitador no crece sin fin con nombres al azar', () {
    final l = LoginLimiter();
    for (var i = 0; i < LoginLimiter.maxKeys * 2; i++) {
      l.fail(['u:$i']);
    }
    expect(l.size, lessThanOrEqualTo(LoginLimiter.maxKeys + 1));
  });

  test('filas que dicen ser de otra hucha se rechazan', () async {
    await setup();
    final token = await _login(api);
    final t = Hlc(DateTime.now().millisecondsSinceEpoch, 0, 'dev1');
    SyncChange c(String scope, String table, String id, Map<String, Object?> d) =>
        SyncChange(scope: scope, table: table, id: id, row: SyncRow(d, {for (final k in d.keys) k: t.toString()}));
    final (s, b) = await send(api.handler, 'POST', '/api/sync/push',
        json: {
          'protocol': syncProtocolVersion,
          'changes': [
            c(Scope.jar('J'), 'jars', 'J', {'name': 'Casa'}).toJson(),
            c(Scope.jar('J'), 'transactions', 'T1', {'jar_id': 'J', 'note': 'bien'}).toJson(),
            c(Scope.jar('J'), 'transactions', 'T2', {'jar_id': 'OTRA', 'note': 'mal'}).toJson(),
            c(Scope.jar('J'), 'jars', 'OTRA', {'name': 'mal'}).toJson(),
            c(Scope.jar('J'), 'transactions', 'T3', {'note': 'sin hucha'}).toJson(),
          ],
        },
        headers: {'authorization': 'Bearer $token'});
    expect(s, 200, reason: b);
    final r = jsonDecode(b);
    expect(r['accepted'], 2);
    expect({for (final x in r['rejected'] as List) x['id']: x['reason']}, {'T2': 'invalid', 'OTRA': 'invalid', 'T3': 'invalid'});
  });

  test('tope de filas por hucha y de invitaciones vigentes', () async {
    final small = Api(store, hasher: PasswordHasher.fast, maxRowsPerScope: 3);
    await setup();
    final token = await _login(api);
    final t = Hlc(DateTime.now().millisecondsSinceEpoch, 0, 'dev1');
    Map<String, Object?> c(String table, String id) =>
        SyncChange(scope: Scope.jar('J'), table: table, id: id, row: SyncRow({'name': id, 'jar_id': 'J'}, {'name': t.toString(), 'jar_id': t.toString()})).toJson();
    var (s, b) = await send(small.handler, 'POST', '/api/sync/push',
        json: {'protocol': syncProtocolVersion, 'changes': [c('jars', 'J'), c('accounts', 'A1'), c('accounts', 'A2'), c('accounts', 'A3')]},
        headers: {'authorization': 'Bearer $token'});
    var r = jsonDecode(b);
    expect(r['accepted'], 3, reason: b);
    expect((r['rejected'] as List).single, {'table': 'accounts', 'id': 'A3', 'reason': 'quota'});
    // Cambiar una fila que ya está sí se puede.
    final t2 = Hlc(DateTime.now().millisecondsSinceEpoch, 1, 'dev1');
    (s, b) = await send(small.handler, 'POST', '/api/sync/push',
        json: {
          'protocol': syncProtocolVersion,
          'changes': [SyncChange(scope: Scope.jar('J'), table: 'accounts', id: 'A1', row: SyncRow({'name': 'x'}, {'name': t2.toString()})).toJson()],
        },
        headers: {'authorization': 'Bearer $token'});
    r = jsonDecode(b);
    expect(r['accepted'], 1, reason: b);

    for (var i = 0; i < Api.maxActiveInvites; i++) {
      (s, b) = await send(api.handler, 'POST', '/api/invites', json: {'kind': 'jar', 'jarId': 'J', 'role': 'editor'}, headers: {'authorization': 'Bearer $token'});
      expect(s, 201, reason: b);
    }
    (s, b) = await send(api.handler, 'POST', '/api/invites', json: {'kind': 'jar', 'jarId': 'J', 'role': 'editor'}, headers: {'authorization': 'Bearer $token'});
    expect(s, 429, reason: b);
    expect(jsonDecode(b)['error'], 'quota');
  });

  test('el registro del panel no crece sin fin', () {
    for (var i = 0; i < Store.maxAudit + 50; i++) {
      store.audit(null, 'x', target: '$i');
    }
    expect(store.auditLog(limit: Store.maxAudit * 2).length, lessThanOrEqualTo(Store.maxAudit + 1));
  });

  test('desbloquear el cliente web: comprueba la contraseña y, tras muchos fallos, cierra esa sesión', () async {
    await setup();
    final token = await _login(api, 'navegador');
    final other = await _login(api, 'móvil');
    Future<int> verify(String t, String pw) async =>
        (await send(api.handler, 'POST', '/api/auth/verify', json: {'password': pw}, headers: {'authorization': 'Bearer $t'})).$1;
    Future<int> me(String t) async => (await send(api.handler, 'GET', '/api/me', headers: {'authorization': 'Bearer $t'})).$1;
    expect(await verify(token, 'contraseña1'), 200);
    expect(await verify(token, 'mal'), 403);
    expect(await me(token), 200, reason: 'un fallo no cierra nada');
    // Fallos de otros con el mismo nombre (entrar desde fuera) no cierran esta sesión.
    for (var i = 0; i < 6; i++) {
      await send(api.handler, 'POST', '/api/auth/login',
          json: {'username': 'ana', 'password': 'mal', 'device': {'name': 'x', 'platform': 'web'}}, ip: '203.0.113.77');
    }
    expect(await me(token), 200);
    // Muchos fallos desde esta sesión (con los contadores a cero): se cierra, y la del móvil sigue.
    final fresh = Api(store, hasher: PasswordHasher.fast);
    var last = 0;
    for (var i = 0; i < 6; i++) {
      last = (await send(fresh.handler, 'POST', '/api/auth/verify', json: {'password': 'mal$i'}, headers: {'authorization': 'Bearer $token'})).$1;
    }
    expect(last, anyOf(429, 401));
    expect(await me(token), 401);
    expect(await me(other), 200);
  });

  group('detrás de un proxy', () {
    Future<int> login(Handler h, String ip, {String? xff, String user = 'ana'}) async =>
        (await send(h, 'POST', '/api/auth/login',
                json: {'username': user, 'password': 'mal', 'device': {'name': 'm', 'platform': 'android'}},
                ip: ip,
                headers: {'x-forwarded-for': ?xff}))
            .$1;

    test('sin proxies de confianza, X-Forwarded-For no cuenta: no se puede fingir otra IP', () async {
      await setup();
      // Cambiando la cabecera en cada intento sigue siendo la misma IP: acaba bloqueada.
      var last = 0;
      for (var i = 0; i < 12; i++) {
        last = await login(api.handler, '203.0.113.9', xff: '198.51.100.$i');
      }
      expect(last, 429);
      // La primera cuenta tampoco se puede crear desde fuera diciendo ser de casa.
      final fresh = Api(Store.memory(), hasher: PasswordHasher.fast);
      final (s, _) = await send(fresh.handler, 'POST', '/api/auth/setup',
          json: {'username': 'x', 'password': 'contraseña1'}, ip: '8.8.8.8', headers: {'x-forwarded-for': '192.168.1.5'});
      expect(s, 403);
    });

    test('con proxy de confianza: cada cliente cuenta por separado y la cadena falsa no engaña', () async {
      final behind = Api(store, hasher: PasswordHasher.fast, trustedProxies: IpAllow.parse('127.0.0.1'));
      await setup();
      // Muchos fallos de un cliente (detrás del proxy, probando nombres distintos) no bloquean a otro.
      for (var i = 0; i < 12; i++) {
        await login(behind.handler, '127.0.0.1', xff: '203.0.113.1', user: 'n$i');
      }
      expect(await login(behind.handler, '127.0.0.1', xff: '203.0.113.1', user: 'otro'), 429);
      expect(await login(behind.handler, '127.0.0.1', xff: '203.0.113.2', user: 'otro'), 401, reason: 'otro cliente no queda bloqueado');
      // Lo que el cliente ponga a la izquierda no cuenta: el proxy añade su IP real al final.
      expect(await login(behind.handler, '127.0.0.1', xff: '198.51.100.7, 203.0.113.1', user: 'otro2'), 429);
      // Una conexión directa que no es del proxy no puede usar la cabecera.
      final c = Request('GET', Uri.parse('http://x/'),
          headers: {'x-forwarded-for': '10.0.0.1', 'x-forwarded-proto': 'https'}, context: {'shelf.io.connection_info': _Conn('8.8.8.8')});
      InternetAddress? seen;
      bool? https;
      await ClientIp.middleware(IpAllow.parse('127.0.0.1'))((q) {
        seen = ClientIp.of(q);
        https = ClientIp.forwardedHttps(q);
        return Response.ok('');
      })(c);
      expect(seen!.address, '8.8.8.8');
      expect(https, false);
    });

    test('panel: la lista de IPs mira al cliente real y la cookie es Secure si llegó por https', () async {
      await setup();
      final admin = AdminApi(store,
          settings: ServerSettings(store),
          backups: Backups(store, '${dir.path}/b'),
          dataDir: dir.path,
          hasher: PasswordHasher.fast,
          trustedProxies: IpAllow.parse('127.0.0.1'),
          secureCookie: false);
      Future<Response> login(String xff, {String proto = 'https'}) async => admin.handler(Request('POST', Uri.parse('http://x/admin/api/login'),
          body: jsonEncode({'username': 'ana', 'password': 'contraseña1'}),
          headers: {'content-type': 'application/json', 'x-forwarded-for': xff, 'x-forwarded-proto': proto, AdminApi.csrfHeader: '1'},
          context: {'shelf.io.connection_info': _Conn('127.0.0.1')}));
      expect((await login('8.8.8.8')).statusCode, 403, reason: 'desde internet, aunque llegue por el proxy local');
      final ok = await login('192.168.1.7');
      expect(ok.statusCode, 200);
      expect(ok.headers['set-cookie'], contains('Secure'));
      expect((await login('192.168.1.7', proto: 'http')).headers['set-cookie'], isNot(contains('Secure')));
    });
  });

  test('rendimiento en el panel: el identificador del dispositivo no puede meter nada en la cabecera de la descarga', () async {
    store.addUser('u1', 'ana', PasswordHasher.fast.hash('contraseña1'), admin: true);
    final admin = AdminApi(store,
        settings: ServerSettings(store), backups: Backups(store, '${dir.path}/b'), dataDir: dir.path, hasher: PasswordHasher.fast, secureCookie: false);
    final login = await admin.handler(Request('POST', Uri.parse('http://x/admin/api/login'),
        body: jsonEncode({'username': 'ana', 'password': 'contraseña1'}),
        headers: {'content-type': 'application/json', AdminApi.csrfHeader: '1'}));
    expect(login.statusCode, 200);
    final cookie = login.headers['set-cookie']!.split(';').first;
    for (final bad in ['a%0d%0aSet-Cookie:%20x=1', 'a%22%3B%20x', '..%2f..%2fetc', 'x' * 80]) {
      final r = await admin.handler(Request('GET', Uri.parse('http://x/admin/api/perf/$bad/download'),
          headers: {'cookie': cookie, AdminApi.csrfHeader: '1'}));
      expect(r.statusCode, 404, reason: bad);
      expect(r.headers['content-disposition'], isNull);
    }
    final ok = await admin.handler(Request('GET', Uri.parse('http://x/admin/api/perf/0b7c1e2a-1111-2222-3333-444455556666/download'),
        headers: {'cookie': cookie, AdminApi.csrfHeader: '1'}));
    expect(ok.statusCode, 200);
    expect(ok.headers['content-disposition'], 'attachment; filename="TupuCash-rendimiento-0b7c1e2a-${DateTime.now().toIso8601String().substring(0, 10)}.json"');
  });
}

Future<String> _login(Api api, [String device = 'móvil', String password = 'contraseña1']) async {
  final (s, b) = await send(api.handler, 'POST', '/api/auth/login',
      json: {'username': 'ana', 'password': password, 'device': {'name': device, 'platform': 'android'}});
  expect(s, 200, reason: b);
  return jsonDecode(b)['token'] as String;
}
