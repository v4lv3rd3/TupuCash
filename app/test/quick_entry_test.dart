import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tupucash/core/ids.dart';
import 'package:tupucash/data/db.dart';
import 'package:tupucash/data/debts.dart';
import 'package:tupucash/data/repository.dart';
import 'package:tupucash/main.dart';
import 'package:tupucash/state/providers.dart';
import 'package:tupucash/state/sharing.dart';
import 'package:tupucash/ui/quick_entry.dart';

/// Entrada rápida: modo Deuda, deslizar para cambiar de tipo, minimizar como borrador y sus ajustes.
void main() {
  setUpAll(() async {
    await (FontLoader('PlusJakartaSans')..addFont(rootBundle.load('assets/fonts/PlusJakartaSans.ttf'))).load();
  });

  late AppDatabase db;
  late Repository repo;
  late String jarId;

  Future<void> settle(WidgetTester tester) =>
      tester.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 20));

  Future<void> start(WidgetTester tester, {bool fresh = true}) async {
    if (fresh) {
      await tester.runAsync(() async {
        db = AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
        repo = Repository(db);
        jarId = await repo.ensureDefaultJar('es');
        // La pregunta de la hora al guardar tiene su propia prueba; aquí no es lo que se prueba.
        await repo.setPref('qeAskTime', '0');
        await repo.setPref('tutorialDone', '1');
      });
    }
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      key: UniqueKey(),
      overrides: [
        repositoryProvider.overrideWithValue(repo),
        initialSettingsProvider.overrideWithValue(AppSettings(accent: 'green', theme: 'dark', locale: 'es', jarId: jarId)),
      ],
      child: const TupuCashApp(),
    ));
    await settle(tester);
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.tap(f.last);
    await settle(tester);
  }

  Future<void> type(WidgetTester tester, String digits) async {
    for (final k in digits.split('')) {
      await tester.tap(find.text(k).last);
      await tester.pump();
    }
    await settle(tester);
  }

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await settle(tester);
  }

  Future<List<AccountBalance>> debtAccounts(WidgetTester tester) async {
    final all = await tester.runAsync(() => repo.watchAccounts(jarId).first);
    return all!.where((b) => Debts.isDebt(b.account)).toList();
  }

  testWidgets('con fecha futura queda planificado («Una sola vez», pendiente de confirmar); sin hora, de todo el día', (tester) async {
    await start(tester);
    final day = DateTime.now().add(const Duration(days: 11));
    final ctx = tester.element(find.byType(Scaffold).first);
    // ignore: unawaited_futures
    QuickEntryPage.open(ctx, date: day);
    await settle(tester);
    await tap(tester, find.text('Comida'));
    if (find.text('Todo Comida').evaluate().isNotEmpty) await tap(tester, find.text('Todo Comida'));
    await type(tester, '13');
    expect(find.textContaining('Todo el día'), findsWidgets, reason: 'el día futuro enseña la hora (o todo el día)');
    await tap(tester, find.textContaining('Guardar gasto'));
    final scs = (await tester.runAsync(() => db.select(db.schedules).get()))!;
    expect(scs.map((x) => (x.freq, x.autoPost, x.time)), [('once', false, null)]);
    final key = '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';
    final txns = (await tester.runAsync(() => (db.select(db.txns)..where((t) => t.scheduleId.equals(scs.single.id))).get()))!;
    expect(txns.map((t) => (t.date, t.status)), [(key, 'planned')]);
  });

  testWidgets('borrar mientras se escribe la nota borra la nota, no el importe', (tester) async {
    await start(tester);
    final ctx = tester.element(find.byType(Scaffold).first);
    // ignore: unawaited_futures
    QuickEntryPage.open(ctx);
    await settle(tester);
    await tap(tester, find.text('Comida'));
    if (find.text('Todo Comida').evaluate().isNotEmpty) await tap(tester, find.text('Todo Comida'));
    await type(tester, '25');
    expect(find.textContaining('25,00'), findsWidgets);
    await tap(tester, find.text('Nota'));
    final note = find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'Nota');
    await tester.enterText(note, 'Dinero de la comunón');
    await settle(tester);
    // Corregir en medio: el cursor detrás de la «ó» de «comunón».
    final ctl = tester.widget<TextField>(note).controller!;
    ctl.selection = TextSelection.collapsed(offset: 'Dinero de la comunó'.length);
    await tester.pump();
    // La tecla de borrar (en Android también la del teclado del móvil) llega con el foco en la nota.
    for (var i = 0; i < 2; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pump();
    }
    await settle(tester);
    expect(find.textContaining('25,00'), findsWidgets, reason: 'el importe no cambia');
    // Lo de la nota es del campo: se escribe donde está el cursor, aunque la pantalla se redibuje.
    await tester.enterText(note, 'Dinero de la comunión');
    await settle(tester);
    expect(tester.widget<TextField>(note).controller!.text, 'Dinero de la comunión');
    // Las cifras escritas en la nota tampoco van al importe.
    await tester.sendKeyEvent(LogicalKeyboardKey.digit7);
    await settle(tester);
    expect(find.textContaining('25,00'), findsWidgets);
    expect(find.textContaining('257'), findsNothing);
  });

  testWidgets('al guardar algo de hoy sin hora se pregunta: la de ahora, sin hora o no volver a preguntar', (tester) async {
    await start(tester);
    final container = ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
    await tester.runAsync(() => container.read(quickEntryOptionsProvider.notifier).setAskTime(true));
    void noSnack() => tester.state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger).first).clearSnackBars();
    Future<void> addExpense(String amount, String answer) async {
      noSnack(); // el aviso de «Guardado» del anterior taparía el botón de guardar
      await settle(tester);
      final ctx = tester.element(find.byType(Scaffold).first);
      // ignore: unawaited_futures
      QuickEntryPage.open(ctx);
      await settle(tester);
      await tap(tester, find.text('Comida'));
      if (find.text('Todo Comida').evaluate().isNotEmpty) await tap(tester, find.text('Todo Comida'));
      await type(tester, amount);
      await tap(tester, find.textContaining('Guardar gasto'));
      expect(find.text('No tiene hora'), findsOneWidget);
      await tap(tester, find.text(answer));
    }

    await addExpense('5', 'Sin hora');
    await addExpense('7', 'La hora de ahora');
    final txns = (await tester.runAsync(() => (db.select(db.txns)..where((t) => t.kind.equals('expense'))).get()))!;
    expect(txns.length, 2);
    expect(txns.where((t) => t.time == null).length, 1);
    final timed = txns.firstWhere((t) => t.time != null).time!;
    expect(RegExp(r'^\d{2}:\d{2}$').hasMatch(timed), isTrue);
    // «No volver a preguntar»: la siguiente se guarda sin preguntar.
    await addExpense('9', 'Sin hora y no volver a preguntar');
    expect(container.read(quickEntryOptionsProvider).askTime, isFalse);
    noSnack();
    await settle(tester);
    final ctx = tester.element(find.byType(Scaffold).first);
    // ignore: unawaited_futures
    QuickEntryPage.open(ctx);
    await settle(tester);
    await tap(tester, find.text('Comida'));
    if (find.text('Todo Comida').evaluate().isNotEmpty) await tap(tester, find.text('Todo Comida'));
    await type(tester, '3');
    await tap(tester, find.textContaining('Guardar gasto'));
    expect(find.text('No tiene hora'), findsNothing);
    expect((await tester.runAsync(() => (db.select(db.txns)..where((t) => t.kind.equals('expense'))).get()))!.length, 4);
  });

  testWidgets('deuda desde la entrada rápida: persona nueva, le presto, y luego me devuelve parte', (tester) async {
    await start(tester);
    await tap(tester, find.byTooltip('Apuntar movimiento'));
    await tap(tester, find.text('Deuda'));
    await tester.enterText(find.byKey(const ValueKey('person-search')), 'Juan');
    await settle(tester);
    await tap(tester, find.text('+ Nueva: «Juan»'));
    // Sin deudas aún: devolver no está disponible.
    expect(find.text('No te debe nada'), findsOneWidget);
    expect(find.text('No le debes nada'), findsOneWidget);
    await tap(tester, find.text('Le presto'));
    await type(tester, '20');
    await tap(tester, find.text('Concepto'));
    await tester.enterText(find.byType(TextField).last, 'Cena');
    await settle(tester);
    await tap(tester, find.textContaining('Le presto ·'));

    var debts = await debtAccounts(tester);
    expect(debts.length, 1);
    expect(debts.single.account.name, 'Cena');
    expect(debts.single.balanceMinor, 2000);
    await tester.pump(const Duration(seconds: 6)); // que se vaya el aviso de «Guardado» (taparía el botón)

    // Otra vez: Juan sale en la lista con lo que debe; «Me devuelve» 5 € de esa deuda.
    await tap(tester, find.byTooltip('Apuntar movimiento'));
    await tap(tester, find.text('Deuda'));
    expect(find.text('Te debe 20,00 €'), findsOneWidget);
    await tap(tester, find.text('Juan'));
    await tap(tester, find.text('Me devuelve'));
    expect(find.text('Pendiente: 20,00 €'), findsOneWidget);
    await type(tester, '5');
    await tap(tester, find.textContaining('Me devuelve ·'));
    debts = await debtAccounts(tester);
    expect(debts.single.balanceMinor, 1500);

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => db.close());
  });

  testWidgets('deslizar a los lados cambia de tipo; hacia abajo minimiza y queda el borrador, también al reiniciar',
      (tester) async {
    await start(tester);
    await tap(tester, find.byTooltip('Apuntar movimiento'));
    expect(find.text('Comida'), findsWidgets);
    await tester.fling(find.text('Comida').last, const Offset(-300, 0), 1200);
    await settle(tester);
    expect(find.text('Salario'), findsWidgets, reason: 'de Gasto a Ingreso');
    await tester.fling(find.text('Salario').last, const Offset(300, 0), 1200);
    await settle(tester);
    expect(find.text('Comida'), findsWidgets, reason: 'y de vuelta a Gasto');

    // Categoría e importe, y minimizar arrastrando la cabecera hacia abajo.
    await tap(tester, find.text('Comida'));
    await tap(tester, find.text('Supermercado'));
    await type(tester, '125');
    await tester.drag(find.text('Gasto').last, const Offset(0, 400));
    await settle(tester);
    expect(find.text('Gasto · Supermercado · 125,00 €'), findsOneWidget);

    // Reiniciar la app: el borrador sigue.
    await start(tester, fresh: false);
    expect(find.text('Borrador guardado'), findsOneWidget);
    await tap(tester, find.text('Borrador guardado'));
    expect(find.text('125,00 €'), findsOneWidget);
    await tap(tester, find.textContaining('Guardar gasto ·'));
    expect(find.text('Borrador guardado'), findsNothing, reason: 'al apuntarlo, el borrador se quita');
    final saved = await tester.runAsync(() => (db.select(db.txns)..where((t) => t.deletedAt.isNull())).get());
    expect(saved!.length, 1);

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => db.close());
  });

  testWidgets('«+» con borrador pregunta; sin borradores ni gesto en Ajustes, atrás descarta y deslizar no cambia',
      (tester) async {
    await start(tester);
    await tap(tester, find.byTooltip('Apuntar movimiento'));
    await tap(tester, find.text('Comida'));
    await tap(tester, find.text('Supermercado'));
    await type(tester, '7');
    await back(tester); // vuelve a subcategorías
    await back(tester); // a categorías
    await back(tester); // sale: borrador
    expect(find.text('Borrador guardado'), findsOneWidget);
    await tap(tester, find.byTooltip('Apuntar movimiento'));
    expect(find.text('Tienes un borrador sin guardar'), findsOneWidget);
    await tap(tester, find.text('Seguir con el borrador'));
    expect(find.text('7,00 €'), findsOneWidget);
    await back(tester); // el borrador se abre en el importe: atrás sale (y lo vuelve a dejar guardado)
    expect(find.text('Borrador guardado'), findsOneWidget);

    // Ajustes: sin borrador y sin gesto.
    final c = ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));
    await tester.runAsync(() async {
      await c.read(quickEntryOptionsProvider.notifier).setDrafts(false);
      await c.read(quickEntryOptionsProvider.notifier).setSwipe(false);
    });
    await settle(tester);
    expect(find.text('Borrador guardado'), findsNothing, reason: 'desactivarlo quita el que había');
    await tap(tester, find.byTooltip('Apuntar movimiento'));
    await tester.fling(find.text('Comida').last, const Offset(-300, 0), 1200);
    await settle(tester);
    expect(find.text('Salario'), findsNothing, reason: 'sin gesto, deslizar no cambia de tipo');
    await tap(tester, find.text('Comida'));
    await tap(tester, find.text('Supermercado'));
    await type(tester, '9');
    await back(tester);
    await back(tester);
    await back(tester);
    expect(find.text('Borrador guardado'), findsNothing);
    final prefs = await tester.runAsync(() => repo.readPrefs());
    expect(prefs!['qeDrafts'], '0');
    expect(prefs['qeSwipe'], '0');

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => db.close());
  });

  testWidgets('cuenta predeterminada al apuntar; al devolver una deuda, la cuenta de la que salió', (tester) async {
    await tester.runAsync(() async {
      db = AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
      repo = Repository(db);
      jarId = await repo.ensureDefaultJar('es');
      // La pregunta de la hora al guardar tiene su propia prueba; aquí no es lo que se prueba.
      await repo.setPref('qeAskTime', '0');
      await repo.setPref('tutorialDone', '1');
      final bank = await (db.select(db.accounts)..where((a) => a.name.equals('Banco'))).getSingle();
      final cash = await (db.select(db.accounts)..where((a) => a.name.equals('Efectivo'))).getSingle();
      final debts = Debts(repo);
      final miki = await debts.contactNamed(jarId, 'Miki');
      await debts.lend(jarId: jarId, contactId: miki, accountId: bank.id, amountMinor: 2294, date: '2026-12-07', locale: 'es', concept: 'Café');
      await repo.setPref('defaultAccount:$jarId', cash.id);
    });
    await start(tester, fresh: false);

    // Un gasto nuevo: la predeterminada (Efectivo), no la última usada (Banco).
    await tap(tester, find.byTooltip('Apuntar movimiento'));
    await tap(tester, find.text('Comida'));
    await tap(tester, find.text('Supermercado'));
    expect(find.text('Efectivo'), findsOneWidget);
    await back(tester);
    await back(tester);
    await back(tester);
    await tap(tester, find.byTooltip('Descartar borrador'));

    // Me devuelve: la cuenta de la que salió la deuda (Banco).
    await tap(tester, find.byTooltip('Apuntar movimiento'));
    await tap(tester, find.text('Deuda'));
    await tap(tester, find.text('Miki'));
    await tap(tester, find.text('Me devuelve'));
    expect(find.text('Banco'), findsOneWidget);
    expect(find.text('Llega a'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => db.close());
  });

  testWidgets('hucha compartida de solo lectura: sin «+», con aviso, sin apuntar ni editar, y la autoría a la vista',
      (tester) async {
    await tester.runAsync(() async {
      db = AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
      repo = Repository(db);
      jarId = await repo.ensureDefaultJar('es');
      // La pregunta de la hora al guardar tiene su propia prueba; aquí no es lo que se prueba.
      await repo.setPref('qeAskTime', '0');
      await repo.setPref('tutorialDone', '1');
      final acc = await (db.select(db.accounts)..where((a) => a.name.equals('Banco'))).getSingle();
      final cat = (await db.select(db.categories).get()).firstWhere((x) => x.kind == 'expense').id;
      final id = await repo.addIncomeExpense(jarId: jarId, kind: 'expense', accountId: acc.id, currency: 'EUR', split: [(cat, 1200)],
          date: dateKey(DateTime.now()), note: 'Compra de Luis');
      await (db.update(db.txns)..where((x) => x.id.equals(id))).write(const TxnsCompanion(createdBy: Value('u-luis')));
    });
    await start(tester, fresh: false);
    final c = ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));
    c.read(jarAccessProvider.notifier).update([
      {
        'id': jarId,
        'role': 'viewer',
        'members': [
          {'userId': 'u-ana', 'username': 'ana', 'displayName': 'Ana', 'role': 'owner'},
          {'userId': 'u-luis', 'username': 'luis', 'displayName': 'Luis', 'role': 'editor'},
        ],
      },
    ]);
    await settle(tester);
    expect(find.byTooltip('Apuntar movimiento'), findsNothing);
    expect(find.textContaining('Solo lectura'), findsOneWidget);
    expect(find.textContaining('por Luis'), findsOneWidget, reason: 'quién lo apuntó');
    // El menú del movimiento: sin editar, duplicar ni borrar.
    await tap(tester, find.text('Compra de Luis'));
    expect(find.text('Editar'), findsNothing);
    expect(find.text('Borrar'), findsNothing);
    expect(find.textContaining('Apuntado por Luis'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await settle(tester);

    // Pasa a editor: vuelve el «+».
    c.read(jarAccessProvider.notifier).update([
      {'id': jarId, 'role': 'editor', 'members': const []},
    ]);
    await settle(tester);
    expect(find.byTooltip('Apuntar movimiento'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => db.close());
  });

  test('el borrador se guarda y se lee igual (JSON)', () {
    final d = EntryDraft(
      kind: EntryKind.debt,
      accountId: 'a1',
      exprText: '12+3',
      note: 'Cena',
      date: DateTime(2026, 3, 4),
      split: const [('c1', 100), ('c2', 50)],
      jarId: 'j',
      payee: 'Bar',
      tagIds: const ['t1'],
      contactId: 'p',
      personName: 'Juan',
      debtAction: DebtAction.lend,
      dueDate: DateTime(2026, 5, 1),
    );
    final r = EntryDraft.fromJson(d.toJson())!;
    expect(r.kind, EntryKind.debt);
    expect(r.exprText, '12+3');
    expect(r.split, d.split);
    expect(r.date, DateTime(2026, 3, 4));
    expect(r.dueDate, DateTime(2026, 5, 1));
    expect(r.tagIds, ['t1']);
    expect((r.payee, r.contactId, r.personName, r.debtAction), ('Bar', 'p', 'Juan', DebtAction.lend));
    expect(EntryDraft.fromJson({'kind': 'nada'}), isNull);
  });
}
