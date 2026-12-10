import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tupucash/data/db.dart';
import 'package:tupucash/data/debts.dart';
import 'package:tupucash/data/repository.dart';
import 'package:tupucash/state/providers.dart' show pickDefaultAccount;

void main() {
  late AppDatabase db;
  late Repository repo;
  late Debts debts;
  late String jar;
  late Account bank;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    repo = Repository(db);
    debts = Debts(repo);
    jar = await repo.ensureDefaultJar('es');
    bank = await (db.select(db.accounts)..where((a) => a.name.equals('Banco'))).getSingle();
  });
  tearDown(() => db.close());

  Future<List<AccountBalance>> balances() => repo.watchAccounts(jar).first;
  Future<int> bal(String id) async => (await balances()).firstWhere((b) => b.account.id == id).balanceMinor;
  Future<int> netWorth() async => (await balances()).fold<int>(0, (a, b) => a + b.balanceMinor);

  /// Las deudas de una persona en un sentido (la más reciente al final).
  Future<List<Account>> debtsOf(String contact, {required bool receivable}) => (db.select(db.accounts)
        ..where((a) => a.counterpartyId.equals(contact) & a.subtype.equals(receivable ? 'receivable' : 'payable'))
        ..orderBy([(a) => OrderingTerm.asc(a.createdAt)]))
      .get();

  test('prestar no cambia el patrimonio; devoluciones parciales; neto por persona', () async {
    final before = await netWorth();
    final juan = await debts.contactNamed(jar, 'Juan');
    expect(await debts.contactNamed(jar, ' juan '), juan, reason: 'la misma persona aunque cambie la forma de escribirla');
    await debts.lend(
        jarId: jar, contactId: juan, accountId: bank.id, amountMinor: 20000, date: '2026-11-03', locale: 'es', dueDate: '2026-12-31', concept: 'Cena');
    expect(await netWorth(), before, reason: 'prestar no es un gasto');
    expect(await bal(bank.id), -20000);
    final r = (await debtsOf(juan, receivable: true)).single;
    expect((r.name, r.group, r.subtype, r.dueDate), ('Cena', 'asset', 'receivable', '2026-12-31'));
    expect(await bal(r.id), 20000);

    // Juan también me presta 50 € (cuenta aparte) y me devuelve 80 €.
    await debts.borrow(jarId: jar, contactId: juan, accountId: bank.id, amountMinor: 5000, date: '2026-11-10', locale: 'es');
    await debts.repay(debt: r, accountId: bank.id, amountMinor: 8000, date: '2026-11-20');
    expect(await netWorth(), before);
    final contacts = await debts.watchContacts(jar).first;
    final d = summarizeDebts(contacts, await balances()).single;
    expect((d.owedToMe, d.iOwe, d.net), (12000, 5000, 7000), reason: 'me debe 120, le debo 50: neto 70 a mi favor');
    expect(d.dueDate, '2026-12-31');
    expect(await debts.outstandingSince(r.id), '2026-11-03');
  });

  test('saldada y vuelta a prestar: «desde» cuenta solo lo nuevo', () async {
    final ana = await debts.contactNamed(jar, 'Ana');
    await debts.lend(jarId: jar, contactId: ana, accountId: bank.id, amountMinor: 1000, date: '2026-10-01', locale: 'es');
    final r = (await debtsOf(ana, receivable: true)).single;
    await debts.repay(debt: r, accountId: bank.id, amountMinor: 1000, date: '2026-10-05');
    expect(await debts.outstandingSince(r.id), isNull);
    // «Prestar más» a la misma deuda.
    await debts.lend(jarId: jar, contactId: ana, accountId: bank.id, amountMinor: 3000, date: '2026-11-15', locale: 'es', intoDebtId: r.id);
    expect(await debtsOf(ana, receivable: true), hasLength(1));
    expect(await debts.outstandingSince(r.id), '2026-11-15');
    expect(await debts.lentFrom(r.id), {bank.id: 4000});
  });

  test('condonar: lo que me debían es un gasto y lo que debía yo, un ingreso', () async {
    final luis = await debts.contactNamed(jar, 'Luis');
    await debts.lend(jarId: jar, contactId: luis, accountId: bank.id, amountMinor: 3000, date: '2026-11-01', locale: 'es');
    await debts.borrow(jarId: jar, contactId: luis, accountId: bank.id, amountMinor: 1000, date: '2026-11-01', locale: 'es');
    final r = (await debtsOf(luis, receivable: true)).single;
    final p = (await debtsOf(luis, receivable: false)).single;
    final before = await netWorth();
    await debts.forgive(debt: r, date: '2026-12-01', locale: 'es');
    await debts.forgive(debt: p, date: '2026-12-01', locale: 'es');
    expect(await bal(r.id), 0);
    expect(await bal(p.id), 0);
    expect(await netWorth(), before - 3000 + 1000);
    final kinds = (await (db.select(db.txns)..where((t) => t.date.equals('2026-12-01'))).get()).map((t) => t.kind).toSet();
    expect(kinds, {'expense', 'income'});
    final cats = await (db.select(db.categories)..where((c) => c.name.equals('Deudas perdonadas'))).get();
    expect(cats.map((c) => c.kind).toSet(), {'expense', 'income'});
    // Renombrar a la persona no toca el concepto de sus deudas.
    await debts.renameContact(luis, 'Luis M.', 'es');
    expect((await debts.watchContacts(jar).first).map((c) => c.name), contains('Luis M.'));
    expect((await debtsOf(luis, receivable: true)).single.name, 'Préstamo');
  });

  test('me devuelven de más: ahora lo debo yo (resumen, devolver y condonar van al revés)', () async {
    final miki = await debts.contactNamed(jar, 'Miki');
    await debts.lend(jarId: jar, contactId: miki, accountId: bank.id, amountMinor: 2294, date: '2026-12-07', locale: 'es', concept: 'Khambra qahwa');
    final r = (await debtsOf(miki, receivable: true)).single;
    await debts.repay(debt: r, accountId: bank.id, amountMinor: 2300, date: '2026-12-08');
    expect(await bal(r.id), -6, reason: 'me devolvió 6 céntimos de más');
    var d = summarizeDebts(await debts.watchContacts(jar).first, await balances()).single;
    expect((d.owedToMe, d.iOwe, d.net), (0, 6, -6), reason: '«Debes 0,06», no «Te deben −0,06»');
    expect(Debts.owedToMe(r, -6), isFalse);
    // Devolver ahora es devolverle yo: sale de mi cuenta y la deuda queda a cero.
    final before = await bal(bank.id);
    await debts.repay(debt: r, accountId: bank.id, amountMinor: 6, date: '2026-12-09');
    expect(await bal(r.id), 0);
    expect(await bal(bank.id), before - 6);
    // Otra vez de más, y esta vez me lo quedo («Condonar el resto»): es un ingreso y la deuda queda a cero (no a 0,12).
    await repo.addTransfer(jarId: jar, fromAccountId: r.id, toAccountId: bank.id, amountMinor: 6, currency: 'EUR', date: '2026-12-10');
    expect(await bal(r.id), -6);
    final worth = await netWorth();
    await debts.forgive(debt: r, date: '2026-12-10', locale: 'es');
    expect(await bal(r.id), 0);
    expect(await netWorth(), worth + 6, reason: 'quedarme con lo que sobra es un ingreso');
    final t = (await (db.select(db.txns)..where((t) => t.date.equals('2026-12-10') & t.kind.isIn(['income', 'expense']))).get()).single;
    expect(t.kind, 'income');
    d = summarizeDebts(await debts.watchContacts(jar).first, await balances()).single;
    expect(d.settled, isTrue);
  });

  test('varias deudas con la misma persona: cada una aparte y el total es la suma (y se compensan)', () async {
    final miki = await debts.contactNamed(jar, 'Miki');
    await debts.lend(jarId: jar, contactId: miki, accountId: bank.id, amountMinor: 3000, date: '2026-12-01', locale: 'es', concept: 'Restaurante');
    await debts.lend(
        jarId: jar, contactId: miki, accountId: bank.id, amountMinor: 2500, date: '2026-12-02', locale: 'es', concept: 'Pantalón Zara', dueDate: '2027-01-08');
    var d = summarizeDebts(await debts.watchContacts(jar).first, await balances()).single;
    expect(d.open.map((b) => b.account.name), ['Pantalón Zara', 'Restaurante'], reason: 'cada una aparte; primero la que vence');
    expect((d.owedToMe, d.net, d.dueDate), (5500, 5500, '2027-01-08'));

    // Le debo 20 (una deuda mía) y me debe 10 → le debo 10 en total.
    final otro = await debts.contactNamed(jar, 'Otro');
    await debts.borrow(jarId: jar, contactId: otro, accountId: bank.id, amountMinor: 2000, date: '2026-12-03', locale: 'es', concept: 'Gasolina');
    await debts.lend(jarId: jar, contactId: otro, accountId: bank.id, amountMinor: 1000, date: '2026-12-04', locale: 'es', concept: 'Café');
    d = summarizeDebts(await debts.watchContacts(jar).first, await balances()).firstWhere((x) => x.contact.id == otro);
    expect((d.owedToMe, d.iOwe, d.net), (1000, 2000, -1000));

    // Devolver una no toca la otra.
    final rest = d.open.firstWhere((b) => b.account.name == 'Café');
    await debts.repay(debt: rest.account, accountId: bank.id, amountMinor: 1000, date: '2026-12-05');
    d = summarizeDebts(await debts.watchContacts(jar).first, await balances()).firstWhere((x) => x.contact.id == otro);
    expect(d.open.map((b) => b.account.name), ['Gasolina']);
    expect(d.closed.map((b) => b.account.name), ['Café']);
  });

  test('las deudas de antes («Por cobrar: Juan») pasan a llamarse por su concepto', () async {
    final juan = await debts.contactNamed(jar, 'Juan');
    final r = await debts.newDebtAccount(jar, juan, receivable: true, locale: 'es');
    await (db.update(db.accounts)..where((a) => a.id.equals(r.id))).write(const AccountsCompanion(name: Value('Por cobrar: Juan')));
    await repo.addTransfer(jarId: jar, fromAccountId: bank.id, toAccountId: r.id, amountMinor: 2294, currency: 'EUR', date: '2026-12-07', note: 'Khambra qahwa');
    final p = await debts.newDebtAccount(jar, juan, receivable: false, locale: 'es');
    await (db.update(db.accounts)..where((a) => a.id.equals(p.id))).write(const AccountsCompanion(name: Value('Por pagar: Juan')));
    expect(await debts.migrateLegacyNames('es'), 2);
    expect((await debtsOf(juan, receivable: true)).single.name, 'Khambra qahwa');
    expect((await debtsOf(juan, receivable: false)).single.name, 'Deuda', reason: 'sin notas: el nombre por defecto');
    expect(await debts.migrateLegacyNames('es'), 0, reason: 'solo una vez');
  });

  test('la devolución propone la cuenta de la que salió la deuda (o a la que llegó)', () async {
    final cash = await (db.select(db.accounts)..where((a) => a.name.equals('Efectivo'))).getSingle();
    final miki = await debts.contactNamed(jar, 'Miki');
    await debts.lend(jarId: jar, contactId: miki, accountId: bank.id, amountMinor: 2294, date: '2026-12-07', locale: 'es', concept: 'Café');
    await debts.borrow(jarId: jar, contactId: miki, accountId: cash.id, amountMinor: 500, date: '2026-12-07', locale: 'es');
    final lent = (await debtsOf(miki, receivable: true)).single;
    final owed = (await debtsOf(miki, receivable: false)).single;
    expect(await debts.originAccount(lent), bank.id);
    expect(await debts.originAccount(owed), cash.id);
    // Una devolución no cambia de dónde salió.
    await debts.repay(debt: lent, accountId: cash.id, amountMinor: 1000, date: '2026-12-08');
    expect(await debts.originAccount(lent), bank.id);
  });

  test('cuenta predeterminada: la elegida; si no, la primera cuenta corriente (no el efectivo)', () async {
    final accs = [for (final b in await balances()) b.account];
    final cash = accs.firstWhere((a) => a.name == 'Efectivo');
    expect(pickDefaultAccount(accs, null), bank.id, reason: 'Banco antes que Efectivo');
    expect(pickDefaultAccount(accs, cash.id), cash.id);
    expect(pickDefaultAccount(accs, 'ya-no-existe'), bank.id);
    // Las deudas nunca son la predeterminada.
    final p = await debts.contactNamed(jar, 'P');
    await debts.lend(jarId: jar, contactId: p, accountId: bank.id, amountMinor: 100, date: '2026-12-07', locale: 'es');
    final withDebt = [for (final b in await balances()) b.account];
    final debt = withDebt.firstWhere((a) => Debts.isDebt(a));
    expect(pickDefaultAccount(withDebt, debt.id), bank.id);
    expect(pickDefaultAccount([cash], null), cash.id, reason: 'solo efectivo: el efectivo');
  });
}
