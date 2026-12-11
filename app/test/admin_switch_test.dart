import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tupucash/data/db.dart';
import 'package:tupucash/data/repository.dart';
import 'package:tupucash/main.dart';
import 'package:tupucash/state/providers.dart';
import 'package:tupucash/state/sync_provider.dart';
import 'package:tupucash/ui/app_switch.dart';

void main() {
  setUpAll(() async {
    await (FontLoader('PlusJakartaSans')..addFont(rootBundle.load('assets/fonts/PlusJakartaSans.ttf'))).load();
  });

  Future<void> pump(WidgetTester tester, Size size) async {
    late Repository repo;
    late String jarId;
    await tester.runAsync(() async {
      repo = Repository(AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true)));
      jarId = await repo.ensureDefaultJar('es');
      await repo.setPref('inflation.source', 'off');
    });
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(repo),
        initialSettingsProvider.overrideWithValue(AppSettings(accent: 'blue', theme: 'dark', locale: 'es', jarId: jarId)),
      ],
      child: const TupuCashApp(),
    ));
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  void setAdmin(WidgetTester tester, String? url) =>
      ProviderScope.containerOf(tester.element(find.byType(MaterialApp))).read(adminPanelUrlProvider.notifier).state = url;

  testWidgets('Cliente/Admin: abajo de Más y, en tablet u ordenador, también compacto abajo de la barra lateral', (tester) async {
    await pump(tester, const Size(1400, 900));
    expect(find.byType(AppSwitch), findsNothing, reason: 'sin ser administrador no sale');
    setAdmin(tester, 'https://casa.lan:8444/');
    await tester.pump();
    expect(find.byWidgetPredicate((w) => w is AppSwitch && w.compact), findsOneWidget, reason: 'en la barra lateral');
    final shots = Platform.environment['SHOTS_DIR'];
    if (shots != null) await expectLater(find.byType(MaterialApp), matchesGoldenFile('$shots/tablet-cliente-admin.png'));
    await tester.tap(find.text('Más').last);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.byWidgetPredicate((w) => w is AppSwitch && !w.compact), findsOneWidget, reason: 'abajo de Más');
    expect(tester.takeException(), isNull);
  });

  testWidgets('en el móvil: solo el de Más (sin barra lateral)', (tester) async {
    await pump(tester, const Size(411, 891));
    setAdmin(tester, 'https://casa.lan:8444/');
    await tester.pump();
    expect(find.byWidgetPredicate((w) => w is AppSwitch && w.compact), findsNothing);
    await tester.tap(find.text('Más').last);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.scrollUntilVisible(find.byType(AppSwitch), 300, scrollable: find.byType(Scrollable).first);
    expect(find.byType(AppSwitch), findsOneWidget);
  });
}
