import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:shelf/shelf.dart';
import 'package:test/test.dart';
import 'package:tupucash_core/tupucash_core.dart';
import 'package:tupucash_server/tupucash_server.dart';

/// Entrar sin que el servidor vea la contraseña (cifrado de extremo a extremo, fase 3): la app saca de la contraseña,
/// con la sal de la cuenta, la clave de entrar, y solo manda esa. La web y el panel siguen mandando la contraseña.
void main() {
  late Directory dir;
  late Store store;
  late Api api;
  late AdminApi admin;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('tupu-cred');
    store = Store.open('${dir.path}/tupucash.sqlite');
    final settings = ServerSettings(store);
    api = Api(store, hasher: PasswordHasher.fast, settings: settings);
    admin = AdminApi(store,
        settings: settings, backups: Backups(store, '${dir.path}/b', settings: settings), dataDir: dir.path, hasher: PasswordHasher.fast, secureCookie: false);
  });
  tearDown(() {
    store.close();
    dir.deleteSync(recursive: true);
  });

  Future<(int, Map<String, dynamic>)> call(String path, Map<String, Object?> body, {String? token}) async {
    final r = await api.handler(Request('POST', Uri.parse('http://x$path'),
        body: jsonEncode(body), headers: {'content-type': 'application/json', if (token != null) 'authorization': 'Bearer $token'}));
    final t = await r.readAsString();
    return (r.statusCode, t.startsWith('{') ? jsonDecode(t) as Map<String, dynamic> : <String, dynamic>{});
  }

  /// Lo que hace la app: pedir la sal y sacar la clave de entrar.
  Future<(String authKey, bool legacy, Uint8List salt)> appKey(String user, String password) async {
    final (s, pre) = await call('/api/auth/prelogin', {'username': user});
    expect(s, 200);
    final k = pre['kdf'] as Map;
    expect(k['alg'], 'argon2id');
    final salt = base64.decode(pre['salt'] as String);
    final master = E2e.masterKey(password, salt, memoryKiB: k['m'] as int, iterations: k['t'] as int, lanes: k['p'] as int);
    return (base64.encode(E2e.authKeyOf(master)), pre['legacy'] as bool, salt);
  }

  const dev = {'name': 'móvil', 'platform': 'android'};

  test('alta y entrada desde la app con la clave: el servidor nunca recibe la contraseña', () async {
    final (key, legacy, _) = await appKey('ana', 'contraseña1');
    expect(legacy, isFalse);
    var (s, b) = await call('/api/auth/setup', {'username': 'ana', 'authKey': key, 'device': dev});
    expect(s, 201, reason: '$b');
    expect(File('${dir.path}/tupucash.sqlite').readAsStringSync(encoding: latin1), isNot(contains('contraseña1')));
    final (key2, legacy2, _) = await appKey('ana', 'contraseña1');
    expect((key2, legacy2), (key, false), reason: 'misma sal: misma clave en todos los dispositivos');
    (s, b) = await call('/api/auth/login', {'username': 'ana', 'authKey': key, 'device': dev});
    expect(s, 200);
    // La web (contraseña) entra también: el servidor saca la misma clave.
    (s, b) = await call('/api/auth/login', {'username': 'ana', 'password': 'contraseña1', 'device': dev});
    expect(s, 200);
    final (bad, _, _) = await appKey('ana', 'otra');
    (s, b) = await call('/api/auth/login', {'username': 'ana', 'authKey': bad, 'device': dev});
    expect(s, 401);
    (s, b) = await call('/api/auth/login', {'username': 'ana', 'authKey': 'no es una clave', 'device': dev});
    expect(s, 401);
    // El panel (contraseña) también.
    final r = await admin.handler(Request('POST', Uri.parse('http://x/admin/api/login'),
        body: jsonEncode({'username': 'ana', 'password': 'contraseña1'}), headers: {AdminApi.csrfHeader: '1'}));
    expect(r.statusCode, 200);
  });

  test('cuenta de antes: entra con la contraseña y se pasa sola a la clave', () async {
    store.addUser('u1', 'luis', PasswordHasher.fast.hash('contraseña2'));
    var (key, legacy, _) = await appKey('luis', 'contraseña2');
    expect(legacy, isTrue, reason: 'esta vez la app manda la contraseña');
    var (s, _) = await call('/api/auth/login', {'username': 'luis', 'authKey': key, 'device': dev});
    expect(s, 401, reason: 'aún no tiene clave');
    (s, _) = await call('/api/auth/login', {'username': 'luis', 'password': 'contraseña2', 'device': dev});
    expect(s, 200);
    (key, legacy, _) = await appKey('luis', 'contraseña2');
    expect(legacy, isFalse);
    (s, _) = await call('/api/auth/login', {'username': 'luis', 'authKey': key, 'device': dev});
    expect(s, 200, reason: 'ya entra con la clave');
  });

  test('una cuenta que no existe no se distingue (misma forma, misma sal siempre)', () async {
    final (_, l1, s1) = await appKey('nadie', 'x');
    final (_, l2, s2) = await appKey('NADIE', 'x');
    expect((l1, l2), (false, false));
    expect(s1, s2);
    final (s, _) = await call('/api/auth/login', {'username': 'nadie', 'authKey': base64.encode(Uint8List(32)), 'device': dev});
    expect(s, 401);
  });

  test('cambiar la contraseña desde la app: con la clave antigua y la nueva (misma sal); se cierran las demás sesiones', () async {
    final (key, _, salt) = await appKey('ana', 'contraseña1');
    var (s, b) = await call('/api/auth/setup', {'username': 'ana', 'authKey': key, 'device': dev});
    final token = b['token'] as String;
    final other = (await call('/api/auth/login', {'username': 'ana', 'authKey': key, 'device': dev})).$2['token'] as String;
    final neu = base64.encode(E2e.authKeyOf(E2e.masterKey('contraseña nueva', salt, memoryKiB: 64, iterations: 1, lanes: 1)));
    (s, b) = await call('/api/me/password', {'oldAuthKey': base64.encode(Uint8List(32)), 'newAuthKey': neu}, token: token);
    expect(s, 403);
    (s, b) = await call('/api/me/password', {'oldAuthKey': key, 'newAuthKey': neu}, token: token);
    expect(s, 200, reason: '$b');
    (s, _) = await call('/api/auth/login', {'username': 'ana', 'authKey': key, 'device': dev});
    expect(s, 401, reason: 'la de antes ya no');
    (s, _) = await call('/api/auth/login', {'username': 'ana', 'password': 'contraseña nueva', 'device': dev});
    expect(s, 200, reason: 'y la web entra con la nueva');
    final r = await api.handler(Request('GET', Uri.parse('http://x/api/me'), headers: {'authorization': 'Bearer $other'}));
    expect(r.statusCode, 401, reason: 'la otra sesión se cerró');
  });
}
