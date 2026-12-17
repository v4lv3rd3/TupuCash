import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tupucash/data/db.dart';
import 'package:tupucash/data/investments.dart';
import 'package:tupucash/data/price_source.dart';
import 'package:tupucash/data/repository.dart';
import 'package:tupucash/main.dart';
import 'package:tupucash/state/providers.dart';
import 'package:tupucash/ui/account_page.dart';
import 'package:tupucash/ui/invest_wizard.dart';

/// Precios de mentira: un fondo en euros a 80 €.
class _Source implements PriceSource {
  @override
  Future<List<PriceQuote>> search(String q, {String? currency, bool crypto = false}) async => [
        PriceQuote(symbol: 'VUS.F', name: 'Vanguard U.S. 500 Stk Idx € Acc', currency: 'EUR', price: 80, date: DateTime(2026, 12, 11), exchange: 'Frankfurt', type: 'fund'),
      ];
  @override
  Future<List<(DateTime, double)>> history(String symbol, DateTime from) async => [(DateTime(2026, 12, 11), 80.0)];
  @override
  Future<List<(DateTime, double)>> fxHistory(String from, String to, DateTime start) async => [(DateTime(2026, 1, 1), 1.0)];
}

/// Asistente de inversión: «fondos en un bróker» crea la cuenta de efectivo y una cuenta por fondo, enlazadas (cuenta
/// asociada); «cartera» crea una cuenta con sus fondos dentro. A tres tamaños, sin nada cortado. Con `SHOTS_DIR`, capturas.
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
    Future<(AppDatabase, Repository, String)> start(WidgetTester tester) async {
      late AppDatabase db;
      late Repository repo;
      late String jarId;
      await tester.runAsync(() async {
        db = AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
        repo = Repository(db);
        jarId = await repo.ensureDefaultJar('es');
        await repo.setPref('tutorialDone', '1');
      });
      tester.view.physicalSize = Size(w * dpr, h * dpr);
      tester.view.devicePixelRatio = dpr;
      tester.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(() {
        tester.view.reset();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
      });
      await tester.pumpWidget(ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(repo),
          investmentsProvider.overrideWithValue(Investments(repo, source: _Source())),
          initialSettingsProvider.overrideWithValue(AppSettings(accent: 'green', theme: 'dark', locale: 'es', jarId: jarId)),
        ],
        child: const TupuCashApp(),
      ));
      await settle(tester);
      // ignore: unawaited_futures
      InvestWizardPage.open(tester.element(find.byType(Scaffold).first));
      await settle(tester);
      return (db, repo, jarId);
    }

    Future<void> shot(WidgetTester tester, String what) async {
      if (shots == null) return;
      await expectLater(find.byType(Scaffold).last, matchesGoldenFile('$shots/$name-$what.png'));
    }

    /// Escribir en el campo con esa etiqueta del asistente (desplazándose hasta él si hace falta).
    Future<void> fill(WidgetTester tester, String label, String value) async {
      final f = find.widgetWithText(TextField, label);
      await tester.scrollUntilVisible(f, 200, scrollable: find.descendant(of: find.byType(InvestWizardPage), matching: find.byType(Scrollable)).first);
      await settle(tester);
      await tester.enterText(f, value);
      await settle(tester);
    }

    Future<void> tapText(WidgetTester tester, String t) async {
      // La lista de la pantalla de arriba (el asistente o la de buscar el fondo).
      final list = find.descendant(of: find.byType(ListView).last, matching: find.byType(Scrollable));
      if (find.text(t).evaluate().isEmpty && list.evaluate().isNotEmpty) {
        await tester.scrollUntilVisible(find.text(t), 200, scrollable: list.first);
        await settle(tester);
      }
      final f = find.text(t).last;
      await tester.ensureVisible(f);
      await settle(tester);
      await tester.tap(f);
      await settle(tester);
    }

    testWidgets('asistente: fondos en un bróker ($name)', (tester) async {
      final (db, repo, _) = await start(tester);
      expect(find.text('¿Cómo lo tienes?'), findsOneWidget);
      await shot(tester, 'pregunta');
      await tapText(tester, 'Fondos en un banco o bróker, cada uno por su lado');
      await fill(tester, 'Nombre de la cuenta de efectivo', 'MyInvestor');
      await shot(tester, 'broker');
      await tapText(tester, 'Añadir fondo');
      // La búsqueda del fondo de siempre.
      await tester.enterText(find.byType(TextField).first, 'IE0032126645');
      await tapText(tester, 'Buscar');
      await tapText(tester, 'Vanguard U.S. 500 Stk Idx € Acc');
      await tester.enterText(find.widgetWithText(TextField, 'Participaciones que tienes hoy'), '12,63');
      await settle(tester);
      FocusManager.instance.primaryFocus?.unfocus();
      await settle(tester);
      await tapText(tester, 'Guardar');
      expect(find.byType(InvestWizardPage), findsOneWidget);
      expect(find.text('Vanguard U.S. 500 Stk Idx € Acc'), findsOneWidget);
      await shot(tester, 'broker-fondo');
      await tester.runAsync(() async {
        final accs = await (db.select(db.accounts)..where((a) => a.deletedAt.isNull())).get();
        final cash = accs.firstWhere((a) => a.name == 'MyInvestor');
        final fund = accs.firstWhere((a) => a.name == 'Vanguard U.S. 500 Stk Idx € Acc');
        expect(cash.group, 'available');
        expect(fund.assetId, isNotNull, reason: 'se sigue por participaciones');
        expect(fund.cashAccountId, cash.id, reason: 'enlazados: la de efectivo es su cuenta asociada');
        expect(accs.where((a) => a.name == 'Fondo'), isEmpty, reason: 'no queda ninguna cuenta a medias');
      });
      // Si se sale sin elegir fondo, la cuenta no se queda.
      await tapText(tester, 'Añadir otro fondo');
      await tester.binding.handlePopRoute();
      await settle(tester);
      await tester.runAsync(() async {
        final accs = await (db.select(db.accounts)..where((a) => a.deletedAt.isNull())).get();
        expect(accs.where((a) => a.group == 'investment').length, 1);
      });
      await tapText(tester, 'Terminar');
      expect(find.byType(InvestWizardPage), findsNothing);
      expect(find.byType(AccountPage), findsOneWidget, reason: 'abre la ficha del fondo');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() => db.close());
    });

    testWidgets('asistente: cartera ($name)', (tester) async {
      final (db, _, _) = await start(tester);
      await tapText(tester, 'Una cartera que lo reparte sola');
      await fill(tester, 'Nombre de la cuenta', 'Indexa Capital');
      await tapText(tester, 'Crear la cartera');
      await shot(tester, 'cartera');
      final finish = find.widgetWithText(FilledButton, 'Terminar');
      await tester.scrollUntilVisible(finish, 200,
          scrollable: find.descendant(of: find.byType(InvestWizardPage), matching: find.byType(Scrollable)).first);
      expect(tester.widget<FilledButton>(finish).onPressed, isNull, reason: 'sin fondos no se termina (quedaría vacía)');
      await tapText(tester, 'Añadir fondo');
      await tester.enterText(find.byType(TextField).first, 'IE0032126645');
      await tapText(tester, 'Buscar');
      await tapText(tester, 'Vanguard U.S. 500 Stk Idx € Acc');
      await tester.enterText(find.widgetWithText(TextField, 'Participaciones que tienes hoy'), '3');
      await settle(tester);
      FocusManager.instance.primaryFocus?.unfocus();
      await settle(tester);
      await tapText(tester, 'Guardar');
      expect(find.text('Vanguard U.S. 500 Stk Idx € Acc'), findsOneWidget);
      await shot(tester, 'cartera-fondo');
      await tester.runAsync(() async {
        final accs = await (db.select(db.accounts)..where((a) => a.deletedAt.isNull() & a.group.equals('investment'))).get();
        expect(accs.single.name, 'Indexa Capital');
        expect(accs.single.assetId, isNull, reason: 'es una cartera: los fondos van en posiciones');
        expect((await (db.select(db.positions)..where((p) => p.deletedAt.isNull())).get()).length, 1);
      });
      await tapText(tester, 'Terminar');
      expect(find.byType(AccountPage), findsOneWidget, reason: 'abre la ficha de la cartera');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() => db.close());
    });
  }

  testWidgets('asistente: con una cuenta de efectivo que ya existe', (tester) async {
    late AppDatabase db;
    late String jarId;
    await tester.runAsync(() async {
      db = AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
      final repo = Repository(db);
      jarId = await repo.ensureDefaultJar('es');
      await repo.setPref('tutorialDone', '1');
    });
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    final repo = Repository(db);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(repo),
        investmentsProvider.overrideWithValue(Investments(repo, source: _Source())),
        initialSettingsProvider.overrideWithValue(AppSettings(accent: 'green', theme: 'dark', locale: 'es', jarId: jarId)),
      ],
      child: const TupuCashApp(),
    ));
    await settle(tester);
    // ignore: unawaited_futures
    InvestWizardPage.open(tester.element(find.byType(Scaffold).first));
    await settle(tester);
    await tester.tap(find.text('Fondos en un banco o bróker, cada uno por su lado'));
    await settle(tester);
    await tester.tap(find.text('Ya la tengo'));
    await settle(tester);
    await tester.tap(find.text('Cuenta asociada'));
    await settle(tester);
    await tester.tap(find.textContaining('Banco').last);
    await settle(tester);
    final list = find.descendant(of: find.byType(InvestWizardPage), matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.text('Añadir fondo'), 200, scrollable: list);
    await tester.tap(find.text('Añadir fondo'));
    await settle(tester);
    await tester.enterText(find.byType(TextField).first, 'IE0032126645');
    await tester.tap(find.text('Buscar'));
    await settle(tester);
    await tester.tap(find.text('Vanguard U.S. 500 Stk Idx € Acc').last);
    await settle(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Participaciones que tienes hoy'), '1');
    FocusManager.instance.primaryFocus?.unfocus();
    await settle(tester);
    final save = find.text('Guardar');
    await tester.ensureVisible(save);
    await settle(tester);
    await tester.tap(save);
    await settle(tester);
    await tester.runAsync(() async {
      final accs = await (db.select(db.accounts)..where((a) => a.deletedAt.isNull())).get();
      final bank = accs.firstWhere((a) => a.name == 'Banco');
      expect(accs.firstWhere((a) => a.group == 'investment').cashAccountId, bank.id);
      expect(accs.where((a) => a.group == 'available').length, 2, reason: 'no crea otra cuenta de efectivo (Efectivo y Banco)');
    });
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => db.close());
  });

  testWidgets('«Nueva cuenta» → Inversión ofrece el asistente', (tester) async {
    late AppDatabase db;
    late String jarId;
    await tester.runAsync(() async {
      db = AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
      final repo = Repository(db);
      jarId = await repo.ensureDefaultJar('es');
      await repo.setPref('tutorialDone', '1');
    });
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(Repository(db)),
        initialSettingsProvider.overrideWithValue(AppSettings(accent: 'green', theme: 'dark', locale: 'es', jarId: jarId)),
      ],
      child: const TupuCashApp(),
    ));
    await settle(tester);
    await tester.tap(find.text('Saldo').last);
    await settle(tester);
    await tester.tap(find.text('Nueva cuenta').last);
    await settle(tester);
    expect(find.textContaining('Te ayudo a montarlo'), findsNothing, reason: 'solo con el tipo Inversión');
    await tester.tap(find.text('Inversión').last);
    await settle(tester);
    await tester.tap(find.textContaining('Te ayudo a montarlo'));
    await settle(tester);
    expect(find.byType(InvestWizardPage), findsOneWidget);
    await tester.runAsync(() async {
      expect((await db.select(db.accounts).get()).where((a) => a.group == 'investment'), isEmpty, reason: 'no crea la cuenta suelta');
    });
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => db.close());
  });
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pump(const Duration(milliseconds: 100));
  }
}
