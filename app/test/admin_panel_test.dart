import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tupucash/admin/app.dart';
import 'package:tupucash/admin/client.dart';
import 'package:tupucash/data/updates.dart' show appVersion;

/// Panel de administración: entrar y recorrer cada sección en tres tamaños (móvil estrecho con letra grande, móvil y
/// escritorio), contra un servidor simulado. Si algo se desborda, Flutter lo avisa y el test falla.
/// Con `SHOTS_DIR=carpeta` guarda una captura de cada sección.
void main() {
  const shotKey = ValueKey('shot');
  final shotsDir = Platform.environment['SHOTS_DIR'];

  setUpAll(() async {
    await (FontLoader('PlusJakartaSans')..addFont(rootBundle.load('assets/fonts/PlusJakartaSans.ttf'))).load();
    await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });

  final now = DateTime.now().millisecondsSinceEpoch;
  final calls = <String>[];
  var loggedIn = false;

  /// Servidor de mentira con datos de ejemplo.
  http.Client fakeServer() => MockClient((rq) async {
        final path = rq.url.path.replaceFirst('/admin/api/', '');
        calls.add('${rq.method} $path${rq.url.hasQuery ? '?${rq.url.query}' : ''}');
        if (rq.method != 'GET' && rq.headers['x-tupucash-admin'] != '1') return http.Response('{"error":"csrf"}', 403);
        Object body = switch ((rq.method, path)) {
          ('GET', 'session') => loggedIn
              ? {'user': {'id': 'u1', 'username': 'ana', 'displayName': 'Ana', 'isAdmin': true}, 'clientUrl': 'https://casa.lan:8443/'}
              : {'error': 'unauthorized'},
          ('POST', 'login') => (() {
              loggedIn = true;
              return {'user': {'id': 'u1', 'username': 'ana', 'displayName': 'Ana', 'isAdmin': true}};
            })(),
          ('GET', 'summary') => {
              'version': appVersion, 'uptimeSeconds': 93784, 'dbBytes': 20123456, 'freeBytes': 12345678901, 'users': 3, 'admins': 1,
              'devices': 5, 'activeDevices': 4, 'jars': 3, 'rows': 25297, 'lastBackup': now, 'unseenErrors': 2, 'reclaimableBytes': 15400000,
            },
          ('GET', 'users') => {
              'users': [
                {'id': 'u1', 'username': 'ana', 'displayName': 'Ana', 'isAdmin': true, 'disabled': false, 'lastSeenAt': now,
                  'devices': [{'id': 'd1', 'name': 'OnePlus CPH2663', 'platform': 'android', 'createdAt': now, 'lastSeenAt': now, 'revoked': false},
                    {'id': 'd2', 'name': 'Galaxy Tab S9 Ultra', 'platform': 'android', 'createdAt': now, 'lastSeenAt': now, 'revoked': true}],
                  'jars': [{'id': 'J1', 'name': 'Casa', 'role': 'owner'}]},
                {'id': 'u2', 'username': 'luis.garcia.martinez', 'displayName': 'Luis García Martínez', 'isAdmin': false, 'disabled': true,
                  'lastSeenAt': now, 'devices': [], 'jars': []},
              ],
            },
          ('GET', 'jars') => {
              'jars': [
                {'id': 'J1', 'name': 'Casa con un nombre bastante largo', 'rows': 12034, 'lastChange': now, 'deleted': false, 'members': [
                  {'userId': 'u1', 'username': 'ana', 'role': 'owner', 'since': now},
                  {'userId': 'u2', 'username': 'luis.garcia.martinez', 'role': 'editor', 'since': now},
                  {'userId': 'u3', 'username': 'marta', 'role': 'viewer', 'since': now},
                ]},
                {'id': 'J3', 'name': '', 'encrypted': true, 'rows': 5400, 'lastChange': now, 'deleted': false, 'members': [
                  {'userId': 'u1', 'username': 'ana', 'role': 'owner', 'since': now},
                ]},
                {'id': 'J2', 'name': 'Viaje', 'rows': 80, 'lastChange': now, 'deleted': true, 'members': [
                  {'userId': 'u1', 'username': 'ana', 'role': 'owner', 'since': now},
                ]},
              ],
            },
          ('GET', 'invites') => {
              'invites': [
                {'code': 'T97N8R46', 'kind': 'jar', 'jarId': 'J1', 'jarName': 'Casa', 'role': 'viewer', 'createdBy': 'ana', 'createdAt': now,
                  'expiresAt': now, 'usedBy': null, 'usedAt': null, 'state': 'active'},
                {'code': 'ABCD2345', 'kind': 'signup', 'jarId': null, 'jarName': null, 'role': null, 'createdBy': 'ana', 'createdAt': now,
                  'expiresAt': now, 'usedBy': 'pepe', 'usedAt': now, 'state': 'used'},
              ],
            },
          ('GET', 'backups') => {
              'backups': [
                {'name': 'tupucash-20261207-030000.sqlite', 'size': 20123456, 'at': now, 'kind': 'auto'},
                {'name': 'antes-de-recuperar-20261207-131647.sqlite', 'size': 20123456, 'at': now, 'kind': 'before_restore'},
              ],
              'keep': 14,
              'hour': 3,
              'dbBytes': 20123456,
              'reclaimableBytes': 15400000,
            },
          ('POST', 'compact') => {'freedBytes': 15400000, 'dbBytes': 4723456},
          ('GET', 'logs') => {
              'devices': [
                {'deviceId': 'd1', 'device': 'Galaxy Tab S9 Ultra', 'platform': 'android', 'user': 'luis.garcia.martinez', 'app': appVersion,
                  'reports': 3, 'errors': 4, 'unseen': 2, 'last': now},
              ],
            },
          ('GET', 'perf') => {
              'devices': [
                {'deviceId': 'd1', 'device': 'Safari en iPhone', 'platform': 'web', 'user': 'luis.garcia.martinez', 'app': appVersion,
                  'reports': 12, 'last': now},
              ],
            },
          ('GET', 'perf/d1') => {
              'reports': [
                for (var i = 0; i < 3; i++)
                  {
                    'receivedAt': now, 'app': appVersion, 'platform': 'web',
                    'report': {
                      'v': 1, 'from': now - (i + 1) * 300000, 'to': now - i * 300000,
                      'context': {'app': appVersion, 'os': 'web', 'pwa': true, 'renderer': 'canvaskit (js)', 'screen': '390×844', 'dpr': 3,
                        'cores': 6, 'userAgent': 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.1 Mobile/15E148 Safari/604.1'},
                      'timings': {
                        'arranque desde la carga': {'n': 1, 'p50': 4210, 'p90': 4210, 'max': 4210},
                        'sync': {'n': 4, 'p50': 820, 'p90': 1900, 'max': 2300},
                        'pantalla:pestaña Saldo': {'n': 6, 'p50': 180, 'p90': 420, 'max': 610},
                        'pantalla:AccountPage': {'n': 3, 'p50': 95, 'p90': 140, 'max': 160},
                        'db:select': {'n': 900, 'p50': 1.2, 'p90': 6.5, 'max': 88},
                        'db:transacción': {'n': 12, 'p50': 30, 'p90': 120, 'max': 260},
                      },
                      'frames': {'n': 5400, 'slow': 640, 'verySlow': 120, 'build': {'p90': 9.5}, 'raster': {'p90': 21}, 'total': {'p90': 28, 'max': 410}},
                      'memory': {'kind': null, 'samples': []},
                      'storage': 18400000,
                      'counters': {'reinicios tras segundo plano': 1},
                      'events': ['20:58:01 pantalla pestaña Saldo 610 ms', '20:58:30 db transacción 260 ms'],
                    },
                  },
              ],
            },
          ('GET', 'settings') => {
              'settings': {
                'registration': {'value': '0', 'fromEnv': false},
                'log': {'value': 'info', 'fromEnv': true},
                'backup_keep': {'value': '14', 'fromEnv': true},
                'backup_hour': {'value': '3', 'fromEnv': false},
                'invite_days': {'value': '7', 'fromEnv': false},
                'update_check': {'value': '1', 'fromEnv': false},
              },
            },
          ('GET', 'update') || ('POST', 'update/check') => {
              'current': appVersion, 'latest': appVersion, 'available': false, 'notes': '## TupuCash $appVersion\n\n- Novedad uno',
              'url': 'https://github.com/x/releases/tag/v$appVersion', 'checkedAt': now, 'error': null, 'enabled': true,
              'selfUpdate': true, 'docker': false, 'status': null, 'pending': false,
            },
          ('GET', 'audit') => {
              'audit': [
                {'at': now, 'user': 'ana', 'action': 'jar.member.role', 'target': 'Casa', 'detail': 'marta → editor'},
                {'at': now, 'user': 'ana', 'action': 'login', 'target': '', 'detail': '192.168.1.20'},
              ],
            },
          _ => {'ok': true},
        };
        final status = path == 'session' && !loggedIn ? 401 : 200;
        return http.Response.bytes(utf8.encode(jsonEncode(body)), status, headers: {'content-type': 'application/json'});
      });

  const sizes = [
    ('movil-estrecho', 360.0, 760.0, 3.0, 1.3),
    ('movil', 411.0, 891.0, 2.625, 1.0),
    ('escritorio', 1280.0, 820.0, 1.0, 1.0),
  ];

  for (final (name, w, h, dpr, text) in sizes) {
    testWidgets('panel: entrar y todas las secciones sin desbordes ($name)', (tester) async {
      tester.view.physicalSize = Size(w * dpr, h * dpr);
      tester.view.devicePixelRatio = dpr;
      tester.platformDispatcher.textScaleFactorTestValue = text;
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      tester.platformDispatcher.localeTestValue = const Locale('es');
      tester.platformDispatcher.localesTestValue = const [Locale('es')];
      addTearDown(() {
        tester.view.reset();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
        tester.platformDispatcher.clearPlatformBrightnessTestValue();
        tester.platformDispatcher.clearLocaleTestValue();
        tester.platformDispatcher.clearLocalesTestValue();
      });
      calls.clear();
      loggedIn = false;
      var n = 0;
      Future<void> shot(String what) async {
        if (shotsDir == null) return;
        final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(shotKey));
        await tester.runAsync(() async {
          final img = await boundary.toImage(pixelRatio: 1);
          final png = await img.toByteData(format: ui.ImageByteFormat.png);
          File('$shotsDir/panel-$name-${(n++).toString().padLeft(2, '0')}-$what.png')
            ..createSync(recursive: true)
            ..writeAsBytesSync(png!.buffer.asUint8List());
        });
      }

      Future<void> settle() => tester.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 10));

      await tester.pumpWidget(RepaintBoundary(key: shotKey, child: AdminApp(client: AdminClient(fakeServer()))));
      await settle();
      expect(find.text('Entrar'), findsOneWidget);
      await shot('entrar');
      await tester.enterText(find.byType(TextField).first, 'ana');
      await tester.enterText(find.byType(TextField).last, 'secreta123');
      await tester.tap(find.text('Entrar'));
      await settle();
      expect(calls, contains('POST login'));
      expect(find.text('Resumen'), findsWidgets);
      await shot('resumen');

      final wide = w >= 900;
      if (wide) expect(find.text('Cliente'), findsOneWidget, reason: 'cambiar al cliente web, abajo del menú');
      for (final section in ['Usuarios', 'Huchas', 'Invitaciones', 'Copias', 'Errores', 'Rendimiento', 'Configuración', 'Registro']) {
        if (!wide) {
          await tester.tap(find.byTooltip(MaterialLocalizations.of(tester.element(find.byType(Scaffold).first)).openAppDrawerTooltip));
          await settle();
        }
        await tester.tap(find.text(section).last);
        await settle();
        await shot(section.toLowerCase());
        if (section == 'Rendimiento') {
          // Lo medido en un iPhone: fotogramas, tiempos, pantallas, base de datos, memoria (Safari no la da) y lo lento.
          await tester.tap(find.textContaining('Safari en iPhone'));
          await settle();
          expect(find.textContaining('11 % lentos'), findsOneWidget);
          await shot('rendimiento-detalle');
          final list = find.descendant(of: find.byType(AlertDialog), matching: find.byType(Scrollable)).first;
          await tester.scrollUntilVisible(find.textContaining('pestaña Saldo: 18'), 150, scrollable: list);
          await tester.scrollUntilVisible(find.textContaining('Safari y Firefox no lo dan'), 150, scrollable: list);
          await settle();
          await shot('rendimiento-detalle-abajo');
          await tester.tap(find.text('Cerrar'));
          await settle();
        }
      }
      // «Atrás» del navegador (o el gesto de Android): vuelve a la sección anterior en vez de salir; con el menú abierto,
      // lo cierra.
      String title() => (tester.widget<Text>(find.descendant(of: find.byType(AppBar).last, matching: find.byType(Text)).first)).data!;
      expect(title(), 'Registro');
      await tester.binding.handlePopRoute();
      await settle();
      expect(title(), 'Configuración');
      if (!wide) {
        await tester.tap(find.byTooltip(MaterialLocalizations.of(tester.element(find.byType(Scaffold).first)).openAppDrawerTooltip));
        await settle();
        await tester.binding.handlePopRoute();
        await settle();
        expect(find.byType(Drawer), findsNothing, reason: 'cierra el menú');
        expect(title(), 'Configuración');
      }
      // Detalle de un usuario: los dispositivos con su nombre entero en una línea (no letra a letra en el móvil).
      if (!wide) {
        await tester.tap(find.byTooltip(MaterialLocalizations.of(tester.element(find.byType(Scaffold).first)).openAppDrawerTooltip));
        await settle();
      }
      await tester.tap(find.text('Usuarios').last);
      await settle();
      await tester.tap(find.textContaining('Ana (ana)').first);
      await settle();
      await tester.ensureVisible(find.text('OnePlus CPH2663'));
      await settle();
      final nameSize = tester.getSize(find.text('OnePlus CPH2663'));
      expect(nameSize.height, lessThan(30 * text), reason: 'el nombre del dispositivo cabe en una línea');
      expect(find.text('Cerrar sesión'), findsOneWidget, reason: 'solo el que sigue conectado');
      // El de la sesión cerrada se puede eliminar de la lista.
      await tester.tap(find.text('Eliminar'));
      await settle();
      expect(calls, contains('DELETE devices/d2/record'));
      expect(find.text('Galaxy Tab S9 Ultra'), findsNothing);
      await shot('usuario');
      await tester.tap(find.text('Cerrar'));
      await settle();

      // Color del panel: se guarda en el servidor y cambia el tema al momento.
      if (!wide) {
        await tester.tap(find.byTooltip(MaterialLocalizations.of(tester.element(find.byType(Scaffold).first)).openAppDrawerTooltip));
        await settle();
      }
      await tester.tap(find.text('Configuración').last);
      await settle();
      await tester.dragUntilVisible(find.text('Violeta'), find.byType(ListView).first, const Offset(0, -200));
      await tester.ensureVisible(find.text('Violeta'));
      await settle();
      await tester.tap(find.text('Violeta'));
      await settle();
      expect(calls, contains('PUT me/accent'));
      expect(adminAccent.value, 'violet');
      await shot('acento');
      adminAccent.value = 'green';
      await settle();

      // Detalle de una hucha (miembros y acciones).
      if (!wide) {
        await tester.tap(find.byTooltip(MaterialLocalizations.of(tester.element(find.byType(Scaffold).first)).openAppDrawerTooltip));
        await settle();
      }
      await tester.tap(find.text('Huchas').last);
      await settle();
      await tester.tap(find.textContaining('Casa con un nombre').first);
      await settle();
      expect(find.text('Miembros'), findsOneWidget);
      await shot('hucha');

      // Borrar una hucha: el botón solo se activa al escribir su nombre (da igual mayúsculas y tildes).
      await tester.ensureVisible(find.text('Borrar hucha'));
      await tester.tap(find.text('Borrar hucha'));
      await settle();
      expect(find.text('Escribe el nombre de la hucha para confirmar:'), findsOneWidget);
      await shot('borrar-hucha');
      FilledButton delete() => tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Borrar'));
      expect(delete().onPressed, isNull);
      await tester.enterText(find.byType(TextField).last, 'casa con un nombre');
      await tester.pump();
      expect(delete().onPressed, isNull);
      await tester.enterText(find.byType(TextField).last, 'CASA con un nombre bastante largo ');
      await tester.pump();
      expect(delete().onPressed, isNotNull);
      await tester.tap(find.widgetWithText(FilledButton, 'Borrar'));
      await settle();
      expect(calls, contains('DELETE jars/J1'));
      await tester.pump(const Duration(seconds: 5));
      await settle();

      // Varias a la vez: se seleccionan y se confirma escribiendo tres palabras al azar.
      calls.clear();
      await tester.tap(find.text('Seleccionar'));
      await settle();
      await tester.tap(find.byType(Checkbox).first);
      await tester.tap(find.text('Viaje'));
      await settle();
      expect(find.text('Borrar (2)'), findsOneWidget);
      await shot('seleccion');
      await tester.tap(find.text('Borrar (2)'));
      await settle();
      final words = tester.widget<SelectableText>(find.byType(SelectableText).last).data!;
      expect(words.split(' '), hasLength(3));
      await shot('borrar-varias');
      expect(delete().onPressed, isNull);
      await tester.enterText(find.byType(TextField).last, words.toUpperCase());
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Borrar'));
      await settle();
      // La base se compacta solo tras la última.
      expect(calls.where((c) => c.startsWith('DELETE')), ['DELETE jars/J1?compact=0', 'DELETE jars/J2']);
      expect(find.text('2 huchas borradas'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await settle();

      // Copias: cuántas se guardan, la hora y compactar.
      if (!wide) {
        await tester.tap(find.byTooltip(MaterialLocalizations.of(tester.element(find.byType(Scaffold).first)).openAppDrawerTooltip));
        await settle();
      }
      await tester.tap(find.text('Copias').last);
      await settle();
      await tester.tap(find.text('Compactar la base de datos'));
      await settle();
      expect(calls, contains('POST compact'));
      await shot('compactada');
    });
  }
}
