import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:shelf/shelf.dart';
import 'package:test/test.dart';
import 'package:tupucash_server/tupucash_server.dart';
import 'package:tupucash_server/src/totp.dart';

Future<(int, Map<String, dynamic>, Map<String, String>)> send(Handler h, String method, String path,
    {Object? json, String? token, String? cookie, bool panel = false}) async {
  final r = await h(Request(method, Uri.parse('https://casa.lan$path'),
      body: json == null ? null : utf8.encode(jsonEncode(json)),
      headers: {
        'content-type': 'application/json',
        if (token != null) 'authorization': 'Bearer $token',
        if (cookie != null) 'cookie': '${AdminApi.cookieName}=$cookie',
        if (panel) AdminApi.csrfHeader: '1',
      }));
  final text = await r.readAsString();
  return (r.statusCode, text.startsWith('{') ? jsonDecode(text) as Map<String, dynamic> : <String, dynamic>{}, r.headers);
}

void main() {
  test('TOTP: los vectores del RFC 6238 (SHA1) y base32', () {
    final secret = Totp.base32(Uint8List.fromList(utf8.encode('12345678901234567890')));
    expect(secret, 'GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ'); // gitleaks:allow (vector público del RFC 6238)
    // RFC 6238: T=59 → 94287082; T=1111111109 → 07081804; T=20000000000 → 65353130 (6 últimas cifras).
    expect(Totp.code(secret, 59 ~/ 30), '287082');
    expect(Totp.code(secret, 1111111109 ~/ 30), '081804');
    expect(Totp.code(secret, 20000000000 ~/ 30), '353130');
    final t = DateTime.fromMillisecondsSinceEpoch(1111111109 * 1000);
    expect(Totp.verify(secret, '081804', t), 1111111109 ~/ 30);
    expect(Totp.verify(secret, '081804', t, lastStep: 1111111109 ~/ 30), isNull, reason: 'no vale dos veces');
    expect(Totp.verify(secret, '081 804', t), 1111111109 ~/ 30, reason: 'la app y el panel lo mandan en dos grupos');
    expect(Totp.verify(secret, '000000', t), isNull);
    expect(Totp.verify(secret, 'abc', t), isNull);
    expect(Totp.uri(secret, 'ana'), startsWith('otpauth://totp/TupuCash:ana?secret=$secret'));
    final codes = Totp.newRecoveryCodes();
    expect(codes.length, 10);
    expect(codes.toSet().length, 10);
    expect(Totp.recoveryHash(codes.first.toLowerCase()), Totp.recoveryHash(codes.first), reason: 'da igual mayúsculas o guion');
  });

  late Store store;
  late DateTime now;
  late Api api;
  setUp(() {
    store = Store.memory();
    now = DateTime(2026, 12, 11, 12);
    api = Api(store, hasher: PasswordHasher.fast, now: () => now);
  });
  tearDown(() => store.close());

  Future<String> setupAna() async {
    final (s, b, _) = await send(api.handler, 'POST', '/api/auth/setup', json: {'username': 'ana', 'password': 'contraseña1'});
    expect(s, 201);
    return b['token'] as String;
  }

  Map<String, Object> login([String? otp]) => {'username': 'ana', 'password': 'contraseña1', 'device': {'name': 'móvil', 'platform': 'android'}, 'otp': ?otp};

  test('activar, entrar con código, no repetir código, recuperar y quitar', () async {
    final token = await setupAna();
    var (_, me, _) = await send(api.handler, 'GET', '/api/me', token: token);
    expect(me['user']['twoFactor'], false);
    final other = (await send(api.handler, 'POST', '/api/auth/login', json: login())).$2['token'] as String;
    // Activar: hace falta la contraseña.
    var (s, b, _) = await send(api.handler, 'POST', '/api/me/2fa/setup', token: token, json: {'password': 'mala'});
    expect(s, 403);
    (s, b, _) = await send(api.handler, 'POST', '/api/me/2fa/setup', token: token, json: {'password': 'contraseña1'});
    expect(s, 200);
    final secret = b['secret'] as String;
    expect(b['uri'], contains('otpauth://totp/'));
    // Sin confirmar, entrar sigue sin pedir código.
    expect((await send(api.handler, 'POST', '/api/auth/login', json: login())).$1, 200);
    (s, b, _) = await send(api.handler, 'POST', '/api/me/2fa/enable', token: token, json: {'code': '000000'});
    expect(s, 400);
    final step = Totp.stepAt(now);
    (s, b, _) = await send(api.handler, 'POST', '/api/me/2fa/enable', token: token, json: {'code': Totp.code(secret, step)});
    expect(s, 200);
    final recovery = (b['recoveryCodes'] as List).cast<String>();
    expect(recovery.length, 10);
    // Las demás sesiones se han cerrado (la de este dispositivo sigue).
    expect((await send(api.handler, 'GET', '/api/me', token: other)).$1, 401);
    (_, me, _) = await send(api.handler, 'GET', '/api/me', token: token);
    expect(me['user']['twoFactor'], true);
    // Entrar: sin código se pide; con uno malo no; el mismo código que activó no vale otra vez.
    (s, b, _) = await send(api.handler, 'POST', '/api/auth/login', json: login());
    expect((s, b['error']), (401, 'otp_required'));
    (s, b, _) = await send(api.handler, 'POST', '/api/auth/login', json: login('123456'));
    expect((s, b['error']), (401, 'bad_otp'));
    (s, b, _) = await send(api.handler, 'POST', '/api/auth/login', json: login(Totp.code(secret, step)));
    expect(b['error'], 'bad_otp', reason: 'ya usado');
    now = now.add(const Duration(seconds: 30));
    (s, b, _) = await send(api.handler, 'POST', '/api/auth/login', json: login(Totp.code(secret, step + 1)));
    expect(s, 200);
    // Con un código de recuperación (una vez).
    (s, _, _) = await send(api.handler, 'POST', '/api/auth/login', json: login(recovery[3].toLowerCase()));
    expect(s, 200);
    (s, b, _) = await send(api.handler, 'POST', '/api/auth/login', json: login(recovery[3]));
    expect(b['error'], 'bad_otp', reason: 'gastado');
    // Quitarla: contraseña y código.
    now = now.add(const Duration(seconds: 60));
    (s, _, _) = await send(api.handler, 'POST', '/api/me/2fa/disable', token: token, json: {'password': 'contraseña1', 'otp': '111111'});
    expect(s, 401);
    (s, _, _) = await send(api.handler, 'POST', '/api/me/2fa/disable',
        token: token, json: {'password': 'contraseña1', 'otp': Totp.code(secret, Totp.stepAt(now))});
    expect(s, 200);
    expect((await send(api.handler, 'POST', '/api/auth/login', json: login())).$1, 200);
  });

  test('códigos malos cuentan para el bloqueo por intentos', () async {
    final token = await setupAna();
    final (_, b, _) = await send(api.handler, 'POST', '/api/me/2fa/setup', token: token, json: {'password': 'contraseña1'});
    await send(api.handler, 'POST', '/api/me/2fa/enable', token: token, json: {'code': Totp.code(b['secret'] as String, Totp.stepAt(now))});
    var status = 0;
    for (var i = 0; i < 6; i++) {
      status = (await send(api.handler, 'POST', '/api/auth/login', json: login('99999$i'))).$1;
    }
    expect(status, 429);
  });

  test('panel: el código al entrar, «ahora no» y quitársela a un usuario (queda en el registro)', () async {
    final dir = Directory.systemTemp.createTempSync('tupu-2fa');
    addTearDown(() => dir.deleteSync(recursive: true));
    final settings = ServerSettings(store);
    final panel = AdminApi(store, settings: settings, backups: Backups(store, '${dir.path}/b', settings: settings), dataDir: dir.path,
        hasher: PasswordHasher.fast, secureCookie: false);
    final token = await setupAna();
    // Un administrador sin 2FA: se le ofrece (twoFactorSkipped falso) y puede decir «ahora no».
    var (s, b, h) = await send(panel.handler, 'POST', '/admin/api/login', panel: true, json: {'username': 'ana', 'password': 'contraseña1'});
    expect(s, 200);
    expect(b['user']['twoFactor'], false);
    expect(b['user']['twoFactorSkipped'], false);
    final cookie = h['set-cookie']!.substring(AdminApi.cookieName.length + 1).split(';').first;
    (s, _, _) = await send(panel.handler, 'POST', '/admin/api/me/2fa/skip', panel: true, cookie: cookie);
    expect(s, 200);
    (_, b, _) = await send(panel.handler, 'GET', '/admin/api/session', panel: true, cookie: cookie);
    expect(b['user']['twoFactorSkipped'], true);
    // Activarla desde la app; entrar al panel ya pide el código.
    final (_, st, _) = await send(api.handler, 'POST', '/api/me/2fa/setup', token: token, json: {'password': 'contraseña1'});
    final secret = st['secret'] as String;
    await send(api.handler, 'POST', '/api/me/2fa/enable', token: token, json: {'code': Totp.code(secret, Totp.stepAt(now))});
    (s, b, _) = await send(panel.handler, 'POST', '/admin/api/login', panel: true, json: {'username': 'ana', 'password': 'contraseña1'});
    expect((s, b['error']), (401, 'otp_required'));
    (s, b, h) = await send(panel.handler, 'POST', '/admin/api/login',
        panel: true, json: {'username': 'ana', 'password': 'contraseña1', 'otp': Totp.code(secret, Totp.stepAt(DateTime.now()))});
    expect(s, 200, reason: '$b');
    final cookie2 = h['set-cookie']!.substring(AdminApi.cookieName.length + 1).split(';').first;
    final anaId = b['user']['id'] as String;
    (s, _, _) = await send(panel.handler, 'DELETE', '/admin/api/users/$anaId/2fa', panel: true, cookie: cookie2);
    expect(s, 200);
    expect(store.twoFactorOf(anaId).enabled, isFalse);
    expect(store.auditLog().map((e) => e['action']), contains('user.2fa.remove'));
  });
}
