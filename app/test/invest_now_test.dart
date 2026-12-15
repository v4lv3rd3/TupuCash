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
import 'package:tupucash/ui/account_page.dart';
import 'package:tupucash/ui/fund.dart';

/// Ficha de una cuenta de inversión: «Invertir ahora» (una aportación puntual, sin programar) y su «cuenta asociada»
/// (de ahí sale el dinero por defecto). A tres tamaños, sin nada cortado. Con `SHOTS_DIR=carpeta` guarda capturas.
void main() {
  final shots = Platform.environment['SHOTS_DIR'];
  setUpAll(() async {
    await (FontLoader('PlusJakartaSans')..addFont(rootBundle.load('assets/fonts/PlusJakartaSans.ttf'))).load();
  });

  const sizes = [
    ('movil-estrecho', 360.0, 760.0, 3.0, 1.3),
    ('movil', 411.0, 891.0, 2.625, 1.0),
    ('escritorio', 1280.0, 820.0, 1.0, 1.0),
  ];

  for (final (name, w, h, dpr, text) in sizes) {
    testWidgets('invertir ahora desde la cuenta asociada ($name)', (tester) async {
      late AppDatabase db;
      late Repository repo;
      late String jarId, broker, fund;
      await tester.runAsync(() async {
        db = AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
        repo = Repository(db);
        jarId = await repo.ensureDefaultJar('es');
        broker = await repo.createAccount(jarId: jarId, name: 'MyInvestor cuenta remunerada', group: 'available', currency: 'EUR', openingMinor: 100000, locale: 'es');
        fund = await repo.createAccount(jarId: jarId, name: 'Vanguard U.S. 500 Stock Index', group: 'investment', currency: 'EUR', openingMinor: 0, locale: 'es');
        await db.customStatement('UPDATE accounts SET cash_account_id = ? WHERE id = ?', [broker, fund]);
      });
      tester.view.physicalSize = Size(w * dpr, h * dpr);
      tester.view.devicePixelRatio = dpr;
      tester.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(() {
        tester.view.reset();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
      });
      Future<void> settle() async {
        for (var i = 0; i < 8; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      Future<void> shot(String what) async {
        if (shots == null) return;
        await expectLater(find.byType(Scaffold).last, matchesGoldenFile('$shots/$name-$what.png'));
      }

      await tester.pumpWidget(ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(repo),
          initialSettingsProvider.overrideWithValue(AppSettings(accent: 'green', theme: 'dark', locale: 'es', jarId: jarId)),
        ],
        child: const TupuCashApp(),
      ));
      await settle();
      tester.state<NavigatorState>(find.byType(Navigator).first).push(MaterialPageRoute<void>(builder: (_) => AccountPage(accountId: fund)));
      await settle();
      final list = find.descendant(of: find.byType(AccountPage), matching: find.byType(Scrollable)).first;
      await tester.scrollUntilVisible(find.text('Invertir ahora'), 200, scrollable: list);
      await settle();
      expect(find.text('Cuenta asociada'), findsOneWidget);
      expect(find.text('MyInvestor cuenta remunerada'), findsOneWidget);
      await shot('ficha');

      await tester.tap(find.text('Invertir ahora'));
      await settle();
      expect(find.byType(InvestNowPage), findsOneWidget);
      expect(find.text('MyInvestor cuenta remunerada'), findsOneWidget, reason: 'sale de la cuenta asociada por defecto');
      await tester.enterText(find.byType(TextField), '251');
      await settle();
      await shot('invertir-ahora');
      await tester.tap(find.text('Guardar'));
      await settle();
      expect(find.byType(InvestNowPage), findsNothing);
      await tester.runAsync(() async {
        final bs = {for (final b in await repo.watchAccounts(jarId).first) b.account.id: b.balanceMinor};
        expect(bs[broker], 100000 - 25100);
        expect(bs[fund], 25100);
      });
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() => db.close());
    });
  }
}
