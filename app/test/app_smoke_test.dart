import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tupucash/data/db.dart';
import 'package:tupucash/data/investments.dart';
import 'package:tupucash/core/ids.dart';
import 'package:tupucash/data/repository.dart';
import 'package:tupucash/main.dart';
import 'package:tupucash/state/providers.dart';
import 'package:tupucash/ui/account_page.dart' show AccountPage, AccountSettingsPage;
import 'package:tupucash/ui/balance.dart' show BalancePage;
import 'package:tupucash/ui/fund.dart' show ContributionPage;
import 'package:tupucash/ui/charts.dart' show BalanceBars;
import 'package:tupucash/ui/jar_picker.dart' show JarChip;
import 'package:tupucash/ui/guide.dart' show appNavigatorKey;
import 'package:tupucash/ui/lock.dart' show AppLock, PinPad;
import 'package:tupucash/ui/theme.dart' show AccentTheme;

import 'investments_test.dart' show FakeSource;

/// Arranca la app completa sobre una BD en memoria y recorre el flujo principal:
/// apuntar un gasto con la entrada rápida y verlo reflejado en Hoy, Saldo y el calendario.
void main() {
  // Fuente real para que las medidas sean las del móvil (por defecto los tests usan una de cuadrados).
  setUpAll(() async {
    final loader = FontLoader('PlusJakartaSans')..addFont(rootBundle.load('assets/fonts/PlusJakartaSans.ttf'));
    await loader.load();
  });

  late AppDatabase db;
  late Repository repo;
  late String jarId;

  Future<void> pumpApp(WidgetTester tester, {String locale = 'es', Future<void> Function()? setup, bool fakePrices = false, bool lock = false}) async {
    await tester.runAsync(() async {
      db = AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
      repo = Repository(db);
      jarId = await repo.ensureDefaultJar(locale);
      // La pregunta de la hora al guardar tiene su propia prueba; aquí no es lo que se prueba.
      await repo.setPref('qeAskTime', '0');
      await setup?.call();
    });
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      key: UniqueKey(),
      overrides: [
        repositoryProvider.overrideWithValue(repo),
        initialSettingsProvider.overrideWithValue(
            AppSettings(accent: 'green', theme: 'dark', locale: locale, jarId: jarId, lock: lock)),
        if (fakePrices) investmentsProvider.overrideWithValue(Investments(repo, source: FakeSource())),
      ],
      child: const TupuCashApp(),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 20));
  }

  testWidgets('apuntar un gasto desde la entrada rápida', (tester) async {
    await pumpApp(tester);
    expect(find.text('No hay movimientos hoy'), findsOneWidget);
    expect(find.text('Personal'), findsOneWidget);

    // + → categoría Comida → subcategoría Supermercado
    await tester.tap(find.byTooltip('Apuntar movimiento'));
    await settle(tester);
    await tester.tap(find.text('Comida').last);
    await settle(tester);
    await tester.tap(find.text('Supermercado'));
    await settle(tester);

    // 12,5 + 3 = 15,50
    for (final k in ['1', '2', ',', '5', '+', '3']) {
      await tester.tap(find.text(k).last);
      await tester.pump();
    }
    expect(find.text('15,50 €'), findsOneWidget);
    await tester.tap(find.textContaining('Guardar gasto'));
    await settle(tester);

    // Vuelve a Inicio con aviso «Guardado» y el saldo del banco baja.
    expect(find.textContaining('Guardado'), findsOneWidget);
    final accounts = (await tester.runAsync(() => repo.watchAccounts(jarId).first))!;
    final total = accounts.fold<int>(0, (a, b) => a + b.balanceMinor);
    expect(total, -1550);

    // Aparece en Hoy y en el calendario del mes.
    expect(find.text('Supermercado'), findsWidgets);
    await tester.tap(find.bySemanticsLabel(RegExp('^Abrir calendario')));
    await settle(tester);
    expect(find.text('Supermercado'), findsWidgets);
  });

  testWidgets('buscar categoría: el teclado no se cierra al escribir', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byTooltip('Apuntar movimiento'));
    await settle(tester);
    final field = find.byKey(const ValueKey('cat-search'));
    await tester.showKeyboard(field);
    tester.testTextInput.enterText('s');
    await tester.pump();
    tester.testTextInput.enterText('su');
    await tester.pump();
    final editable = tester.widget<EditableText>(find.descendant(of: field, matching: find.byType(EditableText)));
    expect(editable.focusNode.hasFocus, isTrue);
    expect(editable.controller.text, 'su');
    expect(tester.testTextInput.isVisible, isTrue);
    expect(find.textContaining('Supermercado', findRichText: true), findsOneWidget);
    // Se puede seguir escribiendo y elegir el resultado.
    tester.testTextInput.enterText('super');
    await tester.pump();
    await tester.tap(find.textContaining('Supermercado', findRichText: true));
    await settle(tester);
    expect(find.textContaining('Guardar gasto'), findsOneWidget);
  });

  Future<void> addExpense(WidgetTester tester, String sub, int cents, {String note = ''}) async {
    await tester.runAsync(() async {
      final bank = await (db.select(db.accounts)..where((a) => a.name.equals('Banco'))).getSingle();
      final cat = await (db.select(db.categories)..where((c) => c.name.equals(sub))).getSingle();
      await repo.addIncomeExpense(jarId: jarId, kind: 'expense', accountId: bank.id, currency: 'EUR',
          split: [(cat.id, cents)], date: dateKey(DateTime.now()), note: note);
    });
    await settle(tester);
  }

  Future<List<Txn>> txns(WidgetTester tester) async =>
      (await tester.runAsync(() => (db.select(db.txns)..where((t) => t.deletedAt.isNull())).get()))!;

  testWidgets('subcategorías en cuadrícula de iconos y sin recuadro de hucha', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byTooltip('Apuntar movimiento'));
    await settle(tester);
    expect(find.byTooltip('Cambiar de hucha'), findsNothing);
    await tester.tap(find.text('Transporte').last);
    await settle(tester);
    expect(find.text('Todo Transporte'), findsOneWidget);
    expect(find.byIcon(Icons.local_gas_station_rounded), findsOneWidget);
    expect(find.byType(ListTile), findsNothing);
  });

  testWidgets('deslizar a la derecha duplica con fecha de hoy y deja editar antes de guardar', (tester) async {
    await pumpApp(tester);
    await addExpense(tester, 'Combustible', 4250, note: 'Repsol');

    // Cerrar sin guardar no crea nada.
    await tester.drag(find.text('Repsol').first, const Offset(500, 0));
    await settle(tester);
    expect(find.text('42,50 €'), findsOneWidget, reason: 'importe precargado');
    await tester.binding.handlePopRoute(); // atrás de Android (ya no hay botón de cerrar)
    await settle(tester);
    expect((await txns(tester)).length, 1);
    expect(find.text('Borrador guardado'), findsNothing, reason: 'duplicar y salir sin tocar nada no deja borrador');

    // Duplicar, cambiar el importe y guardar.
    await tester.drag(find.text('Repsol').first, const Offset(500, 0));
    await settle(tester);
    await tester.tap(find.byIcon(Icons.backspace_outlined));
    await tester.pump();
    await tester.tap(find.textContaining('Guardar gasto'));
    await settle(tester);
    final all = await txns(tester);
    expect(all.length, 2);
    expect(all.every((t) => t.date == dateKey(DateTime.now())), isTrue);
    expect(all.where((t) => t.note == 'Repsol').length, 2);
  });

  testWidgets('deslizar a la izquierda borra solo tras dos confirmaciones', (tester) async {
    await pumpApp(tester);
    await addExpense(tester, 'Supermercado', 1000, note: 'Mercadona');

    await tester.drag(find.text('Mercadona').first, const Offset(-500, 0));
    await settle(tester);
    expect(find.text('¿Borrar este movimiento?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Borrar'));
    await settle(tester);
    expect(find.text('¿Seguro?'), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await settle(tester);
    expect((await txns(tester)).length, 1, reason: 'cancelado en la segunda confirmación');

    await tester.drag(find.text('Mercadona').first, const Offset(-500, 0));
    await settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Borrar'));
    await settle(tester);
    await tester.tap(find.text('Sí, borrar'));
    await settle(tester);
    expect((await txns(tester)), isEmpty);
    expect(find.text('Movimiento borrado'), findsOneWidget);
  });

  testWidgets('Saldo: total, secciones y ficha de cuenta con cambio de tipo', (tester) async {
    await pumpApp(tester, setup: () async {
      final bank = await (db.select(db.accounts)..where((a) => a.name.equals('Banco'))).getSingle();
      await repo.adjustOpening(jarId: jarId, accountId: bank.id, diff: 150000, currency: 'EUR');
    });
    await tester.tap(find.text('Saldo').last);
    await settle(tester);
    expect(find.text('CUENTAS CORRIENTES'), findsOneWidget);
    expect(find.text('1.500,00 €'), findsWidgets);
    expect(find.text('INVERSIÓN'), findsNothing, reason: 'las secciones vacías no se muestran');

    await tester.tap(find.text('Banco'));
    await settle(tester);
    await tester.tap(find.byTooltip('Ajustes de la cuenta'));
    await settle(tester);
    await tester.tap(find.text('Tipo de cuenta'));
    await settle(tester);
    await tester.tap(find.text('Inversión').last);
    await settle(tester);
    await tester.tap(find.byType(BackButton));
    await settle(tester);
    await tester.tap(find.byType(BackButton));
    await settle(tester);
    expect(find.text('INVERSIÓN'), findsOneWidget);
  });

  testWidgets('borrar hucha pide dos confirmaciones', (tester) async {
    await pumpApp(tester, setup: () => repo.createJar('Otra', locale: 'es'));
    await openSettings(tester);
    await tester.scrollUntilVisible(find.text('Borrar hucha'), 200);
    await tester.ensureVisible(find.text('Borrar hucha'));
    await settle(tester);
    await tester.tap(find.text('Borrar hucha'));
    await settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Borrar'));
    await settle(tester);
    expect(find.text('¿Seguro?'), findsOneWidget);
    await tester.tap(find.text('Sí, borrar'));
    await settle(tester);
    final jars = (await tester.runAsync(() => (db.select(db.jars)..where((j) => j.deletedAt.isNull())).get()))!;
    expect(jars.map((j) => j.name), ['Otra']);
  });

  testWidgets('borrar la única hucha desde Gestionar huchas crea otra vacía', (tester) async {
    // La hucha que había tenía otro color (azul): la nueva vuelve al verde por defecto.
    await pumpApp(tester, setup: () => repo.setJarColor(jarId, 1));
    await tester.tap(find.text('Más').last);
    await settle(tester);
    await tester.scrollUntilVisible(find.text('Gestionar huchas'), 200);
    await tester.ensureVisible(find.text('Gestionar huchas'));
    await settle(tester);
    await tester.tap(find.text('Gestionar huchas'));
    await settle(tester);
    expect(find.text('En uso'), findsOneWidget);
    await tester.tap(find.byTooltip('Borrar hucha Personal'));
    await settle(tester);
    expect(find.textContaining('se creará una nueva vacía'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Borrar'));
    await settle(tester);
    await tester.tap(find.text('Sí, borrar'));
    await settle(tester);
    final jars = (await tester.runAsync(() => (db.select(db.jars)..where((j) => j.deletedAt.isNull())).get()))!;
    expect(jars.length, 1);
    expect(jars.single.id, isNot(jarId));
    expect(jars.single.color, 0, reason: 'verde, el color por defecto');
    expect(find.text('Hucha borrada'), findsOneWidget);
    expect(find.text('En uso'), findsOneWidget);
  });

  testWidgets('eliminar una cuenta desde su ficha (dos confirmaciones)', (tester) async {
    await pumpApp(tester);
    await addExpense(tester, 'Supermercado', 1234);
    await tester.tap(find.text('Saldo').last);
    await settle(tester);
    await tester.tap(find.text('Banco'));
    await settle(tester);
    await tester.tap(find.byTooltip('Ajustes de la cuenta'));
    await settle(tester);
    await tester.scrollUntilVisible(find.text('Eliminar cuenta'), 300);
    await tester.tap(find.text('Eliminar cuenta'));
    await settle(tester);
    expect(find.textContaining('Se borrarán también sus 1 movimientos'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Borrar'));
    await settle(tester);
    expect(find.text('No se puede deshacer.'), findsOneWidget);
    await tester.tap(find.text('Sí, borrar'));
    await settle(tester);
    expect(find.text('Cuenta eliminada'), findsOneWidget);
    expect(find.text('Banco'), findsNothing);
    expect(await txns(tester), isEmpty);
  });

  testWidgets('repetir cada mes crea un programado', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byTooltip('Apuntar movimiento'));
    await settle(tester);
    await tester.tap(find.text('Salud').last);
    await settle(tester);
    await tester.tap(find.text('Gimnasio'));
    await settle(tester);
    for (final k in ['4', '5']) {
      await tester.tap(find.text(k).last);
      await tester.pump();
    }
    await tester.tap(find.text('Repetir'));
    await settle(tester);
    await tester.tap(find.text('Cada mes'));
    await settle(tester);
    await tester.tap(find.text('Guardar').last);
    await settle(tester);
    expect(find.text('Cada mes'), findsOneWidget, reason: 'el chip muestra la repetición');
    await tester.tap(find.textContaining('Guardar gasto'));
    await settle(tester);
    expect(find.textContaining('Programado'), findsOneWidget);
    final sch = (await tester.runAsync(() => db.select(db.schedules).get()))!;
    expect(sch.single.freq, 'month');
    expect(sch.single.amountMinor, 4500);
    final txns = (await tester.runAsync(() => db.select(db.txns).get()))!;
    expect(txns.where((t) => t.scheduleId == sch.single.id).length, greaterThanOrEqualTo(2), reason: 'hoy + próximas');
  });

  testWidgets('interés pendiente en Hoy: apuntar con la fecha que tocaba', (tester) async {
    final yesterday = DateTime.now().subtract(const Duration(days: 1));
    await pumpApp(tester, setup: () async {
      final id = await repo.createAccount(jarId: jarId, name: 'Wirex', group: 'crypto', currency: 'EUR', locale: 'es', openingMinor: 100000);
      await db.customStatement("UPDATE transactions SET date = '2020-01-01' WHERE kind = 'opening'");
      final now = nowMs();
      await db.into(db.interestRules).insert(InterestRulesCompanion.insert(
          id: newId(), createdAt: now, updatedAt: now, jarId: jarId, accountId: id, validFrom: '2020-01-01', rate: '0.15',
          rateType: const Value('period'), frequency: const Value('weekly'), payDay: Value(yesterday.weekday),
          basis: const Value('end'), lastPaid: Value(dateKey(yesterday.subtract(const Duration(days: 7))))));
      await repo.recurring.accrueInterest(today: dateKey(DateTime.now()));
    });
    expect(find.text('Pendiente'), findsOneWidget);
    expect(find.text('Interés · Wirex'), findsOneWidget);
    await tester.tap(find.text('Apuntar ingreso'));
    await settle(tester);
    expect(find.text('¿Qué día lo recibiste?'), findsOneWidget);
    await tester.tap(find.textContaining('el día que tocaba'));
    await settle(tester);
    expect(find.text('Pendiente'), findsNothing);
    final y = (await tester.runAsync(() => (db.select(db.txns)..where((t) => t.kind.equals('yield'))).getSingle()))!;
    expect(y.status, 'paid');
    expect(y.date, dateKey(yesterday));
  });

  testWidgets('activar cuenta remunerada desde la ficha', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Saldo').last);
    await settle(tester);
    await tester.tap(find.text('Banco'));
    await settle(tester);
    await tester.tap(find.byTooltip('Ajustes de la cuenta'));
    await settle(tester);
    await tester.tap(find.text('Cuenta remunerada'));
    await settle(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Interés'), '2,5');
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Guardar'));
    await settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Guardar'));
    await settle(tester);
    final rule = (await tester.runAsync(() => db.select(db.interestRules).getSingle()))!;
    await settle(tester);
    expect(find.textContaining('2,5 % TAE'), findsOneWidget);
    expect(rule.rate, '2.5');
    expect(rule.frequency, 'monthly');
    expect(rule.withholdingPct, '19');
  });

  testWidgets('promoción en la cuenta: «¿Es una promoción?», cuándo acaba y el tipo de después; se edita sin quitarla', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Saldo').last);
    await settle(tester);
    await tester.tap(find.text('Banco'));
    await settle(tester);
    await tester.tap(find.byTooltip('Ajustes de la cuenta'));
    await settle(tester);
    await tester.tap(find.text('Cuenta remunerada'));
    await settle(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Interés'), '11');
    await tester.tap(find.text('¿Es una promoción?'));
    await settle(tester);
    // Sin fecha no se guarda: se dice qué falta.
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Guardar'));
    await tester.tap(find.widgetWithText(FilledButton, 'Guardar'));
    await settle(tester);
    expect(find.textContaining('Falta cuándo acaba'), findsOneWidget);
    expect((await tester.runAsync(() => db.select(db.interestRules).get()))!, isEmpty);
    await tester.ensureVisible(find.text('Elegir fecha'));
    await settle(tester);
    await tester.tap(find.text('Elegir fecha'));
    await settle(tester);
    // El calendario abre a 3 meses vista: se acepta esa fecha.
    await tester.tap(find.text('ACEPTAR').last);
    await settle(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Tipo después (%)'), '2');
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Guardar'));
    await settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Guardar'));
    await settle(tester);
    final rules = (await tester.runAsync(() => (db.select(db.interestRules)..orderBy([(r) => OrderingTerm.asc(r.validFrom)])).get()))!;
    expect(rules.map((r) => r.rate), ['11', '2']);
    expect(rules.last.validFrom.compareTo(dateKey(DateTime.now())), greaterThan(0));
    await settle(tester);
    expect(find.textContaining('11 % TAE'), findsOneWidget, reason: 'la de hoy, no la de después');
    expect(find.textContaining('luego 2 %'), findsOneWidget);
    // Editar sin quitarla: el lápiz abre la hoja con los datos y la promoción.
    await tester.tap(find.byTooltip('Cambiar la remuneración'));
    await settle(tester);
    expect(find.widgetWithText(TextField, 'Tipo después (%)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('remuneración compartida: varias cuentas, el interés en la elegida', (tester) async {
    await pumpApp(tester, setup: () async {
      await repo.createAccount(jarId: jarId, name: 'Gastos fijos', group: 'available', currency: 'EUR', locale: 'es');
      await repo.createAccount(jarId: jarId, name: 'Gastos variables', group: 'available', currency: 'EUR', locale: 'es');
    });
    await tester.tap(find.text('Saldo').last);
    await settle(tester);
    await tester.tap(find.text('Gastos fijos'));
    await settle(tester);
    await tester.tap(find.byTooltip('Ajustes de la cuenta'));
    await settle(tester);
    await tester.tap(find.text('Cuenta remunerada'));
    await settle(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Interés'), '2');
    for (final name in ['Banco', 'Gastos variables']) {
      await tester.ensureVisible(find.widgetWithText(FilterChip, name));
      await tester.tap(find.widgetWithText(FilterChip, name));
      await settle(tester);
    }
    // El interés, en «Banco» (no en la cuenta desde la que se configura).
    await tester.ensureVisible(find.text('El interés se ingresa en'));
    await tester.tap(find.text('Gastos fijos').last);
    await settle(tester);
    await tester.tap(find.text('Banco').last);
    await settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Guardar'));
    await settle(tester);
    final rules = (await tester.runAsync(() => (db.select(db.interestRules)..where((r) => r.deletedAt.isNull())).get()))!;
    final accs = (await tester.runAsync(() => db.select(db.accounts).get()))!;
    String name(String id) => accs.firstWhere((a) => a.id == id).name;
    expect(rules.map((r) => name(r.accountId)), ['Banco']);
    expect(rules.single.pooled.map(name).toSet(), {'Gastos fijos', 'Gastos variables'});
    // La ficha de «Gastos fijos» dice por dónde cobra.
    expect(find.text('Cobra intereses a través de «Banco»'), findsOneWidget);
  });

  testWidgets('interés acumulado: en Saldo, en la ficha de la cuenta y su desglose', (tester) async {
    await pumpApp(tester, setup: () async {
      final id = await repo.createAccount(jarId: jarId, name: 'Revolut', group: 'available', currency: 'EUR', locale: 'es');
      await repo.adjustOpening(jarId: jarId, accountId: id, diff: 1000000, currency: 'EUR');
      final from = dateKey(DateTime.now().subtract(const Duration(days: 10)));
      await db.customStatement("UPDATE transactions SET date = '$from' WHERE kind = 'opening'");
      final now = nowMs();
      await db.into(db.interestRules).insert(InterestRulesCompanion.insert(
          id: newId(), createdAt: now, updatedAt: now, jarId: jarId, accountId: id, validFrom: from, rate: '2.5',
          rateType: const Value('apy'), frequency: const Value('monthly'), payDay: Value(DateTime.now().add(const Duration(days: 5)).day.clamp(1, 28)),
          compound: const Value(false), basis: const Value('average'), withholdingPct: const Value('19'), lastPaid: Value(from)));
    });
    await tester.tap(find.text('Saldo').last);
    await settle(tester);
    // Remuneración: la primera fila de Saldo, como una cuenta; dentro, el total y cada una con su desglose.
    expect(find.text('Remuneración'), findsOneWidget);
    await tester.tap(find.text('Remuneración'));
    await settle(tester);
    expect(find.text('Acumulado hasta hoy (neto)'), findsOneWidget);
    expect(find.text('Al mes'), findsOneWidget);
    await tester.tap(find.text('Revolut'));
    await settle(tester);
    expect(find.text('Al mes (neto)'), findsOneWidget);
    await tester.tapAt(const Offset(20, 20));
    await settle(tester);
    await tester.tap(find.byType(BackButton));
    await settle(tester);
    await tester.tap(find.text('Revolut').first);
    await settle(tester);
    expect(find.text('Interés acumulado'), findsOneWidget);
    await tester.tap(find.text('Interés acumulado'));
    await settle(tester);
    expect(find.text('Bruto'), findsOneWidget);
    expect(find.text('Retención (19 %)'), findsOneWidget);
  });

  testWidgets('categorías: cambiar icono con la galería y borrar moviendo movimientos', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Más').last);
    await settle(tester);
    await tester.tap(find.text('Categorías'));
    await settle(tester);
    await tester.tap(find.byTooltip('Editar categoría').first); // Comida
    await settle(tester);
    await tester.tap(find.text('Elegir icono'));
    await settle(tester);
    await tester.enterText(find.byType(TextField), 'pizza');
    await settle(tester);
    await tester.tap(find.bySemanticsLabel('pizza'));
    await settle(tester);
    final food = (await tester.runAsync(() => (db.select(db.categories)..where((c) => c.name.equals('Comida') & c.parentId.isNull())).getSingle()))!;
    expect(food.icon, 'pizza');

    await tester.ensureVisible(find.text('Borrar categoría'));
    await tester.tap(find.text('Borrar categoría'));
    await settle(tester);
    expect(find.text('¿A qué categoría pasan sus movimientos?'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Otros'), 150,
        scrollable: find.descendant(of: find.byType(BottomSheet).last, matching: find.byType(Scrollable)).last);
    await settle(tester);
    await tester.tap(find.text('Otros').last);
    await settle(tester);
    await tester.tap(find.text('Sí, borrar'));
    await settle(tester);
    final gone = (await tester.runAsync(() => (db.select(db.categories)..where((c) => c.id.equals(food.id))).getSingle()))!;
    expect(gone.deletedAt, isNotNull);
  });

  testWidgets('informes: lista, ingresos/gastos con detalle y comparación', (tester) async {
    await pumpApp(tester, setup: () async {
      final bank = await (db.select(db.accounts)..where((a) => a.name.equals('Banco'))).getSingle();
      final sup = await (db.select(db.categories)..where((c) => c.name.equals('Supermercado'))).getSingle();
      await repo.addIncomeExpense(jarId: jarId, kind: 'expense', accountId: bank.id, currency: 'EUR',
          split: [(sup.id, 2460)], date: dateKey(DateTime.now()));
    });
    await tester.tap(find.text('Informes').last);
    await settle(tester);
    expect(find.text('Saldo proyectado'), findsOneWidget);
    await tester.tap(find.text('Ingresos/gastos'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await settle(tester);
    expect(find.text('Desde'), findsOneWidget);
    expect(find.text('24,60 €'), findsWidgets);
    await tester.tap(find.text('Comida').last);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await settle(tester);
    expect(find.text('Supermercado'), findsWidgets);
    await tester.tap(find.byType(BackButton));
    await settle(tester);
    await tester.tap(find.byType(BackButton));
    await settle(tester);
    await tester.tap(find.text('Comparación de ingresos/gastos'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await settle(tester);
    expect(find.text('Diferencia'), findsOneWidget);
    expect(find.text('↑ 24,60 €'), findsWidgets);
  });

  testWidgets('presupuesto: poner un límite y verlo en el círculo', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Presupuesto').last);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await settle(tester);
    await tester.tap(find.text('Editar'));
    await settle(tester);
    await tester.tap(find.text('Comida'));
    await settle(tester);
    await tester.enterText(find.byType(TextField), '300');
    await tester.tap(find.text('Guardar'));
    await settle(tester);
    expect(find.text('300,00 €'), findsOneWidget);
    expect(find.text('Arrastrar lo que sobra o falta'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await settle(tester);
    expect(find.text('300,00 €'), findsWidgets);
  });

  testWidgets('presupuesto: resumen, trimestre y movimientos de una categoría', (tester) async {
    await pumpApp(tester);
    expect(find.text('Balance'), findsNothing, reason: 'el resumen ya no está en Hoy por defecto');
    await addExpense(tester, 'Supermercado', 2460, note: 'Compra');
    await tester.tap(find.text('Presupuesto').last);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await settle(tester);
    expect(find.text('Balance'), findsOneWidget);
    await tester.tap(find.text('Trimestre'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await settle(tester);
    final q = (DateTime.now().month - 1) ~/ 3 + 1;
    expect(find.text('$q.º trimestre ${DateTime.now().year}'), findsOneWidget);
    await tester.tap(find.text('Comida').last);
    await settle(tester);
    expect(find.text('1 movimiento'), findsOneWidget);
    expect(find.text('Compra'), findsOneWidget);
    expect(find.text('24,60 €'), findsWidgets);
  });

  testWidgets('fondo único: buscar por ISIN, poner participaciones y ver valor y ganancia', (tester) async {
    await pumpApp(tester, fakePrices: true, setup: () async {
      await repo.createAccount(jarId: jarId, name: 'S&P500', group: 'investment', currency: 'EUR', openingMinor: 90000, locale: 'es');
    });
    await tester.tap(find.text('Saldo').last);
    await settle(tester);
    await tester.tap(find.text('S&P500'));
    await settle(tester);
    expect(find.text('Evolución'), findsOneWidget, reason: 'las cuentas que no son corrientes tienen gráfica');
    await tester.tap(find.byTooltip('Ajustes de la cuenta'));
    await settle(tester);
    await tester.scrollUntilVisible(find.text('Seguir por participaciones'), 300, scrollable: find.descendant(of: find.byType(AccountSettingsPage), matching: find.byType(Scrollable)).first);
    await tester.ensureVisible(find.text('Seguir por participaciones'));
    await settle(tester);
    await tester.tap(find.text('Seguir por participaciones'));
    await settle(tester);
    await tester.tap(find.text('Un solo fondo'));
    await settle(tester);
    await tester.enterText(find.byType(TextField).at(0), 'IE00BYX5MX67');
    await tester.tap(find.text('Buscar'));
    await settle(tester);
    // Dos listados para elegir y ninguno marcado hasta tocarlo.
    expect(find.text('Elige el correcto'), findsOneWidget);
    expect(find.textContaining('ETF · XETRA'), findsOneWidget);
    expect(find.textContaining('London'), findsOneWidget);
    expect(find.text('Participaciones que tienes hoy'), findsNothing);
    await tester.tap(find.textContaining('ETF · XETRA'));
    await settle(tester);
    await tester.enterText(find.byType(TextField).at(2), '10');
    await tester.pump();
    expect(find.text('Valor: 1.000,00 €'), findsOneWidget);
    await tester.ensureVisible(find.text('Guardar'));
    await settle(tester);
    await tester.tap(find.text('Guardar'));
    await settle(tester);
    // De los ajustes, de vuelta a la ficha de la cuenta.
    await tester.tap(find.byType(BackButton));
    await settle(tester);
    await tester.scrollUntilVisible(find.text('Aportado'), -300, scrollable: find.descendant(of: find.byType(AccountPage), matching: find.byType(Scrollable)).first);
    expect(find.textContaining('10 participaciones ×'), findsOneWidget);
    expect(find.text('900,00 €'), findsOneWidget, reason: 'aportado: el saldo inicial');
    expect(find.textContaining('+100,00 €'), findsWidgets, reason: 'ganancia');
  });

  testWidgets('aportación programada a través del bróker: dos transferencias (envío el 28, compra el 6)', (tester) async {
    late String fund;
    await pumpApp(tester, fakePrices: true, setup: () async {
      fund = await repo.createAccount(jarId: jarId, name: 'S&P500', group: 'investment', currency: 'EUR', openingMinor: 90000, locale: 'es');
      await repo.createAccount(jarId: jarId, name: 'MyInvestor', group: 'bank', currency: 'EUR', locale: 'es');
      await Investments(repo).setupFund(accountId: fund, name: 'S&P500', isinOrSymbol: '', units: 10, price: 100, asOf: dateKey(DateTime.now()));
    });
    await tester.tap(find.text('Saldo').last);
    await settle(tester);
    await tester.tap(find.text('S&P500'));
    await settle(tester);
    final page = find.descendant(of: find.byType(AccountPage), matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.text('Programar aportación'), 300, scrollable: page);
    await tester.ensureVisible(find.text('Programar aportación'));
    await settle(tester);
    expect(find.text('Se invierte el mismo día que llega'), findsOneWidget);
    await tester.tap(find.text('Programar aportación'));
    await settle(tester);
    expect(find.text('A través de otra cuenta'), findsOneWidget);
    expect(find.text('Directa'), findsOneWidget);
    await tester.tap(find.text('Sale de'));
    await settle(tester);
    await tester.tap(find.text('Banco').last);
    await settle(tester);
    await tester.tap(find.text('Cuenta intermedia (bróker)'));
    await settle(tester);
    await tester.tap(find.text('MyInvestor').last);
    await settle(tester);
    await tester.enterText(find.byType(TextField).first, '150');
    await tester.pump();
    await tester.scrollUntilVisible(find.text('Guardar'), 300,
        scrollable: find.descendant(of: find.byType(ContributionPage), matching: find.byType(Scrollable)).first);
    await settle(tester);
    expect(find.textContaining('Sale el'), findsWidgets, reason: 'próximas fechas: sale, llega y se compra');
    await tester.tap(find.text('Guardar'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await settle(tester);
    final all = (await tester.runAsync(() => db.select(db.schedules).get()))!;
    final accs = (await tester.runAsync(() => db.select(db.accounts).get()))!;
    String name(String? id) => accs.firstWhere((a) => a.id == id).name;
    expect(all.length, 2);
    final out = all.firstWhere((x) => name(x.accountId) == 'Banco');
    final buy = all.firstWhere((x) => name(x.accountId) == 'MyInvestor');
    expect((name(out.toAccountId), out.amountMinor, out.freq, out.startDate.substring(8)), ('MyInvestor', 15000, 'month', '28'));
    expect((name(buy.toAccountId), buy.amountMinor, buy.startDate.substring(8)), ('S&P500', 15000, '06'));
    expect(buy.startDate.compareTo(out.startDate), greaterThan(0), reason: 'la compra va después del envío');
    expect(out.businessDay && buy.businessDay, isTrue, reason: 'por defecto, en día hábil (festivos)');
    expect(out.arrivalDays, 2, reason: 'llega al bróker en 2 días hábiles');
  });

  testWidgets('cada hucha con su color: al cambiar de hucha cambia el acento; el nombre se recoge solo', (tester) async {
    await pumpApp(tester, setup: () async {
      await repo.createJar('Alquileres', locale: 'es', color: 1, seed: false);
    });
    String accentKey() => Theme.of(tester.element(find.byType(Scaffold).first)).extension<AccentTheme>()!.accent.key;
    final chip = find.byType(JarChip).first;
    double nameShown() => tester.widget<SizeTransition>(find.descendant(of: chip, matching: find.byType(SizeTransition))).sizeFactor.value;
    expect(find.byType(JarChip), findsOneWidget, reason: 'solo la de Hoy está a la vista');
    expect(accentKey(), 'green');
    expect(nameShown(), 0, reason: 'tras unos segundos solo queda la inicial');
    // Tocar la inicial despliega el nombre; con el nombre a la vista, tocar abre la lista de huchas.
    await tester.tap(chip);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(nameShown(), 1);
    await tester.tap(chip);
    await settle(tester);
    await tester.tap(find.text('Alquileres').last);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(accentKey(), 'blue', reason: 'el acento es el color de la hucha');
    expect(nameShown(), 1, reason: 'al cambiar de hucha se ve el nombre');
    await settle(tester);
    expect(nameShown(), 0);
    // Cambiar el acento en Ajustes cambia el color de la hucha en uso.
    final c = ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));
    await tester.runAsync(() => c.read(settingsProvider.notifier).setAccent('pink'));
    final jars = (await tester.runAsync(() => db.select(db.jars).get()))!;
    expect(jars.firstWhere((j) => j.name == 'Alquileres').color, 4);
    expect(jars.firstWhere((j) => j.name == 'Personal').color, 0, reason: 'la otra no cambia');
  });

  testWidgets('Programados → Nuevo → Aportación a inversión abre el asistente', (tester) async {
    await pumpApp(tester, setup: () async {
      await repo.createAccount(jarId: jarId, name: 'World', group: 'investment', currency: 'EUR', locale: 'es');
    });
    await tester.tap(find.text('Más').last);
    await settle(tester);
    await tester.tap(find.text('Programados'));
    await settle(tester);
    await tester.tap(find.text('Nuevo'));
    await settle(tester);
    expect(find.text('Movimiento'), findsOneWidget);
    await tester.tap(find.text('Aportación a inversión'));
    await settle(tester);
    expect(find.text('A través de otra cuenta'), findsOneWidget, reason: 'con una sola cuenta de inversión va directa a ella');
    expect(find.text('Días hasta que se invierte'), findsNothing);
    await tester.tap(find.text('Directa'));
    await settle(tester);
    expect(find.text('Días hasta que se invierte'), findsNothing, reason: 'sin seguir el fondo no hay compra que retrasar');
  });

  testWidgets('presupuesto: tocar una barra la elige sin mover el gráfico; las flechas solo lo mueven al salirse', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Presupuesto').last);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await settle(tester);
    BalanceBars bars() => tester.widget<BalanceBars>(find.byType(BalanceBars));
    final labels = bars().items.map((i) => i.$1).toList();
    expect(bars().selected, labels.length - 1);
    // Tocar la tercera barra.
    final third = find.descendant(of: find.byType(BalanceBars), matching: find.text(labels[2]));
    await tester.tap(third);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await settle(tester);
    expect(bars().items.map((i) => i.$1).toList(), labels, reason: 'el gráfico no se mueve');
    expect(bars().selected, 2);
    // Flecha a la derecha: la siguiente barra, sin mover el gráfico.
    await tester.tap(find.byTooltip('Mes siguiente'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await settle(tester);
    expect(bars().selected, 3);
    expect(bars().items.map((i) => i.$1).toList(), labels);
    // Volver a la primera y salirse por la izquierda: ahora sí se desplaza.
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.byTooltip('Mes anterior'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await settle(tester);
    }
    expect(bars().selected, 0);
    expect(bars().items.first.$1, isNot(labels.first));
    // Deslizar hacia la izquierda vuelve hacia el presente (sin pasarse).
    for (var i = 0; i < 3; i++) {
      await tester.fling(find.byType(BalanceBars), const Offset(-300, 0), 1000);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await settle(tester);
    }
    expect(bars().items.map((i) => i.$1).toList(), labels);
  });

  testWidgets('deudas: prestar desde Saldo, devolución parcial y el patrimonio no cambia', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Saldo').last);
    await settle(tester);
    final saldo = find.descendant(of: find.byType(BalancePage), matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.text('Deudas y préstamos'), 200, scrollable: saldo);
    await tester.tap(find.text('Deudas y préstamos'));
    await settle(tester);
    await tester.tap(find.text('Nueva deuda'));
    await settle(tester);
    expect(find.text('Presto'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Persona'), 'Juan');
    await tester.enterText(find.widgetWithText(TextField, 'Importe'), '200');
    await tester.pump();
    await tester.ensureVisible(find.text('Guardar'));
    await tester.tap(find.text('Guardar'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await settle(tester);
    expect(find.text('Juan'), findsOneWidget);
    expect(find.textContaining('Te debe 200,00 € · 1 deuda'), findsOneWidget);
    await tester.tap(find.text('Juan'));
    await settle(tester);
    await tester.tap(find.text('Me devuelve'));
    await settle(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Importe'), '50');
    await tester.pump();
    await tester.tap(find.text('Guardar'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await settle(tester);
    expect(find.text('Te debe 150,00 €'), findsWidgets);
    final accs = (await tester.runAsync(() => repo.watchAccounts(jarId).first))!;
    expect(accs.fold<int>(0, (a, b) => a + b.balanceMinor), 0, reason: 'prestar no cambia el patrimonio');
    expect(accs.firstWhere((b) => b.account.name == 'Banco').balanceMinor, -15000,
        reason: 'sale de la cuenta predeterminada (la primera cuenta corriente que no es efectivo) y vuelve a ella');
    // En Saldo, la cuenta de la deuda no sale entre las cuentas: va en su bloque.
    await tester.tap(find.byType(BackButton));
    await settle(tester);
    await tester.tap(find.byType(BackButton));
    await settle(tester);
    expect(find.text('Por cobrar: Juan'), findsNothing);
    expect(find.text('Te deben 150,00 €'), findsOneWidget);
  });

  testWidgets('dividir entre categorías, beneficiario y etiqueta; luego buscarlo', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byTooltip('Apuntar movimiento'));
    await settle(tester);
    await tester.tap(find.text('Comida').last);
    await settle(tester);
    await tester.tap(find.text('Supermercado'));
    await settle(tester);
    for (final k in ['5', '0']) {
      await tester.tap(find.text(k).last);
      await tester.pump();
    }
    // Dividir: 20 € a Casa; el resto (30) se queda en Supermercado.
    await tester.tap(find.text('Dividir'));
    await settle(tester);
    await tester.tap(find.text('Añadir categoría'));
    await settle(tester);
    await tester.scrollUntilVisible(find.text('Casa'), 200, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.text('Casa'));
    await settle(tester);
    await tester.enterText(find.byType(TextField).last, '20');
    await tester.pump();
    expect(find.text('30,00 €'), findsOneWidget, reason: 'lo que queda para la primera');
    await tester.tap(find.text('Aplicar'));
    await settle(tester);
    expect(find.text('Dividido · 2'), findsOneWidget);
    // Detalles: comercio y etiqueta nueva.
    await tester.tap(find.text('Detalles'));
    await settle(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Beneficiario o comercio'), 'Mercadona');
    await tester.tap(find.text('Nueva etiqueta'));
    await settle(tester);
    await tester.enterText(find.byType(TextField).last, 'Viaje');
    await tester.tap(find.text('Guardar'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await settle(tester);
    await tester.tap(find.text('Aplicar'));
    await settle(tester);
    expect(find.text('Detalles · 2'), findsOneWidget);
    await tester.tap(find.textContaining('Guardar gasto'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await settle(tester);
    final t = (await txns(tester)).single;
    final lines = (await tester.runAsync(() => (db.select(db.txnLines)..where((l) => l.transactionId.equals(t.id) & l.categoryId.isNotNull())).get()))!;
    expect(lines.map((l) => l.amountMinor).toList()..sort(), [2000, 3000]);
    expect(find.text('2 categorías'), findsOneWidget, reason: 'en Hoy sale como dividido');
    // Buscar por el comercio y por la etiqueta.
    await tester.tap(find.byTooltip('Buscar movimientos'));
    await settle(tester);
    await tester.enterText(find.byType(TextField).first, 'mercadona');
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
    await settle(tester);
    expect(find.text('1 movimientos'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'viaje');
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
    await settle(tester);
    expect(find.text('1 movimientos'), findsOneWidget);
  });

  testWidgets('modo privado: el ojo oculta y vuelve a mostrar los importes sin salir de la pantalla', (tester) async {
    await pumpApp(tester);
    await addExpense(tester, 'Supermercado', 1234, note: 'Compra');
    expect(find.text('-12,34 €'), findsWidgets);
    await tester.tap(find.byTooltip('Ocultar importes'));
    await settle(tester);
    expect(find.text('-12,34 €'), findsNothing);
    expect(find.text('••••\u00A0€'), findsWidgets);
    await tester.tap(find.text('Saldo').last);
    await settle(tester);
    expect(find.textContaining('12,34'), findsNothing, reason: 'tampoco en Saldo');
    await tester.tap(find.byTooltip('Mostrar importes'));
    await settle(tester);
    expect(find.textContaining('12,34'), findsWidgets);
    expect(find.text('Saldo').last, findsOneWidget, reason: 'sigue en la misma pestaña');
  });

  testWidgets('modo sencillo: sin Informes ni opciones avanzadas al apuntar', (tester) async {
    await pumpApp(tester);
    expect(find.text('Informes'), findsWidgets);
    await openSettings(tester);
    await tester.scrollUntilVisible(find.text('Modo sencillo'), 300, scrollable: find.byType(Scrollable).last);
    await tester.ensureVisible(find.text('Modo sencillo'));
    await settle(tester);
    await tester.tap(find.text('Modo sencillo'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await settle(tester);
    await tester.tap(find.byTooltip('Atrás'));
    await settle(tester);
    expect(find.text('Informes'), findsNothing);
    expect(find.text('Importar'), findsNothing);
    expect(find.text('Programados'), findsNothing);
    await tester.tap(find.text('Hoy').last);
    await settle(tester);
    await tester.tap(find.byTooltip('Apuntar movimiento'));
    await settle(tester);
    await tester.tap(find.text('Comida').last);
    await settle(tester);
    await tester.tap(find.text('Supermercado'));
    await settle(tester);
    expect(find.text('Repetir'), findsNothing);
    expect(find.text('Dividir'), findsNothing);
    expect(find.text('Detalles'), findsNothing);
  });

  testWidgets('bloqueo: pide el PIN al abrir y solo desbloquea con el correcto', (tester) async {
    await pumpApp(tester, lock: true, setup: () => AppLock.setPin(repo, '2580'));
    expect(find.text('Escribe tu PIN'), findsOneWidget);
    Future<void> type(String pin) async {
      for (final k in pin.split('')) {
        await tester.tap(find.descendant(of: find.byType(PinPad), matching: find.text(k)));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump();
      }
    }

    await type('1234');
    expect(find.text('Escribe tu PIN'), findsOneWidget, reason: 'PIN incorrecto: sigue bloqueada');
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.bySemanticsLabel('Borrar').last);
      await tester.pump();
    }
    await type('2580');
    await settle(tester);
    expect(find.text('Escribe tu PIN'), findsNothing);
    expect(find.text('No hay movimientos hoy'), findsOneWidget);
  });

  /// Deja terminar lo que esté leyendo o escribiendo en la base de datos.
  Future<void> waitDb(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pump();
    }
  }

  Future<void> typePin(WidgetTester tester, String pin) async {
    for (final k in pin.split('')) {
      await tester.tap(find.descendant(of: find.byType(PinPad), matching: find.text(k)), warnIfMissed: false);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump();
    }
    await waitDb(tester); // con el PIN completo se comprueba
  }

  testWidgets('bloqueo: tapa también las pantallas abiertas encima de Inicio (p. ej. el apunte rápido del widget)', (tester) async {
    await pumpApp(tester, lock: true, setup: () => AppLock.setPin(repo, '2580'));
    await waitDb(tester);
    appNavigatorKey.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Center(child: Text('Pantalla encima')))));
    await settle(tester);
    expect(find.text('Escribe tu PIN').hitTestable(), findsOneWidget, reason: 'el bloqueo sigue delante');
    expect(find.text('Pantalla encima').hitTestable(), findsNothing, reason: 'lo de debajo ni se ve ni se toca');

    await typePin(tester, '2580');
    await settle(tester);
    expect(find.text('Escribe tu PIN'), findsNothing);
    expect(find.text('Pantalla encima').hitTestable(), findsOneWidget);
  });

  testWidgets('bloqueo: tras 5 PIN incorrectos hay que esperar y el teclado no responde', (tester) async {
    await pumpApp(tester, lock: true, setup: () => AppLock.setPin(repo, '2580'));
    await waitDb(tester);
    for (var i = 0; i < 4; i++) {
      await typePin(tester, '1111');
    }
    expect(find.text('PIN incorrecto'), findsOneWidget);
    expect(find.textContaining('Demasiados intentos'), findsNothing, reason: '4 fallos: aún sin espera');
    await typePin(tester, '1111');
    expect(find.textContaining('Demasiados intentos'), findsOneWidget);

    await typePin(tester, '2580');
    expect(find.text('Escribe tu PIN'), findsOneWidget, reason: 'durante la espera ni el PIN bueno abre');
    expect(find.textContaining('Demasiados intentos'), findsOneWidget);
  });

  testWidgets('editar un movimiento al tocarlo (mismo movimiento, otro importe y nota)', (tester) async {
    await pumpApp(tester);
    await addExpense(tester, 'Supermercado', 1234, note: 'Compra');
    await tester.tap(find.text('Compra'));
    await settle(tester);
    expect(find.text('Duplicar'), findsOneWidget);
    await tester.tap(find.text('Editar'));
    await settle(tester);
    expect(find.text('12,34 €'), findsWidgets, reason: 'el editor viene con el importe');
    expect(find.text('Repetir'), findsNothing, reason: 'al editar no se programa');
    for (var i = 0; i < 5; i++) {
      await tester.tap(find.bySemanticsLabel('Borrar').last);
      await tester.pump();
    }
    for (final k in ['2', '0']) {
      await tester.tap(find.text(k).last);
      await tester.pump();
    }
    await tester.tap(find.textContaining('Guardar cambios'));
    await settle(tester);
    final all = await txns(tester);
    expect(all.length, 1, reason: 'no se crea otro: se cambia el mismo');
    final bank = (await tester.runAsync(() => repo.watchAccounts(jarId).first))!.firstWhere((b) => b.account.name == 'Banco');
    expect(bank.balanceMinor, -2000);
    expect(find.textContaining('Cambios guardados'), findsOneWidget);
  });

  testWidgets('duplicar deja «Repetir» (para programar a partir de una copia)', (tester) async {
    await pumpApp(tester);
    await addExpense(tester, 'Supermercado', 1234, note: 'Compra');
    await tester.tap(find.text('Compra'));
    await settle(tester);
    await tester.tap(find.text('Duplicar'));
    await settle(tester);
    expect(find.text('Repetir'), findsOneWidget);
  });

  testWidgets('tablet en horizontal: navegación lateral y calendario en dos paneles', (tester) async {
    await pumpApp(tester);
    tester.view.physicalSize = const Size(2560, 1600);
    tester.view.devicePixelRatio = 2;
    await settle(tester);
    // La barra de pestañas va a la izquierda: «Más» queda a la izquierda de la pantalla, no abajo.
    expect(tester.getCenter(find.text('Más').last).dx, lessThan(150));
    await addExpense(tester, 'Supermercado', 1234, note: 'Compra');
    await tester.tap(find.bySemanticsLabel(RegExp('^Abrir calendario')));
    await settle(tester);
    expect(find.byType(VerticalDivider), findsOneWidget, reason: 'el mes a un lado y la lista al otro');
    expect(tester.getCenter(find.text('Compra')).dx, greaterThan(tester.getCenter(find.text('15')).dx));
  });

  testWidgets('la búsqueda encuentra subcategorías', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byTooltip('Apuntar movimiento'));
    await settle(tester);
    await tester.enterText(find.byType(TextField), 'gim');
    await settle(tester);
    expect(find.textContaining('Gimnasio', findRichText: true), findsOneWidget);
  });

  testWidgets('transferencia entre cuentas', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byTooltip('Apuntar movimiento'));
    await settle(tester);
    await tester.tap(find.text('Transf.'));
    await settle(tester);
    for (final k in ['5', '0']) {
      await tester.tap(find.text(k).last);
      await tester.pump();
    }
    await tester.tap(find.textContaining('Transferir'));
    await settle(tester);
    final accounts = (await tester.runAsync(() => repo.watchAccounts(jarId).first))!;
    // Desde la predeterminada (Banco) a la otra (Efectivo).
    expect({for (final a in accounts) a.account.name: a.balanceMinor}, {'Efectivo': 5000, 'Banco': -5000});
  });

  testWidgets('Más: cambiar acento e idioma', (tester) async {
    await pumpApp(tester);
    await openSettings(tester);
    await tester.scrollUntilVisible(find.bySemanticsLabel('Blanco'), 200, scrollable: find.byType(Scrollable).last);
    await tester.ensureVisible(find.bySemanticsLabel('Blanco'));
    await settle(tester);
    await tester.tap(find.bySemanticsLabel('Blanco'));
    await settle(tester);
    expect((await tester.runAsync(repo.readPrefs))!['accent'], 'white');

    await tester.scrollUntilVisible(find.text('English'), 200, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.text('English'));
    await settle(tester);
    expect(find.text('Settings'), findsWidgets);
    expect(find.text('Accent color'), findsOneWidget);
  });

  testWidgets('la app en inglés crea categorías en inglés', (tester) async {
    await pumpApp(tester, locale: 'en');
    expect(find.text('Today'), findsWidgets);
    await tester.tap(find.byTooltip('Add transaction'));
    await settle(tester);
    expect(find.text('Groceries'), findsNothing);
    expect(find.text('Food'), findsWidgets);
  });
}

/// Más → Ajustes.
Future<void> openSettings(WidgetTester tester) async {
  await tester.tap(find.text('Más').last);
  await settle(tester);
  await tester.scrollUntilVisible(find.text('Ajustes'), 200, scrollable: find.byType(Scrollable).last);
  await tester.tap(find.text('Ajustes'));
  await settle(tester);
}

/// pumpAndSettle con límite corto: si algo no se estabiliza, el test falla rápido en vez de colgarse.
Future<void> settle(WidgetTester tester) =>
    tester.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 20));
