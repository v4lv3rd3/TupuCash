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
import 'package:tupucash/ui/reports.dart';

void main() {
  setUpAll(() async {
    await (FontLoader('PlusJakartaSans')..addFont(rootBundle.load('assets/fonts/PlusJakartaSans.ttf'))).load();
  });

  testWidgets('informes con barras: se puede elegir cualquier mes (se ve su valor), no solo el de por defecto', (tester) async {
    late AppDatabase db;
    late Repository repo;
    late String jarId;
    await tester.runAsync(() async {
      db = AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
      repo = Repository(db);
      jarId = await repo.ensureDefaultJar('es');
      await repo.setJarColor(jarId, 1); // azul
      final bank = (await (db.select(db.accounts)..where((a) => a.name.equals('Banco'))).getSingle()).id;
      final cats = await db.select(db.categories).get();
      final exp = cats.firstWhere((c) => c.kind == 'expense').id, inc = cats.firstWhere((c) => c.kind == 'income').id;
      final now = DateTime.now();
      String day(int monthsAgo) => DateTime(now.year, now.month - monthsAgo, 10).toIso8601String().substring(0, 10);
      // Hace dos meses ahorró el 60 %; el mes pasado, el 20 %.
      await repo.addIncomeExpense(jarId: jarId, kind: 'income', accountId: bank, currency: 'EUR', split: [(inc, 100000)], date: day(2));
      await repo.addIncomeExpense(jarId: jarId, kind: 'expense', accountId: bank, currency: 'EUR', split: [(exp, 40000)], date: day(2));
      await repo.addIncomeExpense(jarId: jarId, kind: 'income', accountId: bank, currency: 'EUR', split: [(inc, 100000)], date: day(1));
      await repo.addIncomeExpense(jarId: jarId, kind: 'expense', accountId: bank, currency: 'EUR', split: [(exp, 80000)], date: day(1));
    });
    tester.view.physicalSize = const Size(411, 891);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await tester.pumpWidget(ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(repo),
        initialSettingsProvider.overrideWithValue(AppSettings(accent: 'blue', theme: 'dark', locale: 'es', jarId: jarId)),
      ],
      child: const TupuCashApp(),
    ));
    await settle();
    tester.state<NavigatorState>(find.byType(Navigator).first)
        .push(MaterialPageRoute<void>(builder: (_) => const ReportPage(type: ReportType.savingsRate)));
    await settle();
    if (const bool.fromEnvironment('SHOTS')) {
      await expectLater(find.byType(Scaffold).last, matchesGoldenFile('/nobackup/tmp/shots-inf/ahorro-antes.png'));
    }
    // Al principio se marca el último mes («60 %» solo sale en el resumen del mejor mes).
    final before = find.text('60 %').evaluate().length;
    // Toca la barra de hace dos meses: se ve su valor.
    final now = DateTime.now();
    const months = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];
    final label = months[(DateTime(now.year, now.month - 2).month) - 1];
    await tester.tap(find.text(label).first);
    await settle();
    expect(find.text('60 %').evaluate().length, greaterThan(before), reason: 'se ve el valor de la barra elegida');
    // Lo de arriba pasa a ser de ese mes, y «Todo el periodo» vuelve.
    expect(find.textContaining('Has ahorrado en $label'), findsOneWidget);
    expect(find.textContaining('600,00'), findsWidgets, reason: 'ahorró 600 € de 1.000 € ese mes');
    if (const bool.fromEnvironment('SHOTS')) {
      await expectLater(find.byType(Scaffold).last, matchesGoldenFile('/nobackup/tmp/shots-inf/ahorro-mes.png'));
    }
    await tester.tap(find.text('Todo el periodo'));
    await settle();
    expect(find.text('Has ahorrado de tus ingresos'), findsOneWidget);
    if (const bool.fromEnvironment('SHOTS')) {
      await expectLater(find.byType(Scaffold).last, matchesGoldenFile('/nobackup/tmp/shots-inf/ahorro-azul.png'));
    }
  });
}
