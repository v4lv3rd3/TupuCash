import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tupucash/data/db.dart';
import 'package:tupucash/data/investments.dart';
import 'package:tupucash/data/repository.dart';
import 'package:tupucash/state/providers.dart';
import 'package:tupucash/ui/theme.dart';
import 'package:tupucash/ui/widgets.dart';

/// Una compra dentro de una cartera (efectivo → fondo en la misma cuenta) suma 0 para la cuenta, pero en las listas
/// salía «0,00 €» con el nombre de la cuenta. Ahora: «Compra · fondo», lo comprado en neutro y sus participaciones (o
/// «pendiente de precio» mientras el fondo no publica el de ese día).
void main() {
  setUpAll(() async {
    await (FontLoader('PlusJakartaSans')..addFont(rootBundle.load('assets/fonts/PlusJakartaSans.ttf'))).load();
  });

  testWidgets('compra de cartera: nombre del fondo, importe y «pendiente de precio»; con precio, sus participaciones', (tester) async {
    late Repository repo;
    late String cartera, jarId;
    late List<TxnView> txns;
    await tester.runAsync(() async {
      repo = Repository(AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true)));
      final jar = jarId = await repo.ensureDefaultJar('es');
      cartera = await repo.createAccount(jarId: jar, name: 'Invest', group: 'investment', currency: 'EUR', openingMinor: 50000, locale: 'es');
      final inv = Investments(repo);
      // Precio a mano (sin descargar nada): 100 € hoy.
      final asset = await inv.addPosition(accountId: cartera, name: 'Vanguard U.S. 500', isinOrSymbol: '', units: 1, price: 100);
      // Como un fondo con precio automático que aún no ha publicado el de ese día.
      await repo.db.customStatement('UPDATE assets SET auto_price = 1');
      await inv.buy(cartera, asset, 25100, date: '2099-01-01');
      txns = await repo.watchAccountTxns(cartera).first;
    });
    final buy = txns.firstWhere((v) => v.txn.kind == 'trade' && v.lines.any((l) => l.amountMinor == 25100));
    expect(buy.displayMinor, 0, reason: 'para la cuenta sigue sumando 0 (totales y exportaciones)');

    Future<void> show(TxnView v) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(repo),
          initialSettingsProvider.overrideWithValue(AppSettings(accent: 'green', theme: 'dark', locale: 'es', jarId: jarId)),
        ],
        child: MaterialApp(
          theme: buildTheme(Accent.byKey('green')),
          locale: const Locale('es'),
          supportedLocales: const [Locale('es'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Scaffold(body: TxnTile(v)),
        ),
      ));
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
    }

    await show(buy);
    expect(find.text('Compra · Vanguard U.S. 500'), findsOneWidget);
    expect(find.textContaining('dentro de la cartera'), findsOneWidget);
    expect(find.textContaining('251,00'), findsOneWidget, reason: 'lo comprado, no 0,00 €');
    expect(find.textContaining('+251'), findsNothing, reason: 'en neutro, sin signo');
    expect(find.text('pendiente de precio'), findsOneWidget);

    // La posición añadida con sus participaciones: se ven.
    final open = txns.firstWhere((v) => v.txn.kind == 'trade' && v.lines.any((l) => l.quantityMinor != null && l.quantityMinor! > 0));
    await show(open);
    expect(find.textContaining('+1'), findsOneWidget);
    expect(find.text('pendiente de precio'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => repo.db.close());
  });
}
