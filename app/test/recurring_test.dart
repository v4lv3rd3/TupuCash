import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tupucash/core/ids.dart';
import 'package:tupucash/data/db.dart';
import 'package:tupucash/data/recurring.dart';
import 'package:tupucash/data/repository.dart';

void main() {
  group('fechas', () {
    test('mensual respeta el fin de mes', () {
      expect(occurrences(start: '2026-01-31', freq: 'month', interval: 1, until: '2026-04-30'),
          ['2026-01-31', '2026-02-28', '2026-03-31', '2026-04-30']);
    });
    test('semanal, cada 2, con fin y después de una fecha', () {
      expect(occurrences(start: '2026-12-07', freq: 'week', interval: 2, afterExclusive: '2026-12-07', until: '2027-02-01', end: '2027-01-10'),
          ['2026-12-21', '2027-01-04']);
    });
    test('días de pago semanales en lunes', () {
      expect(payDates(frequency: 'weekly', payDay: 1, after: '2026-11-30', until: '2026-12-21'), ['2026-12-07', '2026-12-14', '2026-12-21']);
    });
    test('día de pago 31 en meses cortos', () {
      expect(payDates(frequency: 'monthly', payDay: 31, after: '2027-01-31', until: '2027-03-31'), ['2027-02-28', '2027-03-31']);
    });
  });

  late AppDatabase db;
  late Repository repo;
  late String jar;
  late Account bank;
  late Category gym;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    repo = Repository(db);
    jar = await repo.ensureDefaultJar('es');
    bank = await (db.select(db.accounts)..where((a) => a.name.equals('Banco'))).getSingle();
    gym = await (db.select(db.categories)..where((c) => c.name.equals('Gimnasio'))).getSingle();
  });
  tearDown(() => db.close());

  Future<List<Txn>> txns() => (db.select(db.txns)..where((t) => t.deletedAt.isNull() & t.kind.equals('opening').not())
        ..orderBy([(t) => OrderingTerm.asc(t.date)]))
      .get();

  test('programado mensual: pasadas pagadas, futuras planificadas, sin duplicar', () async {
    final today = DateTime.now();
    final start = dateKey(DateTime(today.year, today.month - 2, 1));
    await repo.createSchedule(jarId: jar, kind: 'expense', accountId: bank.id, categoryId: gym.id, amountMinor: 4500, startDate: start);
    await repo.recurring.runAll(); // otra vez: no duplica
    final all = await txns();
    final past = all.where((t) => t.date.compareTo(dateKey(today)) <= 0);
    expect(past.length, 3);
    expect(past.every((t) => t.status == 'paid'), isTrue);
    expect(all.where((t) => t.date.compareTo(dateKey(today)) > 0).every((t) => t.status == 'planned'), isTrue);
    expect(all.length, lessThanOrEqualTo(6), reason: 'horizonte de 60 días');
    final bal = (await repo.watchAccounts(jar).first).firstWhere((b) => b.account.id == bank.id).balanceMinor;
    expect(bal, -3 * 4500);
  });

  test('programado manual: queda pendiente y se puede marcar pagado', () async {
    final yesterday = dateKey(DateTime.now().subtract(const Duration(days: 1)));
    await repo.createSchedule(jarId: jar, kind: 'expense', accountId: bank.id, categoryId: gym.id, amountMinor: 3000,
        startDate: yesterday, autoPost: false);
    final pending = await repo.watchPending(jar).first;
    expect(pending.length, 1);
    await repo.markPaid(pending.first.txn.id);
    expect(await repo.watchPending(jar).first, isEmpty);
  });

  test('borrar un programado quita solo las futuras sin pagar', () async {
    final today = DateTime.now();
    final id = await repo.createSchedule(jarId: jar, kind: 'expense', accountId: bank.id, categoryId: gym.id, amountMinor: 1000,
        startDate: dateKey(DateTime(today.year, today.month - 1, today.day)));
    await repo.deleteSchedule(id);
    final all = await txns();
    expect(all.every((t) => t.date.compareTo(dateKey(today)) <= 0), isTrue);
    expect(all.length, 2);
  });

  test('importe del programado cambiado: las futuras se regeneran con el nuevo', () async {
    final today = DateTime.now();
    final id = await repo.createSchedule(jarId: jar, kind: 'expense', accountId: bank.id, categoryId: gym.id, amountMinor: 1000,
        startDate: dateKey(DateTime(today.year, today.month - 1, today.day)));
    await repo.updateSchedule(id, amountMinor: 2000);
    final views = await repo.watchTxns(jar, '2000-01-01', '2100-01-01').first;
    final future = views.where((v) => v.txn.date.compareTo(dateKey(today)) > 0);
    expect(future, isNotEmpty);
    expect(future.every((v) => v.displayMinor == -2000), isTrue);
    expect(views.where((v) => v.txn.date.compareTo(dateKey(today)) <= 0).every((v) => v.displayMinor == -1000), isTrue);
  });

  group('intereses', () {
    Future<Account> wallet(int openingMinor, {String date = '2026-11-01'}) async {
      final id = await repo.createAccount(jarId: jar, name: 'Wirex', group: 'crypto', currency: 'EUR', locale: 'es');
      await repo.adjustOpening(jarId: jar, accountId: id, diff: openingMinor, currency: 'EUR');
      await db.customStatement("UPDATE transactions SET date = '$date' WHERE kind = 'opening'");
      return (db.select(db.accounts)..where((a) => a.id.equals(id))).getSingle();
    }

    Future<void> rule(Account a, {required String rate, String type = 'period', String freq = 'weekly', int day = 1,
        bool compound = true, String basis = 'end', String wh = '0', String lastPaid = '2026-11-30', bool auto = false}) async {
      final now = nowMs();
      await db.into(db.interestRules).insert(InterestRulesCompanion.insert(
          id: newId(), createdAt: now, updatedAt: now, jarId: jar, accountId: a.id, validFrom: lastPaid, rate: rate,
          rateType: Value(type), frequency: Value(freq), payDay: Value(day), compound: Value(compound), basis: Value(basis),
          withholdingPct: Value(wh), lastPaid: Value(lastPaid), autoConfirm: Value(auto)));
    }

    Future<List<Txn>> yields() => (db.select(db.txns)..where((t) => t.kind.equals('yield'))..orderBy([(t) => OrderingTerm.asc(t.date)])).get();

    test('promoción: el tipo de después no cuenta hasta su fecha, y luego cada periodo con el suyo', () async {
      final a = await wallet(100000);
      final now = nowMs();
      Future<void> r(String from, String rate, {String? lastPaid}) => db.into(db.interestRules).insert(InterestRulesCompanion.insert(
          id: newId(), createdAt: now, updatedAt: now, jarId: jar, accountId: a.id, validFrom: from, rate: rate,
          rateType: const Value('period'), frequency: const Value('weekly'), payDay: const Value(1), compound: const Value(false),
          basis: const Value('end'), lastPaid: Value(lastPaid), autoConfirm: const Value(true)));
      await r('2026-11-30', '1', lastPaid: '2026-11-30'); // 1 % a la semana…
      await r('2026-12-10', '0.5'); // …hasta el 10 de diciembre; luego 0,5 %
      // Antes del cambio: la de hoy es la del 1 %, no la futura.
      expect(Repository.currentRules(await db.select(db.interestRules).get(), today: '2026-12-07')[a.id]!.rate, '1');
      await Recurring(db).accrueInterest(today: '2026-12-07');
      var ys = await yields();
      expect(ys.length, 1);
      Future<int> amount(Txn t) async =>
          (await (db.select(db.txnLines)..where((l) => l.transactionId.equals(t.id) & l.accountId.isNotNull())).getSingle()).amountMinor;
      expect(await amount(ys.single), 1000, reason: 'el 1 % de 1.000 €, no el 0,5 % de la promoción ya acabada');
      // Pasado el cambio: el periodo que empezó antes, con el 1 %; el siguiente, con el 0,5 %.
      await Recurring(db).accrueInterest(today: '2026-12-21');
      ys = await yields();
      expect(ys.map((t) => t.date), ['2026-12-07', '2026-12-14', '2026-12-21']);
      // Semana del 8 al 14: el 8 y el 9 al 1 %, del 10 al 14 al 0,5 % (por días, sobre 1.010 €).
      final mixed = (101000 * 0.01 * 2 / 7 + 101000 * 0.005 * 5 / 7).round();
      expect(await amount(ys[1]), mixed);
      expect(await amount(ys[2]), ((101000 + mixed) * 0.005).round(), reason: 'semana del 15 al 21: 0,5 %');
    });

    test('guardar una promoción en la cuenta: la de hoy y la de después; quitarla la borra', () async {
      final a = await wallet(100000);
      final future = dateKey(DateTime.now().add(const Duration(days: 40)));
      Future<void> save({String? end}) => repo.setInterestRule(
          jarId: jar, accountId: a.id, rate: '11', rateType: 'apy', frequency: 'monthly', payDay: 1, compound: true,
          basis: 'average', withholdingPct: '19', autoConfirm: true, promoEnd: end, afterRate: end == null ? null : '2');
      await save(end: future);
      expect((await repo.watchInterestRule(a.id).first)!.rate, '11');
      final next = (await repo.watchNextInterestRule(a.id).first)!;
      expect(next.validFrom, future);
      expect(next.rate, '2');
      expect(next.withholdingPct, '19');
      // Sacar una cuenta de la remuneración compartida la saca también de la regla de después.
      final b = await repo.createAccount(jarId: jar, name: 'B', group: 'crypto', currency: 'EUR', locale: 'es');
      await repo.setInterestRule(
          jarId: jar, accountId: a.id, rate: '11', rateType: 'apy', frequency: 'monthly', payDay: 1, compound: true,
          basis: 'average', withholdingPct: '19', autoConfirm: true, promoEnd: future, afterRate: '2', pooled: [b]);
      expect((await repo.watchNextInterestRule(a.id).first)!.pooled, [b]);
      await repo.unpool(b);
      expect((await repo.watchNextInterestRule(a.id).first)!.pooled, isEmpty);
      // Guardarla otra vez sin promoción: el cambio con fecha desaparece.
      await save();
      expect(await repo.watchNextInterestRule(a.id).first, isNull);
      expect((await repo.watchInterestRule(a.id).first)!.rate, '11');
    });

    test('remuneración compartida: varias cuentas que en el banco son una; el interés, en la que se elige', () async {
      Future<Account> bank(String name, int minor) async {
        final id = await repo.createAccount(jarId: jar, name: name, group: 'available', currency: 'EUR', locale: 'es');
        await repo.adjustOpening(jarId: jar, accountId: id, diff: minor, currency: 'EUR');
        await db.customStatement("UPDATE transactions SET date = '2026-11-01' WHERE kind = 'opening'");
        return (db.select(db.accounts)..where((a) => a.id.equals(id))).getSingle();
      }

      final casa = await bank('Casa', 100000), fijos = await bank('Fijos', 50000), variables = await bank('Variables', 25000);
      final otra = await bank('Otra', 70000);
      // Antes de juntarlas, todas se pueden juntar con «Casa».
      expect((await repo.poolCandidates(casa)).map((a) => a.name), containsAll(['Fijos', 'Variables', 'Otra']));
      final now = nowMs();
      await db.into(db.interestRules).insert(InterestRulesCompanion.insert(
          id: newId(), createdAt: now, updatedAt: now, jarId: jar, accountId: casa.id, validFrom: '2026-11-30', rate: '1',
          rateType: const Value('period'), frequency: const Value('weekly'), payDay: const Value(1), compound: const Value(false),
          basis: const Value('end'), lastPaid: const Value('2026-11-30'), autoConfirm: const Value(true),
          pooledAccountIds: Value('${fijos.id},${variables.id}')));
      await Recurring(db).accrueInterest(today: '2026-12-07');
      final y = (await yields()).single;
      final lines = await (db.select(db.txnLines)..where((l) => l.transactionId.equals(y.id) & l.accountId.isNotNull())).get();
      expect(lines.single.accountId, casa.id, reason: 'se ingresa en la elegida');
      expect(lines.single.amountMinor, 1750, reason: '1 % de 1.000 + 500 + 250 = 17,50 (la otra cuenta no cuenta)');
      // Las del grupo saben por dónde cobran y ya no se pueden juntar con otra.
      expect((await repo.watchPoolingRule(fijos.id).first)?.recipient.id, casa.id);
      expect(await repo.watchPoolingRule(otra.id).first, isNull);
      expect((await repo.poolCandidates(otra)).map((a) => a.name), isNot(contains('Fijos')));
      // Y se explica por qué no salen (ya cobran: por su cuenta o a través de otra).
      expect((await repo.poolBlocked(otra)).map((a) => a.name).toSet(), {'Casa', 'Fijos', 'Variables'});
      expect(await repo.poolBlocked(casa), isEmpty);
      expect((await repo.poolCandidates(casa)).map((a) => a.name), containsAll(['Fijos', 'Variables', 'Otra']));
      // Sacar una del grupo.
      await repo.unpool(fijos.id);
      expect(await repo.watchPoolingRule(fijos.id).first, isNull);
      expect((await repo.watchPoolingRule(variables.id).first)?.recipient.id, casa.id);
    });

    test('0,15 % semanal compuesto sobre 1.000, pendientes de confirmar', () async {
      final a = await wallet(100000);
      await rule(a, rate: '0.15');
      await Recurring(db).accrueInterest(today: '2026-12-14');
      final y = await yields();
      expect(y.map((t) => t.date), ['2026-12-07', '2026-12-14']);
      expect(y.every((t) => t.status == 'planned' && t.pendingConfirmation), isTrue);
      final views = await repo.watchTxns(jar, '2026-12-01', '2026-12-31').first;
      final amounts = views.where((v) => v.txn.kind == 'yield').map((v) => v.displayMinor).toList()..sort();
      expect(amounts, [150, 150], reason: '1.000 × 0,15 % = 1,50; la 2.ª sobre 1.001,50 redondea a 1,50');
      // Idempotente
      await Recurring(db).accrueInterest(today: '2026-12-14');
      expect((await yields()).length, 2);
    });

    test('TAE 2 % mensual sobre saldo medio, con retención del 19 %', () async {
      final a = await wallet(1000000, date: '2026-10-01'); // 10.000 €
      await rule(a, rate: '2', type: 'apy', freq: 'monthly', day: 1, compound: false, basis: 'average', wh: '19', lastPaid: '2026-11-01', auto: true);
      await Recurring(db).accrueInterest(today: '2026-12-01');
      final y = await yields();
      expect(y.single.date, '2026-12-01');
      expect(y.single.status, 'paid');
      final line = await (db.select(db.txnLines)..where((l) => l.transactionId.equals(y.single.id) & l.accountId.isNotNull())).getSingle();
      // 10.000 × 2 % / 12 = 16,67 bruto → 13,50 neto
      expect(line.amountMinor, 1350);
      expect(line.memo, contains('gross=1667'));
    });

    test('interés acumulado hasta hoy: neto, bruto y retención, y estimación del abono', () async {
      final a = await wallet(1000000, date: '2026-10-01'); // 10.000 €
      await rule(a, rate: '2', type: 'apy', freq: 'monthly', day: 1, compound: false, basis: 'average', wh: '19', lastPaid: '2026-11-01');
      final acc = (await Recurring(db).accruals(jar, today: '2026-11-16')).single;
      expect((acc.nextPay, acc.daysToPay, acc.elapsedDays, acc.periodDays), ('2026-12-01', 15, 15, 30));
      expect(acc.baseMinor, 1000000);
      // Mes completo: 10.000 × 2 % / 12 = 16,67 bruto; a mitad de mes, la mitad.
      expect(acc.grossMinor, 833);
      expect(acc.netMinor, 675);
      expect(acc.withholdingMinor, 158);
      expect(acc.projectedNetMinor, 1350);
      // El día de pago, el abono sale por el cálculo normal y lo acumulado vuelve a empezar.
      await Recurring(db).accrueInterest(today: '2026-12-01');
      final after = (await Recurring(db).accruals(jar, today: '2026-12-01')).single;
      expect((after.from, after.nextPay, after.netMinor), ('2026-12-01', '2027-01-01', 0));
    });

    test('confirmar con otra fecha y otro importe', () async {
      final a = await wallet(100000);
      await rule(a, rate: '0.15');
      await Recurring(db).accrueInterest(today: '2026-12-07');
      final y = (await yields()).single;
      await repo.confirmPending(y.id, date: '2026-12-09', amountMinor: 148);
      final t = await (db.select(db.txns)..where((t) => t.id.equals(y.id))).getSingle();
      expect(t.status, 'paid');
      expect(t.date, '2026-12-09');
      final bal = (await repo.watchAccounts(jar).first).firstWhere((b) => b.account.id == a.id).balanceMinor;
      expect(bal, 100148);
    });

    test('al configurar la remuneración no se generan intereses hacia atrás', () async {
      final a = await wallet(100000, date: '2025-01-01');
      await repo.setInterestRule(jarId: jar, accountId: a.id, rate: '0.15', rateType: 'period', frequency: 'weekly',
          payDay: 1, compound: true, basis: 'end', withholdingPct: '0', autoConfirm: false);
      expect(await yields(), isEmpty);
    });
  });

  test('una sola vez: una única ocurrencia, pendiente de confirmar, con su hora para el aviso', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final repo = Repository(db);
    final jar = await repo.ensureDefaultJar('es');
    final acc = (await db.select(db.accounts).get()).first.id;
    final cat = (await db.select(db.categories).get()).firstWhere((c) => c.kind == 'expense').id;
    final id = await repo.createSchedule(jarId: jar, kind: 'expense', accountId: acc, categoryId: cat, amountMinor: 1500,
        note: 'Peluquero', freq: 'once', startDate: '2027-03-04', autoPost: false, time: '10:30');
    await repo.recurring.runAll(now: DateTime(2027, 3, 1));
    await repo.recurring.runAll(now: DateTime(2027, 6, 1));
    final txns = await (db.select(db.txns)..where((t) => t.scheduleId.equals(id))).get();
    expect(txns.map((t) => (t.date, t.status)), [('2027-03-04', 'planned')]);
    expect(occurrences(start: '2027-03-04', freq: 'once', interval: 1, until: '2030-01-01'), ['2027-03-04']);
    expect(occurrences(start: '2027-03-04', freq: 'once', interval: 1, afterExclusive: '2027-03-04', until: '2030-01-01'), isEmpty);
    await db.close();
  });
}
