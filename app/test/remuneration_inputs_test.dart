import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tupucash/core/ids.dart';
import 'package:tupucash/data/db.dart';
import 'package:tupucash/data/remuneration_inputs.dart';
import 'package:tupucash/data/reports.dart';
import 'package:tupucash/data/repository.dart';
import 'package:tupucash_core/tupucash_core.dart';

void main() {
  late AppDatabase db;
  late Repository repo;
  late String jarId;
  setUp(() async {
    db = AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
    repo = Repository(db);
    jarId = await repo.ensureDefaultJar('es');
  });
  tearDown(() => db.close());

  Future<void> rule(String accountId, String rate, {String validFrom = '2020-01-01', String pooled = '', int? cap, String wh = '19'}) async {
    final now = nowMs();
    await db.into(db.interestRules).insert(InterestRulesCompanion.insert(
        id: newId(), createdAt: now, updatedAt: now, jarId: jarId, accountId: accountId, validFrom: validFrom, rate: rate,
        withholdingPct: Value(wh), capMinor: Value(cap), pooledAccountIds: Value(pooled.isEmpty ? null : pooled)));
  }

  test('cuentas remuneradas: saldo de hoy, límite, retención, remuneración compartida y cambio de tipo con fecha', () async {
    final x = await repo.createAccount(jarId: jarId, name: 'X', group: 'available', currency: 'EUR', locale: 'es', openingMinor: 600000);
    final y = await repo.createAccount(jarId: jarId, name: 'Y', group: 'available', currency: 'EUR', locale: 'es', openingMinor: 100000);
    final y2 = await repo.createAccount(jarId: jarId, name: 'Y bis', group: 'available', currency: 'EUR', locale: 'es', openingMinor: 50000);
    await rule(x, '4,5');
    await rule(y, '11', pooled: y2, cap: 300000);
    await rule(y, '2', validFrom: '2027-07-01'); // la promoción acaba
    final start = DateTime(2027, 1, 1);
    final inp = await loadRemunerationInputs(db, jarId,
        balances: {x: 600000, y: 100000, y2: 50000}, base: 'EUR', rates: const {}, start: start, today: DateTime(2026, 12, 10));
    expect(inp.accounts.length, 2);
    final sy = inp.accounts.firstWhere((a) => a.id == y);
    expect(sy.name, 'Y + Y bis');
    expect(sy.balance, 1500);
    expect(sy.cap, 3000);
    expect(sy.ratePct, 11);
    expect(sy.withholdingPct, 19);
    expect(sy.changeMonth, 7); // julio de 2027 es el mes 7 empezando en enero
    expect(sy.changeRatePct, 2);
    expect(inp.simIdOf[y2], y, reason: 'lo de «Y bis» va a la remuneración de Y');
    final sx = inp.accounts.firstWhere((a) => a.id == x);
    expect(sx.ratePct, 4.5);
    expect(sx.balance, 6000);
    // La que más paga, primero.
    expect(inp.accounts.first.id, y);
  });

  test('un cambio de tipo en lo que queda de mes rige desde el primer mes; una cuenta con solo tipo futuro también sale', () async {
    final x = await repo.createAccount(jarId: jarId, name: 'X', group: 'available', currency: 'EUR', locale: 'es', openingMinor: 100000);
    final n = await repo.createAccount(jarId: jarId, name: 'Nueva', group: 'available', currency: 'EUR', locale: 'es', openingMinor: 50000);
    await rule(x, '3');
    await rule(x, '1', validFrom: '2026-12-20'); // hoy es el 10: aún no rige, y la simulación empieza en enero
    await rule(n, '4', validFrom: '2027-03-15'); // la promoción de la cuenta nueva empieza en marzo
    final inp = await loadRemunerationInputs(db, jarId,
        balances: {x: 100000, n: 50000}, base: 'EUR', rates: const {}, start: DateTime(2027, 1, 1), today: DateTime(2026, 12, 10));
    final sx = inp.accounts.firstWhere((a) => a.id == x);
    expect(sx.changeMonth, 1);
    expect(sx.ratePctAt(1), 1);
    final sn = inp.accounts.firstWhere((a) => a.id == n);
    expect(sn.ratePctAt(1), 0);
    expect(sn.ratePctAt(3), 4);
    expect(sn.balance, 500);
  });

  test('programados: de fuera, entre cuentas y hacia fuera, mes a mes', () async {
    final x = await repo.createAccount(jarId: jarId, name: 'X', group: 'available', currency: 'EUR', locale: 'es');
    final z = await repo.createAccount(jarId: jarId, name: 'Z', group: 'available', currency: 'EUR', locale: 'es');
    final bank = (await (db.select(db.accounts)..where((a) => a.name.equals('Banco'))).getSingle()).id;
    await rule(x, '4');
    await rule(z, '2');
    final cats = await db.select(db.categories).get();
    final inc = cats.firstWhere((c) => c.kind == 'income').id, exp = cats.firstWhere((c) => c.kind == 'expense').id;
    // Nómina a X cada mes; 50 € de Banco (no remunerada) a Z; 20 € de gasto desde Z cada trimestre; algo sin nada que ver.
    await repo.createSchedule(jarId: jarId, kind: 'income', accountId: x, categoryId: inc, amountMinor: 10000, startDate: '2026-06-05');
    await repo.createSchedule(jarId: jarId, kind: 'transfer', accountId: bank, toAccountId: z, amountMinor: 5000, startDate: '2026-11-28');
    await repo.createSchedule(jarId: jarId, kind: 'expense', accountId: z, categoryId: exp, amountMinor: 2000, interval: 3, startDate: '2027-02-15');
    await repo.createSchedule(jarId: jarId, kind: 'expense', accountId: bank, categoryId: exp, amountMinor: 999, startDate: '2026-01-01');
    final start = DateTime(2027, 1, 1);
    final inp = await loadRemunerationInputs(db, jarId, balances: const {}, base: 'EUR', rates: const {}, start: start);
    expect(inp.schedules.length, 3, reason: 'el gasto de Banco no toca estas cuentas');
    final ev = scheduledEvents(inp, start: start, months: 6, base: 'EUR', rates: const {});
    final toX = ev.where((e) => e.toId == x && e.fromId == null);
    expect(toX.map((e) => e.month), [1, 2, 3, 4, 5, 6]);
    expect(toX.first.amount, 100);
    final toZ = ev.where((e) => e.toId == z);
    expect(toZ.length, 6);
    expect(toZ.first.fromId, isNull, reason: 'Banco no está en la simulación: cuenta como dinero de fuera');
    final outZ = ev.where((e) => e.fromId == z && e.toId == null);
    expect(outZ.map((e) => e.month), [2, 5]);
  });

  test('informe de inflación: lo metido, lo que vale y lo que haría falta', () async {
    final a = await repo.createAccount(jarId: jarId, name: 'Ahorro', group: 'available', currency: 'EUR', locale: 'es');
    final bank = (await (db.select(db.accounts)..where((x) => x.name.equals('Banco'))).getSingle()).id;
    // 1.000 € en enero de 2024 y otros 1.000 en enero de 2025; 50 € de intereses (no son «metido»).
    await repo.addTransfer(jarId: jarId, fromAccountId: bank, toAccountId: a, amountMinor: 100000, currency: 'EUR', date: '2024-01-10');
    await repo.addTransfer(jarId: jarId, fromAccountId: bank, toAccountId: a, amountMinor: 100000, currency: 'EUR', date: '2025-01-10');
    final now = nowMs();
    final t = newId();
    await db.into(db.txns).insert(TxnsCompanion.insert(id: t, createdAt: now, updatedAt: now, jarId: jarId, date: '2025-06-30', kind: 'yield'));
    await db.into(db.txnLines).insert(TxnLinesCompanion.insert(
        id: newId(), createdAt: now, updatedAt: now, jarId: jarId, transactionId: t, accountId: Value(a), amountMinor: 5000, baseMinor: 5000));
    // IPC: 100 en enero de 2024, 103 en diciembre de 2024 y enero de 2025, 106,09 en diciembre de 2025.
    final series = InflationSeries([('2024-01', 100), ('2024-12', 103), ('2025-01', 103), ('2025-12', 106.09)]);
    final ys = await ReportsRepo(repo).inflationYears(jarId, {a}, series, 2, today: DateTime(2025, 12, 31));
    expect(ys.map((y) => y.year), [2024, 2025]);
    expect(ys[0].put, 100000);
    expect(ys[0].value, 100000);
    expect(ys[0].need, 103000); // 1.000 € de enero, con un 3 % de IPC hasta diciembre
    expect(ys[1].put, 200000);
    expect(ys[1].value, 205000);
    expect(ys[1].need, (100000 * 1.0609 + 100000 * 106.09 / 103).round());
    expect(ys[1].realGain, lessThan(0), reason: '50 € de intereses no compensan la inflación');
    // Intereses apuntados a mano como ingreso en una categoría de intereses: tampoco son «metido».
    final cat = await repo.createCategory(jarId: jarId, kind: 'income', name: 'Intereses banco');
    await repo.addIncomeExpense(jarId: jarId, kind: 'income', accountId: a, currency: 'EUR', split: [(cat, 3000)], date: '2025-07-01');
    final withManual = await ReportsRepo(repo).inflationYears(jarId, {a}, series, 2, today: DateTime(2025, 12, 31));
    expect(withManual.last.put, 200000);
    expect(withManual.last.value, 208000);
    // Lo que va entre cuentas del mismo grupo no es «metido».
    final both = await ReportsRepo(repo).inflationYears(jarId, {a, bank}, series, 2, today: DateTime(2025, 12, 31));
    expect(both.last.put, 0);
  });

  test('informe de inflación: una cuenta en dólares vale con el cambio de hoy', () async {
    final usd = await repo.createAccount(jarId: jarId, name: 'USD', group: 'available', currency: 'USD', locale: 'es');
    final bank = (await (db.select(db.accounts)..where((x) => x.name.equals('Banco'))).getSingle()).id;
    // Se metieron 950 € (1.000 $ a 0,95); hoy el dólar vale 0,85 €.
    await repo.addTransfer(jarId: jarId, fromAccountId: bank, toAccountId: usd, amountMinor: 95000, toAmountMinor: 100000,
        currency: 'EUR', toCurrency: 'USD', date: '2025-01-10');
    final series = InflationSeries([('2025-01', 100), ('2025-12', 100)]);
    final ys = await ReportsRepo(repo).inflationYears(jarId, {usd}, series, 0, base: 'EUR', rates: const {'USD': 1 / 0.85}, today: DateTime(2025, 12, 31));
    expect(ys.single.put, 95000);
    expect(ys.single.value, 85000);
  });
}
