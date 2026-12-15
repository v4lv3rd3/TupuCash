import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tupucash/admin/client.dart';
import 'package:tupucash/state/sync_provider.dart';
import 'package:tupucash/ui/admin_in_app.dart';

class _NoSession extends SyncController {
  @override
  SyncStatus build() => const SyncStatus();
}

/// El panel dentro de la app (Android): «atrás» le llegaba antes a la app, que cerraba el panel entero y volvía al
/// cliente (y al volver había que entrar otra vez). Ahora se queda en el panel: cierra lo de encima, vuelve a la
/// sección anterior o no hace nada; solo «Cliente» sale. En la pantalla de entrar (sin «Cliente») sí sale.
void main() {
  const url = 'https://casa.lan:8444/';
  late bool loggedIn;

  setUpAll(() async {
    await (FontLoader('PlusJakartaSans')..addFont(rootBundle.load('assets/fonts/PlusJakartaSans.ttf'))).load();
  });
  tearDown(KeptAdminSession.drop);

  http.Client fakeServer() => MockClient((rq) async {
        final path = rq.url.path.replaceFirst('/admin/api/', '');
        final user = {'id': 'u1', 'username': 'ana', 'displayName': 'Ana', 'isAdmin': true};
        final (status, body) = switch (path) {
          'session' => loggedIn ? (200, {'user': user}) : (401, {'error': 'unauthorized'}),
          'summary' => (200, {
              'version': '0', 'uptimeSeconds': 60, 'dbBytes': 1, 'freeBytes': 1, 'users': 1, 'admins': 1, 'devices': 1,
              'activeDevices': 1, 'jars': 1, 'rows': 1, 'lastBackup': null, 'unseenErrors': 0, 'reclaimableBytes': 0,
            }),
          'update' => (200, {
              'current': '1.0.0', 'latest': '1.0.0', 'available': false, 'notes': '', 'url': '', 'checkedAt': 0, 'error': null,
              'enabled': true, 'selfUpdate': true, 'docker': false, 'status': null, 'pending': false,
            }),
          'users' => (200, {'users': []}),
          _ => (200, {'ok': true}),
        };
        return http.Response.bytes(utf8.encode(jsonEncode(body)), status, headers: {'content-type': 'application/json'});
      });

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(411 * 2.625, 891 * 2.625);
    tester.view.devicePixelRatio = 2.625;
    tester.platformDispatcher.localeTestValue = const Locale('es');
    tester.platformDispatcher.localesTestValue = const [Locale('es')];
    addTearDown(() {
      tester.view.reset();
      tester.platformDispatcher.clearLocaleTestValue();
      tester.platformDispatcher.clearLocalesTestValue();
    });
    // La sesión guardada del panel, con un servidor de mentira (sin sesión de sincronización: pin y usuario nulos).
    KeptAdminSession.take(url, null, null);
    KeptAdminSession.keep(AdminClient(fakeServer(), Uri.parse(url)));
    await tester.pumpWidget(ProviderScope(
      overrides: [syncProvider.overrideWith(_NoSession.new)],
      child: MaterialApp(
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Center(child: TextButton(onPressed: () => AdminInAppPage.open(ctx, url), child: const Text('cliente'))),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('cliente'));
    await settle(tester);
  }

  String title(WidgetTester tester) =>
      (tester.widget<Text>(find.descendant(of: find.byType(AppBar).last, matching: find.byType(Text)).first)).data!;

  Future<void> openMenu(WidgetTester tester) =>
      tester.tap(find.byTooltip(MaterialLocalizations.of(tester.element(find.byType(Scaffold).last)).openAppDrawerTooltip));

  testWidgets('dentro del panel, «atrás» no vuelve al cliente', (tester) async {
    loggedIn = true;
    await pump(tester);
    expect(title(tester), 'Resumen');
    await openMenu(tester);
    await settle(tester);
    await tester.tap(find.text('Usuarios').last);
    await settle(tester);
    expect(title(tester), 'Usuarios');

    // Con el menú abierto: lo cierra.
    await openMenu(tester);
    await settle(tester);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.byType(Drawer), findsNothing);
    expect(title(tester), 'Usuarios');

    // Vuelve a la sección anterior.
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(title(tester), 'Resumen');

    // Sin nada a donde volver: se queda en el panel.
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.byType(AdminInAppPage), findsOneWidget, reason: 'sigue en el panel');
    expect(find.text('cliente'), findsNothing);

    // «Cliente» sí sale.
    await openMenu(tester);
    await settle(tester);
    await tester.tap(find.text('Cliente'));
    await settle(tester);
    expect(find.byType(AdminInAppPage), findsNothing);
    expect(find.text('cliente'), findsOneWidget);
    expect(tester.takeException(), isNull);
    KeptAdminSession.drop(); // el temporizador de los 5 minutos
  });

  testWidgets('en la pantalla de entrar, «atrás» sí vuelve al cliente (ahí no hay botón «Cliente»)', (tester) async {
    loggedIn = false;
    await pump(tester);
    expect(find.text('Entrar'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.byType(AdminInAppPage), findsNothing);
    expect(find.text('cliente'), findsOneWidget);
    KeptAdminSession.drop();
  });
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 10));
}
