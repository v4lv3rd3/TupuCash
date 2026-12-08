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
    SyncChange c(String scope, String table, String id, Map<String, Object?> d) =>
        SyncChange(scope: scope, table: table, id: id, row: SyncRow(d, {for (final k in d.keys) k: t.toString()}));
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
}

Future<String> _login(Api api, [String device = 'móvil', String password = 'contraseña1']) async {
  final (s, b) = await send(api.handler, 'POST', '/api/auth/login',
      json: {'username': 'ana', 'password': password, 'device': {'name': device, 'platform': 'android'}});
  expect(s, 200, reason: b);
  return jsonDecode(b)['token'] as String;
}
