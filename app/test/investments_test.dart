import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tupucash/core/ids.dart';
import 'package:tupucash/data/db.dart';
import 'package:tupucash/data/investments.dart';
import 'package:tupucash/data/price_source.dart';
import 'package:tupucash/data/repository.dart';

/// Fuente de precios de mentira: el fondo vale 100 € el 1/11, 105 € el 3/11 y 110 € el 5/11.
class FakeSource implements PriceSource {
  int lookups = 0, histories = 0;
  @override
  Future<List<PriceQuote>> search(String q, {String? currency, bool crypto = false}) async {
    lookups++;
    return [
      PriceQuote(symbol: 'FAKE.L', name: 'Fondo S&P 500 de prueba', currency: 'GBP', price: 85, date: DateTime(2026, 11, 1), exchange: 'London', type: 'etf'),
      PriceQuote(symbol: 'FAKE.F', name: 'Fondo S&P 500 de prueba', currency: 'EUR', price: 100, date: DateTime(2026, 11, 1), exchange: 'XETRA', type: 'etf'),
    ];
  }

  /// 1 GBP = 1,2 EUR (y 1 USD = 0,9 EUR) todos los días.
  @override
  Future<List<(DateTime, double)>> fxHistory(String from, String to, DateTime start) async =>
      [(DateTime(2026, 1, 1), from == 'GBP' ? 1.2 : 0.9)];

  @override
  Future<List<(DateTime, double)>> history(String symbol, DateTime from) async {
    histories++;
    return [(DateTime(2026, 11, 1), 100.0), (DateTime(2026, 11, 3), 105.0), (DateTime(2026, 11, 5), 110.0)];
  }
}

void main() {
  late AppDatabase db;
  late Repository repo;
  late String jar;
  late Account bank;
  late String fund;
  late FakeSource src;
  late Investments inv;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    repo = Repository(db);
    jar = await repo.ensureDefaultJar('es');
    bank = await (db.select(db.accounts)..where((a) => a.name.equals('Banco'))).getSingle();
    // Como viene de Money Pro: saldo inicial de 900 € (lo aportado) en una cuenta de inversión.
    fund = await repo.createAccount(jarId: jar, name: 'S&P500', group: 'investment', currency: 'EUR', openingMinor: 90000, locale: 'es');
    await db.customStatement("UPDATE transactions SET date = '2026-10-01' WHERE kind = 'opening'");
    src = FakeSource();
    inv = Investments(repo, source: src);
  });
  tearDown(() => db.close());

  Future<int> balance(String id) async => (await repo.watchAccounts(jar).first).firstWhere((b) => b.account.id == id).balanceMinor;
  Future<Account> acc(String id) => (db.select(db.accounts)..where((a) => a.id.equals(id))).getSingle();

  test('configurar el fondo con sus participaciones: el saldo pasa a ser unidades × precio', () async {
    final p = await inv.setupFund(accountId: fund, name: '', isinOrSymbol: 'IE00BYX5MX67', units: 10, asOf: '2026-11-01');
    expect(p, 100);
    expect(await balance(fund), 100000, reason: '10 × 100 €');
    final i = (await inv.info(fund))!;
    expect(i.asset.name, 'Fondo S&P 500 de prueba');
    expect(i.asset.symbol, 'FAKE.F');
    expect(i.units, 10);
    expect(i.investedMinor, 90000);
    expect(i.gainMinor, 10000);
    // La revalorización no aparece en las listas de movimientos.
    final listed = await repo.txnsBetween(jar, '2026-01-01', '2026-12-31');
    expect(listed.where((v) => v.txn.kind == 'revaluation'), isEmpty);
  });

  test('aportación: recibe unidades al precio de su fecha (o el siguiente publicado) y se revaloriza', () async {
    await inv.setupFund(accountId: fund, name: 'S&P500', isinOrSymbol: 'IE00BYX5MX67', units: 10, asOf: '2026-11-01');
    await repo.addTransfer(jarId: jar, fromAccountId: bank.id, toAccountId: fund, amountMinor: 11000, currency: 'EUR', date: '2026-11-04');
    await inv.refresh(await acc(fund), force: true);
    final i = (await inv.info(fund))!;
    expect(i.units, closeTo(11, 1e-9), reason: '110 € al precio del 5/11 (110 €): 1 participación');
    expect(i.price, 110);
    expect(i.priceDate, '2026-11-05');
    expect(await balance(fund), 11 * 11000);
    expect(i.investedMinor, 90000 + 11000);
    // Repetir no cambia nada (ids deterministas).
    await inv.refresh(await acc(fund), force: true);
    expect(await balance(fund), 11 * 11000);
    expect((await inv.info(fund))!.units, closeTo(11, 1e-9));
  });

  test('retraso de compra: la aportación se invierte N días después de llegar', () async {
    await inv.setupFund(accountId: fund, name: 'S&P500', isinOrSymbol: 'X', units: 10, asOf: '2026-11-01');
    await inv.setInvestDelay(fund, 2);
    await repo.addTransfer(jarId: jar, fromAccountId: bank.id, toAccountId: fund, amountMinor: 11000, currency: 'EUR', date: '2026-11-02');
    await inv.refresh(await acc(fund), force: true);
    final i = (await inv.info(fund))!;
    expect(i.delayDays, 2);
    expect(i.units, closeTo(11, 1e-9), reason: 'llega el 2/11, se compra el 4/11 → precio del 5/11 (110 €)');
    expect(i.pendingMinor, 0);
  });

  test('mientras no se compra, el dinero cuenta como pendiente (no como participaciones)', () async {
    await inv.setupFund(accountId: fund, name: 'S&P500', isinOrSymbol: 'X', units: 10, asOf: '2026-11-01');
    await inv.setInvestDelay(fund, 30);
    final arrived = dateKey(addDays(DateTime.now(), -1));
    await repo.addTransfer(jarId: jar, fromAccountId: bank.id, toAccountId: fund, amountMinor: 20000, currency: 'EUR', date: arrived);
    await inv.refresh(await acc(fund), force: true);
    final i = (await inv.info(fund))!;
    expect(i.units, 10, reason: 'aún no se ha comprado nada');
    expect(i.pendingMinor, 20000);
    expect(i.nextBuyDate, dateKey(addDays(parseDateKey(arrived), 30)));
    expect(await balance(fund), 10 * 11000 + 20000, reason: 'participaciones × precio + lo pendiente');
    expect(i.investedMinor, 90000 + 20000);
    // Sin retraso la compra ya tocaba, pero sigue pendiente hasta que se publique un precio de ese día o posterior.
    await inv.setInvestDelay(fund, 0);
    final j = (await inv.info(fund))!;
    expect(j.pendingMinor, 20000);
    expect(j.nextBuyDate, arrived);
    expect(await balance(fund), 10 * 11000 + 20000, reason: 'no se pierde ni se duplica nada');
  });

  test('dinero aportado en un periodo: sin valoraciones ni ajustes (para la rentabilidad de la gráfica)', () async {
    await inv.setupFund(accountId: fund, name: 'S&P500', isinOrSymbol: 'X', units: 10, asOf: '2026-11-01');
    await repo.addTransfer(jarId: jar, fromAccountId: bank.id, toAccountId: fund, amountMinor: 11000, currency: 'EUR', date: '2026-11-04');
    await inv.refresh(await acc(fund), force: true);
    expect(await repo.netFlowsMinor(fund, '2026-10-31', '2026-11-30'), 11000);
    expect(await repo.netFlowsMinor(fund, '2026-09-01', '2026-11-30'), 90000 + 11000, reason: 'el saldo inicial de octubre cuenta como aportado');
  });

  test('ingreso escrito en unidades (0,5 participaciones): se valora al precio del día y suma esas unidades exactas', () async {
    await inv.setupFund(accountId: fund, name: 'S&P500', isinOrSymbol: 'X', units: 10, asOf: '2026-11-01');
    await inv.refresh(await acc(fund), force: true);
    final cat = await (db.select(db.categories)..where((c) => c.kind.equals('income') & c.parentId.isNull())).get().then((l) => l.first);
    final r = await inv.recordUnits(account: await acc(fund), kind: 'income', categoryId: cat.id, units: 0.5, date: '2026-11-04');
    expect(r!.$2, 5250, reason: '0,5 × 105 € (precio del 3/11, el anterior conocido)');
    await inv.refresh(await acc(fund), force: true);
    final i = (await inv.info(fund))!;
    expect(i.units, closeTo(10.5, 1e-9), reason: 'no se recalcula al precio de compra: son las unidades escritas');
    expect(await balance(fund), (10.5 * 11000).round());
    expect(Investments.unitLabel(i.asset), 'FAKE');
  });

  test('editar un ingreso en unidades y editarlo en dinero sin cambiar el importe conserva sus unidades', () async {
    await inv.setupFund(accountId: fund, name: 'S&P500', isinOrSymbol: 'X', units: 10, asOf: '2026-11-01');
    await inv.refresh(await acc(fund), force: true);
    final cat = await (db.select(db.categories)..where((c) => c.kind.equals('income') & c.parentId.isNull())).get().then((l) => l.first);
    final r = await inv.recordUnits(account: await acc(fund), kind: 'income', categoryId: cat.id, units: 0.5, date: '2026-11-04');
    Future<int?> q() async => (await (db.select(db.txnLines)
              ..where((l) => l.transactionId.equals(r!.$1) & l.accountId.equals(fund) & l.deletedAt.isNull()))
            .getSingle())
        .quantityMinor;
    final before = await q();
    // Cambiar solo la nota (importe igual): las unidades se quedan.
    await repo.updateTxn(r!.$1, kind: 'income', accountId: fund, categoryId: cat.id, amountMinor: r.$2, currency: 'EUR', date: '2026-11-04', note: 'nota');
    expect(await q(), before);
    // Editar en unidades: 0,25 al precio del día.
    final e = await inv.updateUnits(r.$1, account: await acc(fund), kind: 'income', categoryId: cat.id, units: 0.25, date: '2026-11-04');
    expect(e!.$2, 2625);
    expect(await q(), before! ~/ 2);
    await inv.refresh(await acc(fund), force: true);
    expect((await inv.info(fund))!.units, closeTo(10.25, 1e-9));
  });

  test('cantidades de cripto de menos de un céntimo se apuntan igual', () async {
    await inv.setupFund(accountId: fund, name: 'S&P500', isinOrSymbol: 'X', units: 10, asOf: '2026-11-01');
    await inv.refresh(await acc(fund), force: true);
    final cat = await (db.select(db.categories)..where((c) => c.kind.equals('income') & c.parentId.isNull())).get().then((l) => l.first);
    final r = await inv.recordUnits(account: await acc(fund), kind: 'income', categoryId: cat.id, units: 0.00002, date: '2026-11-04');
    expect(r, isNotNull);
    expect(r!.$2, 0, reason: '0,00002 × 105 € = 0,0021 € (menos de un céntimo)');
    await inv.refresh(await acc(fund), force: true);
    expect((await inv.info(fund))!.units, closeTo(10.00002, 1e-9));
  });

  test('cartera con varias posiciones: valor = unidades × precio + efectivo; reparto automático de lo que llega', () async {
    final cartera = await repo.createAccount(jarId: jar, name: 'MyInvestor', group: 'investment', currency: 'EUR', openingMinor: 100000, locale: 'es');
    await db.customStatement("UPDATE transactions SET date = '2026-10-01' WHERE kind = 'opening'");
    final quotes = await src.search('X');
    // Posición A: 3 participaciones del fondo (precio automático, 100 €; cuesta lo que vale).
    final a = await inv.addPosition(accountId: cartera, name: '', isinOrSymbol: 'X', units: 3, quote: quotes.firstWhere((q) => q.currency == 'EUR'));
    // Posición B: 4 acciones a 50 € (precio a mano) que costaron 150 €.
    await inv.addPosition(accountId: cartera, name: 'Acción B', isinOrSymbol: '', units: 4, price: 50, costMinor: 15000);
    var info = (await inv.portfolio(cartera))!;
    expect(info.positions.map((p) => p.valueMinor), [30000, 20000], reason: 'A al precio de su búsqueda (100 €)');
    await inv.refresh(await acc(cartera), force: true);
    info = (await inv.portfolio(cartera))!;
    expect(info.cashMinor, 100000 - 30000 - 15000, reason: 'lo que no está en posiciones es efectivo');
    expect(info.positions.map((p) => p.valueMinor), [3 * 11000, 20000], reason: 'A ya vale 110 € (último precio)');
    expect(await balance(cartera), info.valueMinor);
    // Todo lo que llegue se compra de A.
    await inv.setAllocation(info.positions.first.position.id, 100);
    await db.customStatement("UPDATE positions SET units_since = '2026-11-01'"); // como si se hubiera creado antes
    await repo.addTransfer(jarId: jar, fromAccountId: bank.id, toAccountId: cartera, amountMinor: 11000, currency: 'EUR', date: '2026-11-04');
    await inv.refresh(await acc(cartera), force: true);
    info = (await inv.portfolio(cartera))!;
    final pa = info.positions.firstWhere((p) => p.asset.id == a);
    expect(pa.units, closeTo(4, 1e-9), reason: '110 € al precio del 5/11 (110 €) = 1 participación más');
    expect(info.cashMinor, 55000, reason: 'el efectivo no cambia: lo nuevo se ha invertido');
    expect(await balance(cartera), info.valueMinor);
    // Comprar a mano con el efectivo y quitar una posición.
    await inv.buy(cartera, a, 11000, date: '2026-11-05');
    info = (await inv.portfolio(cartera))!;
    expect(info.cashMinor, 44000);
    final before = await balance(cartera);
    await inv.removePosition(info.positions.firstWhere((p) => p.asset.name == 'Acción B').position.id);
    info = (await inv.portfolio(cartera))!;
    expect(info.positions.length, 1);
    expect(info.cashMinor, 44000 + 20000, reason: 'B se vende por lo que vale');
    expect(await balance(cartera), before);
  });

  test('compra sin precio todavía (el fondo lo publica al día siguiente): cuenta por lo que costó, no baja el valor', () async {
    final cartera = await repo.createAccount(jarId: jar, name: 'MyInvestor', group: 'investment', currency: 'EUR', openingMinor: 50000, locale: 'es');
    await db.customStatement("UPDATE transactions SET date = '2026-10-01' WHERE kind = 'opening'");
    final quotes = await src.search('X');
    final a = await inv.addPosition(accountId: cartera, name: '', isinOrSymbol: 'X', units: 2, quote: quotes.firstWhere((q) => q.currency == 'EUR'));
    await inv.refresh(await acc(cartera), force: true);
    var info = (await inv.portfolio(cartera))!;
    final value = info.positions.first.valueMinor, gain = info.positions.first.gainMinor, total = await balance(cartera);
    // El último precio es del 5/11: la compra del 6/11 aún no tiene participaciones.
    await inv.buy(cartera, a, 25100, date: '2026-11-06');
    info = (await inv.portfolio(cartera))!;
    final p = info.positions.first;
    expect(p.units, closeTo(2, 1e-9), reason: 'todavía sin las participaciones nuevas');
    expect(p.pendingMinor, 25100);
    expect(p.valueMinor, value + 25100, reason: 'lo comprado cuenta por lo que costó');
    expect(p.gainMinor, gain, reason: 'la ganancia no baja lo comprado');
    expect(await balance(cartera), total, reason: 'el total de la cartera no cambia al comprar');
    expect(await balance(cartera), info.valueMinor);
  });

  test('invertir ahora: una transferencia desde la cuenta asociada, con sus participaciones; lo que sobra se queda ahí', () async {
    final broker = await repo.createAccount(jarId: jar, name: 'MyInvestor', group: 'available', currency: 'EUR', openingMinor: 50000, locale: 'es');
    await db.customStatement("UPDATE transactions SET date = '2026-10-01' WHERE kind = 'opening'");
    await inv.setupFund(accountId: fund, name: 'S&P500', isinOrSymbol: 'X', units: 10, asOf: '2026-11-01');
    await inv.setMinFraction((await inv.info(fund))!.asset.id, '0.1');
    await inv.refresh(await acc(fund), force: true); // precios descargados, como en la app
    expect((await acc(fund)).cashAccountId, isNull);
    // Sin cuenta asociada: la de la primera inversión se queda como asociada.
    await inv.investNow(fund, fromAccountId: broker, amountMinor: 30000, date: '2026-11-05');
    expect((await acc(fund)).cashAccountId, broker);
    final i = (await inv.info(fund))!;
    expect(i.units, closeTo(12.7, 1e-9), reason: '300 € a 110 €: 2,7 participaciones (297 €)');
    expect(await balance(broker), 50000 - 29700, reason: 'sobran 3 € y se quedan en la cuenta asociada');
    expect(await balance(fund), (12.7 * 11000).round());
    final t = (await repo.watchAccountTxns(fund).first).where((v) => v.txn.kind == 'transfer').toList();
    expect(t.length, 1, reason: 'una transferencia normal, como las de las aportaciones');
    // Otra cuenta no cambia la asociada; quitarla y ponerla de nuevo, sí.
    await inv.investNow(fund, fromAccountId: bank.id, amountMinor: 1000, date: '2026-11-05');
    expect((await acc(fund)).cashAccountId, broker);
    await inv.setCashAccount(fund, null);
    expect((await acc(fund)).cashAccountId, isNull);
    await inv.setCashAccount(fund, fund);
    expect((await acc(fund)).cashAccountId, isNull, reason: 'no puede ser ella misma');
    // No se puede: desde ella misma, desde otra moneda o una cuenta borrada, ni antes de seguir las participaciones.
    final usd = await repo.createAccount(jarId: jar, name: 'USD', group: 'available', currency: 'USD', openingMinor: 0, locale: 'es');
    final gone = await repo.createAccount(jarId: jar, name: 'Borrada', group: 'available', currency: 'EUR', openingMinor: 0, locale: 'es');
    await db.customStatement('UPDATE accounts SET deleted_at = 1 WHERE id = ?', [gone]);
    for (final from in [fund, usd, gone]) {
      await expectLater(inv.investNow(fund, fromAccountId: from, amountMinor: 1000, date: '2026-11-05'), throwsArgumentError);
    }
    await expectLater(inv.investNow(fund, fromAccountId: broker, amountMinor: 1000, date: '2026-11-01'), throwsArgumentError);
  });

  test('cartera indexada con posiciones añadidas a mano: el efectivo se pone con lo que dice el banco (un ajuste)', () async {
    // El saldo apuntado era 7.000,66 € y las posiciones valen 6.835,82 €; el banco dice 11,40 € de efectivo.
    final cartera = await repo.createAccount(jarId: jar, name: 'Indexa', group: 'investment', currency: 'EUR', openingMinor: 700066, locale: 'es');
    await inv.addPosition(accountId: cartera, name: 'Global', isinOrSymbol: '', units: 13.76, price: 453.212);
    await inv.addPosition(accountId: cartera, name: 'Emergentes', isinOrSymbol: '', units: 2.42, price: 247.776);
    var info = (await inv.portfolio(cartera))!;
    final positions = info.positions.fold(0, (t, p) => t + p.valueMinor);
    expect(info.cashMinor, 700066 - positions);
    await repo.adjustBalance(jarId: jar, accountId: cartera, targetMinor: 1140, currentMinor: info.cashMinor, currency: 'EUR');
    await inv.refresh(await acc(cartera), force: true);
    info = (await inv.portfolio(cartera))!;
    expect(info.cashMinor, 1140);
    expect(info.positions.fold(0, (t, p) => t + p.valueMinor), positions, reason: 'las posiciones no cambian');
    expect(await balance(cartera), positions + 1140);
  });

  test('fracción mínima (fondo único desde el bróker): se compran fracciones enteras y el resto sigue en el bróker', () async {
    final broker = await repo.createAccount(jarId: jar, name: 'MyInvestor efectivo', group: 'available', currency: 'EUR', openingMinor: 0, locale: 'es');
    await inv.setupFund(accountId: fund, name: 'S&P500', isinOrSymbol: 'X', units: 10, asOf: '2026-11-01');
    await inv.setMinFraction((await inv.info(fund))!.asset.id, '0.1');
    await repo.addTransfer(jarId: jar, fromAccountId: bank.id, toAccountId: broker, amountMinor: 30000, currency: 'EUR', date: '2026-11-02');
    // El día de compra pasan 300 € al fondo; a 110 € solo caben 2,7 participaciones (297 €).
    await repo.addTransfer(jarId: jar, fromAccountId: broker, toAccountId: fund, amountMinor: 30000, currency: 'EUR', date: '2026-11-05');
    await inv.refresh(await acc(fund), force: true);
    final i = (await inv.info(fund))!;
    expect(i.units, closeTo(12.7, 1e-9));
    expect(await balance(broker), 300, reason: 'sobran 3 € en el efectivo del bróker (y ahí se remuneran)');
    expect(await balance(fund), (12.7 * 11000).round());
    // Repetir no cambia nada.
    await inv.refresh(await acc(fund), force: true);
    expect(await balance(broker), 300);
    expect((await inv.info(fund))!.units, closeTo(12.7, 1e-9));
  });

  test('fracción mínima en una cartera: lo que no llega a otra fracción se queda en el efectivo', () async {
    final cartera = await repo.createAccount(jarId: jar, name: 'MyInvestor', group: 'investment', currency: 'EUR', openingMinor: 0, locale: 'es');
    await db.customStatement("UPDATE transactions SET date = '2026-10-01' WHERE kind = 'opening'");
    final quotes = await src.search('X');
    final a = await inv.addPosition(accountId: cartera, name: '', isinOrSymbol: 'X', units: 0, quote: quotes.firstWhere((q) => q.currency == 'EUR'));
    await inv.setMinFraction(a, '1');
    var info = (await inv.portfolio(cartera))!;
    await inv.setAllocation(info.positions.first.position.id, 100);
    await db.customStatement("UPDATE positions SET units_since = '2026-11-01'");
    await repo.addTransfer(jarId: jar, fromAccountId: bank.id, toAccountId: cartera, amountMinor: 25000, currency: 'EUR', date: '2026-11-05');
    await inv.refresh(await acc(cartera), force: true);
    info = (await inv.portfolio(cartera))!;
    expect(info.positions.first.units, closeTo(2, 1e-9), reason: '250 € a 110 €: 2 acciones enteras (220 €)');
    expect(info.cashMinor, 3000, reason: 'sobran 30 € de efectivo');
    expect(await balance(cartera), info.valueMinor);
    expect(Investments.buyable(info.positions.first.asset, 25000, 110), (2000000, 22000));
    // Una fracción rara no impide comprar (se compra todo, como sin fracción mínima).
    expect(Investments.buyable(info.positions.first.asset.copyWith(minFraction: const Value('Infinity')), 25000, 110).$2, 25000);
    await inv.setMinFraction(a, 'NaN');
    expect((await inv.portfolio(cartera))!.positions.first.asset.minFraction, isNull);
  });

  test('un fondo único pasa a cartera al añadir otra posición, sin perder sus unidades', () async {
    await inv.setupFund(accountId: fund, name: 'S&P500', isinOrSymbol: 'X', units: 10, asOf: '2026-11-01');
    await inv.refresh(await acc(fund), force: true);
    final before = await balance(fund);
    await inv.addPosition(accountId: fund, name: 'Oro', isinOrSymbol: '', units: 1, price: 30, costMinor: 0);
    expect((await acc(fund)).assetId, isNull);
    final info = (await inv.portfolio(fund))!;
    expect(info.positions.length, 2);
    expect(info.positions.first.units, closeTo(10, 1e-9));
    expect(await balance(fund), before + 3000, reason: 'el oro se añade sin coste: suma su valor');
  });

  test('tipos de cambio automáticos: cada 12 h, salvo que se desactiven', () async {
    await repo.createAccount(jarId: jar, name: 'Wise USD', group: 'available', currency: 'USD', locale: 'es');
    expect(await inv.refreshRates(), 1);
    Future<Map<String, double>> rates() async => repo.ratesOf(await (db.select(db.jars)..where((j) => j.id.equals(jar))).getSingle());
    expect((await rates())['USD'], 0.9);
    await repo.setRates(jar, {'USD': 1.1}); // corrección a mano
    expect(await inv.refreshRates(), 0, reason: 'no han pasado 12 h');
    expect((await rates())['USD'], 1.1);
    await repo.setJarSetting(jar, 'autoRates', false);
    expect(await inv.refreshRates(force: true), 0, reason: 'desactivados');
  });

  test('precio manual: manda sobre el automático del mismo día', () async {
    await inv.setupFund(accountId: fund, name: 'S&P500', isinOrSymbol: '', units: 10, price: 95, asOf: '2026-11-01');
    expect(await balance(fund), 95000);
    expect((await inv.info(fund))!.priceManual, isTrue);
    expect(src.lookups, 0, reason: 'con precio manual no se busca nada');
    await inv.setManualPrice(fund, 120, date: '2026-11-20');
    expect(await balance(fund), 120000);
    await inv.refresh(await acc(fund), force: true);
    expect(src.histories, 0, reason: 'sin símbolo no hay descargas');
  });

  test('las aportaciones anteriores a las unidades iniciales no se cuentan dos veces', () async {
    await repo.addTransfer(jarId: jar, fromAccountId: bank.id, toAccountId: fund, amountMinor: 10000, currency: 'EUR', date: '2026-10-15');
    await inv.setupFund(accountId: fund, name: 'S&P500', isinOrSymbol: 'X', units: 10, asOf: '2026-11-01');
    await inv.refresh(await acc(fund), force: true);
    expect((await inv.info(fund))!.units, 10, reason: 'la de octubre ya está dentro de las 10 iniciales');
  });

  test('precio con un día de retraso (valor liquidativo): no se valora antes de las unidades iniciales', () async {
    // Se configura el 2/11 con el precio del 1/11 (100 €).
    await inv.setupFund(accountId: fund, name: 'S&P500', isinOrSymbol: 'X', units: 10, asOf: '2026-11-02');
    await db.customStatement("UPDATE assets SET last_fetch = NULL");
    await db.customStatement("DELETE FROM prices WHERE date > '2026-11-01'");
    await inv.refresh(await acc(fund)); // vuelve a bajar precios, el último ya es el 5/11
    final series = await (db.select(db.txns)..where((t) => t.kind.equals('revaluation') & t.deletedAt.isNull())).get();
    expect(series.every((t) => t.date.compareTo('2026-11-02') >= 0), isTrue);
    expect(await balance(fund), 10 * 11000);
  });

  test('cotiza en otra moneda: el precio se convierte a la de la cuenta', () async {
    final quotes = await src.search('X');
    final london = quotes.firstWhere((q) => q.currency == 'GBP');
    await inv.setupFund(accountId: fund, name: 'S&P500', isinOrSymbol: 'X', units: 10, quote: london, asOf: '2026-11-01');
    expect(await balance(fund), (10 * 85 * 1.2 * 100).round(), reason: '85 £ × 1,2 = 102 € por participación');
  });

  test('cuenta nueva sin nada apuntado: lo aportado es lo que vale al dar de alta (no todo «ganancia»)', () async {
    final empty = await repo.createAccount(jarId: jar, name: 'BTC', group: 'crypto', currency: 'EUR', locale: 'es');
    await inv.setupFund(accountId: empty, name: 'Bitcoin', isinOrSymbol: '', units: 0.002231, price: 47404, asOf: '2026-12-01');
    final i = (await inv.info(empty))!;
    expect(i.valueMinor, (0.002231 * 47404 * 100).round());
    expect(i.investedMinor, i.valueMinor);
    expect(i.gainMinor, 0);
    // Y si se indica lo aportado, manda eso.
    final other = await repo.createAccount(jarId: jar, name: 'ETF', group: 'investment', currency: 'EUR', locale: 'es');
    await inv.setupFund(accountId: other, name: 'ETF', isinOrSymbol: '', units: 4, price: 45, investedMinor: 15000, asOf: '2026-12-01');
    expect((await inv.info(other))!.investedMinor, 15000);
    expect((await inv.info(other))!.gainMinor, 18000 - 15000);
  });

  test('dejar de seguir deshace las valoraciones: el saldo vuelve al de antes', () async {
    await inv.setupFund(accountId: fund, name: 'S&P500', isinOrSymbol: 'X', units: 150, price: 100, asOf: '2026-11-01');
    expect(await balance(fund), 1500000);
    await inv.removeFund(fund);
    expect(await balance(fund), 90000, reason: 'el saldo inicial de 900 € de antes');
    expect((await acc(fund)).assetId, isNull);
    final revals = await (db.select(db.txns)..where((t) => t.kind.equals('revaluation') & t.deletedAt.isNull())).get();
    expect(revals, isEmpty);
    expect(await inv.info(fund), isNull);
  });

  test('un ingreso de intereses en la cuenta del fondo suma participaciones', () async {
    await inv.setupFund(accountId: fund, name: 'S&P500', isinOrSymbol: 'X', units: 10, asOf: '2026-11-01');
    final interest = await (db.select(db.categories)..where((c) => c.kind.equals('income') & c.parentId.isNull())).get();
    await repo.addIncomeExpense(jarId: jar, kind: 'income', accountId: fund, currency: 'EUR', split: [(interest.first.id, 1100)], date: '2026-11-05');
    await inv.refresh(await acc(fund), force: true);
    expect((await inv.info(fund))!.units, closeTo(10.1, 1e-9), reason: '11 € al precio del 5/11 (110 €) = 0,1 participaciones');
  });

  test('reparación: las valoraciones que dejó la 0.6 al dejar de seguir se quitan', () async {
    await inv.setupFund(accountId: fund, name: 'S&P500', isinOrSymbol: 'X', units: 150, price: 100, asOf: '2026-11-01');
    // Como hacía la 0.6: solo se desvinculaba la cuenta.
    await (db.update(db.accounts)..where((a) => a.id.equals(fund))).write(const AccountsCompanion(assetId: Value(null), unitsSince: Value(null)));
    expect(await balance(fund), 1500000);
    expect(await inv.cleanupOrphans(), 1);
    expect(await balance(fund), 90000);
    expect(await inv.cleanupOrphans(), 0);
  });

  test('deslizar en Saldo: hay precios que seguir, se fuerzan y se cuentan los que fallan sin parar en el primero', () async {
    expect(await inv.hasTrackedPrices(), isFalse, reason: 'sin fondos configurados no hay nada que descargar');
    await inv.setupFund(accountId: fund, name: 'S&P500', isinOrSymbol: 'IE00BYX5MX67', units: 10, asOf: '2026-11-01');
    expect(await inv.hasTrackedPrices(), isTrue);
    final before = src.histories;
    expect(await inv.refreshAllCounting(force: true), 0);
    expect(src.histories, greaterThan(before), reason: 'forzado: descarga aunque no hayan pasado 12 h');
    // Otro fondo cuya fuente falla: se cuenta y el resto sigue.
    final other = await repo.createAccount(jarId: jar, name: 'Otro', group: 'investment', currency: 'EUR', openingMinor: 1000, locale: 'es');
    await inv.setupFund(accountId: other, name: 'Otro', isinOrSymbol: 'IE00BYX5MX67', units: 1, asOf: '2026-11-01');
    final broken = Investments(repo, source: _BrokenSource());
    expect(await broken.refreshAllCounting(force: true), 2);
    // Con el precio puesto a mano (sin descarga automática) no cuenta como seguido.
    await db.customStatement('UPDATE assets SET auto_price = 0');
    expect(await inv.hasTrackedPrices(), isFalse);
  });
}

/// Una fuente sin red: todo falla.
class _BrokenSource implements PriceSource {
  @override
  Future<List<PriceQuote>> search(String q, {String? currency, bool crypto = false}) => throw Exception('sin red');
  @override
  Future<List<(DateTime, double)>> fxHistory(String from, String to, DateTime start) => throw Exception('sin red');
  @override
  Future<List<(DateTime, double)>> history(String symbol, DateTime from) => throw Exception('sin red');
}
