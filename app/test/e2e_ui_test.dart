import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tupucash/data/db.dart';
import 'package:tupucash/data/repository.dart';
import 'package:tupucash/state/providers.dart';
import 'package:tupucash/state/sharing.dart';
import 'package:tupucash/state/sync_provider.dart';
import 'package:tupucash/sync/e2e_keyring.dart';
import 'package:tupucash/ui/e2e_ui.dart';
import 'package:tupucash/ui/theme.dart';

class _Status extends E2eStatusNotifier {
  final E2eStatus initial;
  _Status(this.initial);
  @override
  E2eStatus build() => initial;
}

class _Access extends JarAccessNotifier {
  final Map<String, JarAccess> v;
  _Access(this.v);
  @override
  Map<String, JarAccess> build() => v;
}

/// La pantalla del cifrado de extremo a extremo y la clave de recuperación, a tres tamaños (capturas con SHOTS_DIR).
void main() {
  setUpAll(() async {
    await (FontLoader('PlusJakartaSans')..addFont(rootBundle.load('assets/fonts/PlusJakartaSans.ttf'))).load();
  });
  final shots = Platform.environment['SHOTS_DIR'];
  final key = GlobalKey();

  Future<void> shot(WidgetTester tester, String name) async {
    if (shots == null) return;
    final b = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
    await tester.runAsync(() async {
      final img = await b.toImage(pixelRatio: 1);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      File('$shots/e2e-$name.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  E2eStatus status({E2eLock lock = E2eLock.open, Set<String> enc = const {}, bool account = true}) =>
      (
        available: true,
        lock: lock,
        encrypted: enc,
        hasRecovery: true,
        encryptNew: true,
        asked: true,
        hasAccount: account,
        tampered: const <String>{},
        locked: const <String>{},
        waiting: const <String, Set<String>>{},
        keyChanged: const <String>{},
        fingerprints: const {'u2': '1A2B 3C4D 5E6F 7081 92A3 B4C5 D6E7 F809'},
        myFingerprint: 'ABCD EF01 2345 6789 ABCD EF01 2345 6789',
      );

  Future<(String, String, String)> pump(WidgetTester tester, Size size, double text, E2eStatus st, Widget home) async {
    late Repository repo;
    late String a, b, c;
    await tester.runAsync(() async {
      repo = Repository(AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true)));
      a = await repo.ensureDefaultJar('es');
      b = await repo.createJar('Casa con un nombre bastante largo para ver si cabe', locale: 'es');
      c = await repo.createJar('Viaje', locale: 'es');
    });
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(() {
      tester.view.reset();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
    final members = [const JarMember('u1', 'ana', '', 'owner'), const JarMember('u2', 'luis', '', 'editor')];
    await tester.pumpWidget(RepaintBoundary(
      key: key,
      child: ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(repo),
          e2eStatusProvider.overrideWith(() => _Status(st)),
          jarAccessProvider.overrideWith(() => _Access({c: JarAccess('owner', members)})),
        ],
        child: MaterialApp(
          locale: const Locale('es'),
          supportedLocales: const [Locale('es')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: buildTheme(Accent.byKey('green')),
          home: home,
        ),
      ),
    ));
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    return (a, b, c);
  }

  const sizes = [('movil-estrecho', Size(360, 760), 1.3), ('movil', Size(411, 891), 1.0), ('tablet', Size(1280, 800), 1.0)];

  for (final (name, size, text) in sizes) {
    testWidgets('pantalla del cifrado sin desbordes ($name): cifradas, compartida sin poder, sin cifrar', (tester) async {
      final placeholder = status();
      late (String, String, String) ids;
      ids = await pump(tester, size, text, placeholder, const E2ePage());
      // Con las ids reales: la casa cifrada.
      ProviderScope.containerOf(tester.element(find.byType(E2ePage))).read(e2eStatusProvider.notifier).set(status(enc: {ids.$2}));
      await tester.pump();
      expect(find.text('Cifrado de extremo a extremo'), findsOneWidget);
      expect(find.text('Cifrada'), findsOneWidget);
      expect(find.text('Compartida, sin cifrar'), findsOneWidget);
      final shared = tester.widget<SwitchListTile>(find.ancestor(of: find.text('Viaje'), matching: find.byType(SwitchListTile)));
      expect(shared.onChanged, isNotNull, reason: 'su propietario ya puede cifrar una compartida');
      await tester.scrollUntilVisible(find.text('luis'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.textContaining('1A2B 3C4D'), findsOneWidget, reason: 'la huella de cada compañero');
      expect(tester.takeException(), isNull);
      await shot(tester, '$name-pagina');
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
      await tester.pump();
      // Cerrada en este dispositivo: el aviso con «Abrir con mi contraseña» y nada se puede tocar.
      ProviderScope.containerOf(tester.element(find.byType(E2ePage))).read(e2eStatusProvider.notifier)
          .set(status(lock: E2eLock.needsPassword, enc: {ids.$2}, account: false));
      await tester.pump();
      expect(find.text('Abrir con mi contraseña'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await shot(tester, '$name-cerrada');
    });
  }

  testWidgets('la clave de recuperación: no se puede seguir sin decir que se ha guardado', (tester) async {
    await pump(tester, const Size(411, 891), 1.0, status(), Builder(
      builder: (context) => Scaffold(body: Center(child: TextButton(onPressed: () => showE2eRecovery(context, 'ABCD-EFGH-JKMN-PQRS-TVWX-YZ01-2345-6789-ABCD-EFGH-JKMN-PQRS-TVWX-YZ'), child: const Text('ver')))),
    ));
    await tester.tap(find.text('ver'));
    await tester.pumpAndSettle();
    expect(find.textContaining('ABCD-EFGH'), findsOneWidget);
    final cont = find.widgetWithText(FilledButton, 'Continuar');
    expect(tester.widget<FilledButton>(cont).onPressed, isNull);
    await shot(tester, 'recuperacion');
    await tester.tap(find.text('Ya la he guardado'));
    await tester.pump();
    expect(tester.widget<FilledButton>(cont).onPressed, isNotNull);
    await tester.tap(cont);
    await tester.pumpAndSettle();
    expect(find.textContaining('ABCD-EFGH'), findsNothing);
  });
}
