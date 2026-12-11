import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tupucash/core/ids.dart';
import 'package:tupucash/data/db.dart';
import 'package:tupucash/data/repository.dart';
import 'package:tupucash/main.dart';
import 'package:tupucash/state/providers.dart';
import 'package:tupucash/ui/inflation_page.dart';
import 'package:tupucash/ui/remuneration_calc.dart';
import 'package:tupucash/ui/reports.dart';

void main() {
  setUpAll(() async {
    await (FontLoader('PlusJakartaSans')..addFont(rootBundle.load('assets/fonts/PlusJakartaSans.ttf'))).load();
  });

  // La lista de la pantalla (los campos de texto también llevan un Scrollable, pero horizontal).
  final vertical = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first;
  late AppDatabase db;
  late Repository repo;
  late String jarId;

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> pump(WidgetTester tester, Widget page, {Size size = const Size(411, 891), double text = 1, bool inflation = false}) async {
    await tester.runAsync(() async {
      db = AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
      repo = Repository(db);
      jarId = await repo.ensureDefaultJar('es');
      // Inflación desactivada en estas pruebas: que no se intente pedir nada al INE.
      await repo.setPref('inflation.source', inflation ? 'device' : 'off');
      if (inflation) {
        // Datos recién bajados (no toca pedir nada): IPC que sube un 0,25 % al mes desde 2023.
        final pts = <List<Object>>[];
        var v = 100.0;
        for (var i = 0; i < 48; i++) {
          final d = DateTime(2023, 1 + i, 1);
          pts.add(['${d.year}-${d.month.toString().padLeft(2, '0')}', v]);
          v *= 1.0025;
        }
        await repo.setPref('inflation.data', jsonEncode({'source': 'device', 'fetchedAt': DateTime.now().millisecondsSinceEpoch, 'points': pts}));
      }
      final now = nowMs();
      Future<void> acc(String name, int opening, String rate, {int? cap}) async {
        final id = await repo.createAccount(jarId: jarId, name: name, group: 'available', currency: 'EUR', locale: 'es', openingMinor: opening);
        await db.into(db.interestRules).insert(InterestRulesCompanion.insert(
            id: newId(), createdAt: now, updatedAt: now, jarId: jarId, accountId: id, validFrom: '2020-01-01', rate: rate,
            withholdingPct: const Value('19'), capMinor: Value(cap)));
      }

      await acc('Cuenta X', 600000, '4,5');
      await acc('Cuenta Y', 150000, '11', cap: 300000);
      await acc('Cuenta Z', 900000, '2');
    });
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(repo),
        initialSettingsProvider.overrideWithValue(AppSettings(accent: 'blue', theme: 'dark', locale: 'es', jarId: jarId)),
      ],
      child: const TupuCashApp(),
    ));
    await settle(tester);
    tester.state<NavigatorState>(find.byType(Navigator).first).push(MaterialPageRoute<void>(builder: (_) => page));
    await settle(tester);
  }

  testWidgets('calculadora: las tres cuentas, la evolución y el objetivo de 200 € netos', (tester) async {
    await pump(tester, const RemunerationCalcPage());
    expect(find.text('Calculadora de remuneración'), findsOneWidget);
    expect(find.text('Cuenta X'), findsOneWidget);
    expect(find.text('Cuenta Y'), findsOneWidget);
    expect(find.textContaining('11 % TAE'), findsOneWidget);
    expect(find.textContaining('límite 3000'), findsNothing, reason: 'los miles con su separador');
    expect(find.text('Saldo final'), findsOneWidget);
    expect(tester.takeException(), isNull);
    if (const bool.fromEnvironment('SHOTS')) {
      await expectLater(find.byType(Scaffold).last, matchesGoldenFile('/nobackup/tmp/shots-calc/evolucion.png'));
    }
    // Objetivo: 200 € netos al mes → 3.000 en Y y el resto en X; Z nada.
    await tester.tap(find.text('Objetivo'));
    await settle(tester);
    expect(find.text('Necesitas en total'), findsOneWidget);
    expect(find.textContaining('63.06'), findsWidgets);
    await tester.scrollUntilVisible(find.text('246,91 € al mes'), 300, scrollable: vertical);
    expect(find.text('246,91 € al mes'), findsOneWidget, reason: '200 netos con un 19 % de retención');
    await tester.scrollUntilVisible(find.textContaining('De «Cuenta Z» a «Cuenta Y»'), 300, scrollable: vertical);
    expect(find.textContaining('De «Cuenta Z» a «Cuenta X»'), findsOneWidget);
    if (const bool.fromEnvironment('SHOTS')) {
      await expectLater(find.byType(Scaffold).last, matchesGoldenFile('/nobackup/tmp/shots-calc/objetivo.png'));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('calculadora: quitar una cuenta y añadir una aportación cambia la evolución', (tester) async {
    await pump(tester, const RemunerationCalcPage());
    String finalBalance() {
      final label = find.text('Saldo final');
      final card = find.ancestor(of: label, matching: find.byType(Container)).first;
      return (find.descendant(of: card, matching: find.byType(Text)).evaluate().map((e) => (e.widget as Text).data).whereType<String>()).join('|');
    }

    final before = finalBalance();
    await tester.tap(find.byType(Switch).at(2)); // fuera la Z
    await settle(tester);
    final without = finalBalance();
    expect(without, isNot(before));
    await tester.scrollUntilVisible(find.text('Añadir aportación o retirada'), 200, scrollable: vertical);
    await tester.tap(find.text('Añadir aportación o retirada'));
    await settle(tester);
    expect(find.text('Aportación o retirada'), findsOneWidget);
    await tester.tap(find.text('Guardar'));
    await settle(tester);
    expect(find.textContaining('100,00 € · Cada mes'), findsOneWidget);
    expect(finalBalance(), isNot(without));
    expect(tester.takeException(), isNull);
  });

  testWidgets('calculadora en móvil estrecho con letra grande y en pantalla ancha: nada se sale', (tester) async {
    await pump(tester, const RemunerationCalcPage(), size: const Size(320, 640), text: 1.3);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Objetivo'));
    await settle(tester);
    expect(tester.takeException(), isNull);
    if (const bool.fromEnvironment('SHOTS')) {
      await expectLater(find.byType(Scaffold).last, matchesGoldenFile('/nobackup/tmp/shots-calc/estrecho.png'));
    }
  });

  testWidgets('calculadora a dos columnas en pantalla ancha', (tester) async {
    await pump(tester, const RemunerationCalcPage(), size: const Size(1400, 900));
    expect(find.text('Saldo final'), findsOneWidget);
    expect(tester.takeException(), isNull);
    if (const bool.fromEnvironment('SHOTS')) {
      await expectLater(find.byType(Scaffold).last, matchesGoldenFile('/nobackup/tmp/shots-calc/ancha.png'));
    }
  });

  testWidgets('inflación: ajustes y el informe sin datos activados', (tester) async {
    await pump(tester, const InflationPage());
    expect(find.text('Inflación'), findsOneWidget);
    expect(find.text('Desactivada'), findsWidgets);
    expect(find.text('Media de los últimos 12 meses'), findsOneWidget);
    expect(find.text('Últimos 12 meses (variación anual)'), findsOneWidget, reason: 'con los datos que vienen con la app');
    expect(tester.takeException(), isNull);
    if (const bool.fromEnvironment('SHOTS')) {
      await expectLater(find.byType(Scaffold).last, matchesGoldenFile('/nobackup/tmp/shots-calc/inflacion.png'));
    }
    // Informe con la inflación desactivada: lo dice y lleva a Ajustes.
    tester.state<NavigatorState>(find.byType(Navigator).first)
        .push(MaterialPageRoute<void>(builder: (_) => const ReportPage(type: ReportType.inflation)));
    await settle(tester);
    expect(find.textContaining('Activa la inflación'), findsOneWidget);
  });

  testWidgets('con inflación: rentabilidad real, dinero de hoy y el informe frente a la inflación', (tester) async {
    await pump(tester, const RemunerationCalcPage(), inflation: true);
    expect(find.textContaining('Rentabilidad real'), findsNWidgets(3));
    expect(find.textContaining('pierde poder de compra'), findsOneWidget, reason: 'la del 2 % con un 19 % de retención');
    await tester.scrollUntilVisible(find.text('En dinero de hoy'), 300, scrollable: vertical);
    await tester.tap(find.text('En dinero de hoy'));
    await settle(tester);
    expect(find.textContaining('dinero de hoy'), findsWidgets);
    expect(tester.takeException(), isNull);
    tester.state<NavigatorState>(find.byType(Navigator).first)
        .push(MaterialPageRoute<void>(builder: (_) => const ReportPage(type: ReportType.inflation)));
    await settle(tester);
    expect(find.text('Ahorro e inversión'), findsOneWidget);
    expect(find.textContaining('Has metido'), findsOneWidget);
    expect(find.text('Para no perder poder de compra'), findsWidgets);
    expect(tester.takeException(), isNull);
    if (const bool.fromEnvironment('SHOTS')) {
      await expectLater(find.byType(Scaffold).last, matchesGoldenFile('/nobackup/tmp/shots-calc/informe-inflacion.png'));
    }
  });
}
