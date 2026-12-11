import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:test/test.dart';
import 'package:tupucash_server/tupucash_server.dart';

/// Enlaces entre el cliente web y el panel: solo un enlace a la misma dirección con el otro puerto (nunca un túnel),
/// el del panel solo para administradores y desde donde el panel deja entrar.
class _Conn implements HttpConnectionInfo {
  @override
  final InternetAddress remoteAddress;
  _Conn(String ip) : remoteAddress = InternetAddress(ip);
  @override
  int get remotePort => 40000;
  @override
  int get localPort => 8443;
}

Future<(int, Map<String, dynamic>, Map<String, String>)> send(Handler h, String method, String url,
    {Object? json, String? token, String? ip, String? cookie, bool csrf = false}) async {
  final r = await h(Request(method, Uri.parse(url),
      body: json == null ? null : utf8.encode(jsonEncode(json)),
      headers: {
        'content-type': 'application/json',
        if (token != null) 'authorization': 'Bearer $token',
        if (cookie != null) 'cookie': '${AdminApi.cookieName}=$cookie',
        if (csrf) AdminApi.csrfHeader: '1',
      },
      context: {if (ip != null) 'shelf.io.connection_info': _Conn(ip)}));
  final text = await r.readAsString();
  return (r.statusCode, text.startsWith('{') ? jsonDecode(text) as Map<String, dynamic> : <String, dynamic>{}, r.headers);
}

void main() {
  late Store store;
  setUp(() => store = Store.memory());
  tearDown(() => store.close());

  Future<(String admin, String user)> users(Api api) async {
    final (s, b, _) = await send(api.handler, 'POST', 'https://casa.lan:8443/api/auth/setup', json: {'username': 'ana', 'password': 'contraseña1'});
    expect(s, 201);
    final admin = b['token'] as String;
    await send(api.handler, 'POST', 'https://casa.lan:8443/api/admin/users', token: admin, json: {'username': 'luis', 'password': 'contraseña2'});
    final (_, l, _) = await send(api.handler, 'POST', 'https://casa.lan:8443/api/auth/login', json: {'username': 'luis', 'password': 'contraseña2'});
    return (admin, l['token'] as String);
  }

  test('el administrador recibe el enlace al panel: misma dirección, puerto del panel', () async {
    final api = Api(store, hasher: PasswordHasher.fast, adminPort: 8444, adminAllow: IpAllow.parse('private'));
    final (admin, user) = await users(api);
    var (_, me, _) = await send(api.handler, 'GET', 'https://casa.lan:8443/api/me', token: admin, ip: '192.168.1.20');
    expect(me['adminUrl'], 'https://casa.lan:8444/');
    // Quien no es administrador, no.
    (_, me, _) = await send(api.handler, 'GET', 'https://casa.lan:8443/api/me', token: user, ip: '192.168.1.20');
    expect(me.containsKey('adminUrl'), isFalse);
  });

  test('desde fuera de las redes que admite el panel, o con el panel apagado, no hay enlace', () async {
    final api = Api(store, hasher: PasswordHasher.fast, adminPort: 8444, adminAllow: IpAllow.parse('private'));
    final (admin, _) = await users(api);
    final (_, me, _) = await send(api.handler, 'GET', 'https://tupu.ejemplo.es:8443/api/me', token: admin, ip: '203.0.113.7');
    expect(me.containsKey('adminUrl'), isFalse, reason: 'el panel no le dejaría entrar desde ahí');
    final off = Api(Store.memory(), hasher: PasswordHasher.fast, adminPort: 8444, adminAllow: IpAllow.parse('off'));
    final (offAdmin, _) = await users(off);
    final (_, me2, _) = await send(off.handler, 'GET', 'https://casa.lan:8443/api/me', token: offAdmin, ip: '192.168.1.20');
    expect(me2.containsKey('adminUrl'), isFalse);
  });

  test('tras un proxy, la dirección puesta a mano (y solo si es http(s))', () async {
    final api = Api(store, hasher: PasswordHasher.fast, adminPort: 8444, adminAllow: IpAllow.parse('any'), adminUrl: 'https://panel.ejemplo.es/');
    final (admin, _) = await users(api);
    final (_, me, _) = await send(api.handler, 'GET', 'https://tupu.ejemplo.es/api/me', token: admin, ip: '203.0.113.7');
    expect(me['adminUrl'], 'https://panel.ejemplo.es/');
    expect(sameHostUrl(Request('GET', Uri.parse('https://x/')), 1, override: 'javascript:alert(1)'), isNull);
  });

  test('el panel da el enlace al cliente web si el servidor lo sirve', () async {
    final dir = Directory.systemTemp.createTempSync('tupu-links');
    addTearDown(() => dir.deleteSync(recursive: true));
    final settings = ServerSettings(store);
    final api = Api(store, hasher: PasswordHasher.fast, settings: settings);
    await users(api);
    AdminApi panel({int? clientPort}) => AdminApi(store,
        settings: settings, backups: Backups(store, '${dir.path}/b', settings: settings), dataDir: dir.path,
        hasher: PasswordHasher.fast, secureCookie: true, clientPort: clientPort);
    Future<Map<String, dynamic>> session(AdminApi p) async {
      final (s, _, h) = await send(p.handler, 'POST', 'https://casa.lan:8444/admin/api/login',
          json: {'username': 'ana', 'password': 'contraseña1'}, csrf: true);
      expect(s, 200);
      final cookie = h['set-cookie']!.substring(AdminApi.cookieName.length + 1).split(';').first;
      return (await send(p.handler, 'GET', 'https://casa.lan:8444/admin/api/session', cookie: cookie, csrf: true)).$2;
    }

    expect((await session(panel(clientPort: 8443)))['clientUrl'], 'https://casa.lan:8443/');
    expect((await session(panel())).containsKey('clientUrl'), isFalse);
  });

  test('servidor sin cifrar: los enlaces van por http', () async {
    final api = Api(store, hasher: PasswordHasher.fast, adminPort: 8444, adminAllow: IpAllow.parse('private'), tls: false);
    final (admin, _) = await users(api);
    final (_, me, _) = await send(api.handler, 'GET', 'http://192.168.1.5:8443/api/me', token: admin, ip: '192.168.1.20');
    expect(me['adminUrl'], 'http://192.168.1.5:8444/');
  });
}
