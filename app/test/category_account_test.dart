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

/// Cuenta por defecto de una categoría: al apuntar con ella, la cuenta cambia sola (salvo si se eligió a mano).
void main() {
  setUpAll(() async {
    await (FontLoader('PlusJakartaSans')..addFont(rootBundle.load('assets/fonts/PlusJakartaSans.ttf'))).load();
  });

  late AppDatabase db;
  late Repository repo;
  late String jarId;
  late Account cash, bank;

  Future<void> settle(WidgetTester tester) =>
      tester.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 20));

  Future<void> pumpApp(WidgetTester tester) async {
    await tester.runAsync(() async {
      db = AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
      repo = Repository(db);
      jarId = await repo.ensureDefaultJar('es');
      // La pregunta de la hora al guardar tiene su propia prueba; aquí no es lo que se prueba.
      await repo.setPref('qeAskTime', '0');
      cash = await (db.select(db.accounts)..where((a) => a.name.equals('Efectivo'))).getSingle();
      bank = await (db.select(db.accounts)..where((a) => a.name.equals('Banco'))).getSingle();
      await repo.setPref('defaultAccount:$jarId', cash.id); // predeterminada de la hucha: Efectivo
      final food = await (db.select(db.categories)..where((c) => c.name.equals('Comida') & c.parentId.isNull())).getSingle();
      await repo.setCategoryAccount(food.id, bank.id);
    });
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

  Future<String?> lastTxnAccount() async {
    final t = await (db.select(db.txns)..orderBy([(t) => OrderingTerm.desc(t.createdAt)])..limit(1)).getSingle();
    final l = await (db.select(db.txnLines)..where((l) => l.transactionId.equals(t.id) & l.accountId.isNotNull())).getSingle();
    return l.accountId;
  }

  testWidgets('la subcategoría hereda la cuenta de su categoría; otra categoría vuelve a la predeterminada de la hucha', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byTooltip('Apuntar movimiento'));
    await settle(tester);
    await tester.tap(find.text('Comida').last);
    await settle(tester);
    await tester.tap(find.text('Supermercado'));
    await settle(tester);
    expect(find.text('Banco'), findsOneWidget, reason: 'cuenta por defecto de «Comida»');
    expect(find.text('Efectivo'), findsNothing);
    // Cambia de categoría (volver): «Casa» no tiene cuenta propia → la de partida.
    await tester.tap(find.textContaining('Supermercado', findRichText: true).last);
    await settle(tester);
    await tester.tap(find.byTooltip('Atrás').first);
    await settle(tester);
    await tester.tap(find.text('Casa').last);
    await settle(tester);
    await tester.tap(find.text('Luz'));
    await settle(tester);
    expect(find.text('Efectivo'), findsOneWidget);
    // Y otra vez Comida, y se guarda en Banco.
    await tester.tap(find.textContaining('Luz', findRichText: true).last);
    await settle(tester);
    await tester.tap(find.byTooltip('Atrás').first);
    await settle(tester);
    await tester.tap(find.text('Comida').last);
    await settle(tester);
    await tester.tap(find.text('Restaurantes'));
    await settle(tester);
    for (final k in ['1', '2']) {
      await tester.tap(find.text(k).last);
      await tester.pump();
    }
    await tester.tap(find.textContaining('Guardar gasto'));
    await settle(tester);
    await tester.runAsync(() async => expect(await lastTxnAccount(), bank.id));
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => db.close());
  });

  testWidgets('si se elige la cuenta a mano, la categoría ya no la cambia', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byTooltip('Apuntar movimiento'));
    await settle(tester);
    await tester.tap(find.text('Casa').last);
    await settle(tester);
    await tester.tap(find.text('Luz'));
    await settle(tester);
    await tester.tap(find.text('Efectivo'));
    await settle(tester);
    await tester.tap(find.text('Banco').last);
    await settle(tester);
    await tester.tap(find.textContaining('Luz', findRichText: true).last);
    await settle(tester);
    await tester.tap(find.byTooltip('Atrás').first);
    await settle(tester);
    await tester.tap(find.text('Comida').last);
    await settle(tester);
    await tester.tap(find.text('Supermercado'));
    await settle(tester);
    expect(find.text('Banco'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => db.close());
  });

  testWidgets('la ficha de la categoría permite elegirla', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Más').last);
    await settle(tester);
    await tester.tap(find.text('Categorías'));
    await settle(tester);
    await tester.tap(find.byIcon(Icons.edit_rounded).at(1)); // Transporte
    await settle(tester);
    expect(find.text('Cuenta por defecto'), findsOneWidget);
    expect(find.text('Ninguna: la predeterminada de la hucha'), findsOneWidget);
    await tester.tap(find.text('Cuenta por defecto'));
    await settle(tester);
    await tester.tap(find.text('Banco').last);
    await settle(tester);
    await tester.runAsync(() async {
      final t = await (db.select(db.categories)..where((c) => c.name.equals('Transporte'))).getSingle();
      expect(t.defaultAccountId, bank.id);
    });
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => db.close());
  });
}
