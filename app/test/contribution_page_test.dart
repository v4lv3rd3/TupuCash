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
import 'package:tupucash/ui/fund.dart';

void main() {
  setUpAll(() async {
    await (FontLoader('PlusJakartaSans')..addFont(rootBundle.load('assets/fonts/PlusJakartaSans.ttf'))).load();
  });

  testWidgets('cambiar una aportación programada (a través del bróker): cambian el envío y la compra, no se crea otra', (tester) async {
    late AppDatabase db;
    late Repository repo;
    late String jarId, bank, broker, fund;
    await tester.runAsync(() async {
      db = AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
      repo = Repository(db);
      jarId = await repo.ensureDefaultJar('es');
      bank = (await (db.select(db.accounts)..where((a) => a.name.equals('Banco'))).getSingle()).id;
      broker = await repo.createAccount(jarId: jarId, name: 'MyInvestor', group: 'available', currency: 'EUR', openingMinor: 0, locale: 'es');
      fund = await repo.createAccount(jarId: jarId, name: 'Fondo', group: 'investment', currency: 'EUR', openingMinor: 0, locale: 'es');
      await repo.createSchedule(jarId: jarId, kind: 'transfer', accountId: bank, toAccountId: broker, amountMinor: 30000,
          note: 'Aportación a Fondo', startDate: '2027-01-28', businessDay: true, arrivalDays: 2);
      await repo.createSchedule(jarId: jarId, kind: 'transfer', accountId: broker, toAccountId: fund, amountMinor: 30000,
          note: 'Aportación a Fondo', startDate: '2027-02-06', businessDay: true);
    });
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    Future<void> settle() async {
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await tester.pumpWidget(ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(repo),
        initialSettingsProvider.overrideWithValue(AppSettings(accent: 'green', theme: 'dark', locale: 'es', jarId: jarId)),
      ],
      child: const TupuCashApp(),
    ));
    await settle();
    late List<Schedule> scs;
    late Account fundAcc;
    await tester.runAsync(() async {
      scs = await db.select(db.schedules).get();
      fundAcc = await (db.select(db.accounts)..where((a) => a.id.equals(fund))).getSingle();
    });
    final feeder = scs.firstWhere((x) => x.toAccountId == broker), buy = scs.firstWhere((x) => x.toAccountId == fund);
    tester.state<NavigatorState>(find.byType(Navigator).first).push(MaterialPageRoute<void>(
        builder: (_) => ContributionPage(fund: fundAcc, buy: buy, feeder: feeder)));
    await settle();
    expect(find.text('Aportación programada'), findsOneWidget);
    expect(find.widgetWithText(TextField, '300'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, '300'), '350');
    await settle();
    final list = find.descendant(of: find.byType(ContributionPage), matching: find.byType(Scrollable)).first;
    await tester.drag(list, const Offset(0, -700));
    await settle();
    expect(find.textContaining('Sale el'), findsWidgets, reason: 'vista previa de las próximas fechas');
    await tester.ensureVisible(find.text('Guardar'));
    await tester.tap(find.text('Guardar'));
    await settle();
    await tester.runAsync(() async {
      final after = await (db.select(db.schedules)..where((x) => x.deletedAt.isNull())).get();
      expect(after.length, 2, reason: 'se cambian, no se crea otra');
      expect(after.map((x) => x.amountMinor).toSet(), {35000});
      expect(after.every((x) => x.businessDay), isTrue);
      expect(after.firstWhere((x) => x.toAccountId == broker).arrivalDays, 2);
    });
    await tester.runAsync(() => db.close());
  });
}
