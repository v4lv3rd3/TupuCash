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
import 'package:tupucash/ui/crypto_setup.dart';

class _CryptoSource implements PriceSource {
  @override
  Future<List<PriceQuote>> search(String q, {String? currency, bool crypto = false}) async => [
        PriceQuote(symbol: 'cg:bitcoin@eur', name: 'Bitcoin (BTC)', currency: 'EUR', price: 80000, date: DateTime.now(), exchange: 'CoinGecko', type: 'crypto'),
      ];
  @override
  Future<List<(DateTime, double)>> history(String symbol, DateTime from) async => [(DateTime.now(), 80000.0)];
  @override
  Future<List<(DateTime, double)>> fxHistory(String from, String to, DateTime start) async => const [];
}

void main() {
  setUpAll(() async {
    await (FontLoader('PlusJakartaSans')..addFont(rootBundle.load('assets/fonts/PlusJakartaSans.ttf'))).load();
  });

  test('adivina la cripto por el nombre de la cuenta', () {
    expect(guessCryptoQuery('BTC wirex'), 'btc');
    expect(guessCryptoQuery('Wirex USDC'), 'usdc');
    expect(guessCryptoQuery('Mi monedero'), 'mi');
  });

  testWidgets('cripto sin configurar: al tocar BTC se configura y se apunta en BTC', (tester) async {
    late AppDatabase db;
    late Repository repo;
    late String jarId, btc;
    await tester.runAsync(() async {
      db = AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
      repo = Repository(db);
      jarId = await repo.ensureDefaultJar('es');
      // La pregunta de la hora al guardar tiene su propia prueba; aquí no es lo que se prueba.
      await repo.setPref('qeAskTime', '0');
      btc = await repo.createAccount(jarId: jarId, name: 'BTC wirex', group: 'crypto', currency: 'EUR', openingMinor: 16000, locale: 'es');
      await repo.setPref('defaultAccount:$jarId', btc);
    });
    tester.view.physicalSize = const Size(1080, 2340);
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
        investmentsProvider.overrideWithValue(Investments(repo, source: _CryptoSource())),
        initialSettingsProvider.overrideWithValue(AppSettings(accent: 'green', theme: 'dark', locale: 'es', jarId: jarId)),
      ],
      child: const TupuCashApp(),
    ));
    await settle();
    await tester.tap(find.byTooltip('Apuntar movimiento'));
    await settle();
    await tester.tap(find.text('Ingreso'));
    await settle();
    await tester.tap(find.text('Salario').last);
    await settle();
    expect(find.text('BTC'), findsOneWidget, reason: 'el botón sale aunque la cuenta no siga ninguna cripto');
    await tester.tap(find.text('BTC'));
    await settle();
    expect(find.textContaining('¿Qué criptomoneda es «BTC wirex»?'), findsOneWidget);
    await tester.tap(find.text('Bitcoin (BTC)'));
    await settle();
    expect(find.text('0,002'), findsOneWidget, reason: '160 € / 80 000 €');
    await tester.tap(find.text('Guardar'));
    await settle();
    // Ya en BTC: 0,0001 BTC.
    for (final k in ['0', ',', '0', '0', '0', '1']) {
      await tester.tap(find.text(k).last);
      await tester.pump();
    }
    expect(find.textContaining('Guardar ingreso · 0,0001'), findsOneWidget);
    await tester.tap(find.textContaining('Guardar ingreso'));
    await settle();
    await tester.runAsync(() async {
      final acc = await (db.select(db.accounts)..where((a) => a.id.equals(btc))).getSingle();
      expect(acc.assetId, isNotNull);
      final lines = await (db.select(db.txnLines)..where((l) => l.accountId.equals(btc) & l.quantityMinor.isNotNull() & l.deletedAt.isNull())).get();
      expect(lines.map((l) => l.quantityMinor), contains(10000), reason: '0,0001 BTC en satoshis');
    });
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => db.close());
  });
}
