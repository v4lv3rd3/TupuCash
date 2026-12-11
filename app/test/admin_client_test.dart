import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tupucash/admin/app.dart';
import 'package:tupucash/admin/client.dart';

/// El panel dentro de la app: habla con la dirección del panel y lleva la cookie de sesión a mano (no hay navegador que
/// la guarde).
void main() {
  test('dentro de la app: dirección del panel, cabecera propia y la cookie de la sesión (y su borrado al salir)', () async {
    final seen = <(String, String?, String?)>[];
    final mock = MockClient((rq) async {
      seen.add((rq.url.toString(), rq.headers['cookie'], rq.headers['x-tupucash-admin']));
      return switch (rq.url.path) {
        '/admin/api/login' => http.Response(jsonEncode({'user': {'id': 'u1'}}), 200,
            headers: {'set-cookie': 'tupucash_admin=abc123; Path=/; HttpOnly; SameSite=Strict', 'content-type': 'application/json'}),
        '/admin/api/logout' => http.Response('{}', 200, headers: {'set-cookie': 'tupucash_admin=; Path=/; Max-Age=0'}),
        _ => http.Response('{}', 200),
      };
    });
    final c = AdminClient(mock, Uri.parse('https://casa.lan:8444/'));
    await c.get('session');
    await c.post('login', {'username': 'ana', 'password': 'x'});
    await c.get('summary');
    await c.post('logout');
    await c.get('session');
    expect(seen.map((x) => x.$1), [
      'https://casa.lan:8444/admin/api/session',
      'https://casa.lan:8444/admin/api/login',
      'https://casa.lan:8444/admin/api/summary',
      'https://casa.lan:8444/admin/api/logout',
      'https://casa.lan:8444/admin/api/session',
    ]);
    expect(seen.map((x) => x.$2), [null, null, 'tupucash_admin=abc123', 'tupucash_admin=abc123', null]);
    expect(seen.every((x) => x.$3 == '1'), isTrue);
  });

  test('dentro de la app, subir una copia también lleva la cookie de la sesión', () async {
    final cookies = <String?>[];
    final mock = MockClient((rq) async {
      cookies.add(rq.headers['cookie']);
      return rq.url.path == '/admin/api/login'
          ? http.Response('{"user": {}}', 200, headers: {'set-cookie': 'tupucash_admin=abc; Path=/'})
          : http.Response('{}', 200);
    });
    final c = AdminClient(mock, Uri.parse('https://casa.lan:8444/'));
    await c.post('login', {'username': 'ana', 'password': 'x'});
    await c.upload('backups/upload', [1, 2, 3]);
    expect(cookies.last, 'tupucash_admin=abc');
  });

  test('pide el código si el servidor lo pide (otp_required)', () async {
    final mock = MockClient((rq) async => http.Response(jsonEncode({'error': 'otp_required'}), 401));
    final c = AdminClient(mock, Uri.parse('https://casa.lan:8444/'));
    expect(() => c.post('login', {'username': 'ana', 'password': 'x'}), throwsA(isA<AdminError>().having((e) => e.code, 'code', 'otp_required')));
  });

  testWidgets('entrar al panel en la app: el usuario ya puesto, y el código cuando el servidor lo pide', (tester) async {
    var logged = false;
    Object? lastBody;
    final mock = MockClient((rq) async {
      switch (rq.url.path) {
        case '/admin/api/login':
          lastBody = jsonDecode(rq.body);
          final b = lastBody as Map;
          if (b['otp'] == null) return http.Response(jsonEncode({'error': 'otp_required'}), 401);
          logged = true;
          return http.Response(jsonEncode({'user': {'id': 'u1', 'username': 'ana', 'isAdmin': true, 'twoFactor': true}}), 200);
        case '/admin/api/session':
          return logged
              ? http.Response(jsonEncode({'user': {'id': 'u1', 'username': 'ana', 'isAdmin': true, 'twoFactor': true}}), 200)
              : http.Response(jsonEncode({'error': 'unauthorized'}), 401);
        case '/admin/api/summary':
          return http.Response(jsonEncode({
            'version': '0.9.20', 'uptimeSeconds': 60, 'dbBytes': 1000, 'freeBytes': 100000, 'users': 1, 'admins': 1,
            'devices': 1, 'activeDevices': 1, 'jars': 1, 'rows': 10, 'lastBackup': null, 'unseenErrors': 0, 'reclaimableBytes': 0,
          }), 200);
        case '/admin/api/update':
          return http.Response(jsonEncode({'current': '0.9.20', 'available': false}), 200);
        default:
          return http.Response('{}', 200);
      }
    });
    tester.view.physicalSize = const Size(1300, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AdminApp(client: AdminClient(mock, Uri.parse('https://casa.lan:8444/')), username: 'ana', onClient: () {}));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'ana'), findsOneWidget, reason: 'el usuario de la sesión de la app');
    await tester.enterText(find.byType(TextField).at(1), 'secreta123');
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNWidgets(3), reason: 'aparece el campo del código');
    // El código: teclado numérico y en dos grupos (en 0.9.20 salía el teclado de letras).
    final code = tester.widget<TextField>(find.byType(TextField).at(2));
    expect(code.keyboardType, TextInputType.number);
    await tester.enterText(find.byType(TextField).at(2), '123456');
    expect(find.text('123 456'), findsOneWidget);
    // Con «Usar un código de recuperación», teclado de letras y «ABCDE-FGHJK»; y se puede volver.
    await tester.tap(find.text('Use a recovery code'));
    await tester.pump();
    expect(tester.widget<TextField>(find.byType(TextField).at(2)).keyboardType, TextInputType.text);
    await tester.enterText(find.byType(TextField).at(2), 'abcdefghjk');
    expect(find.text('ABCDE-FGHJK'), findsOneWidget);
    await tester.tap(find.text('Use the app code'));
    await tester.pump();
    await tester.enterText(find.byType(TextField).at(2), '123456');
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect((lastBody as Map)['otp'], '123 456', reason: 'el servidor quita los espacios');
    expect(find.text('Client'), findsWidgets, reason: 'dentro de la app se vuelve con «Cliente» (la prueba va en inglés)');
  });
}
