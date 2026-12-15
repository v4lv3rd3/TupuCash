import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tupucash/data/db.dart';
import 'package:tupucash/data/repository.dart';

/// Esquema 15: cada cuenta de inversión puede tener su «cuenta asociada» (la de efectivo del bróker). Al actualizar
/// desde la 14 se rellena sola con la cuenta de donde sale su aportación programada (la intermedia, si va a través de
/// otra cuenta); sin aportación, se queda vacía. No se toca nada más.
void main() {
  test('de la 14 a la 15: la cuenta asociada sale de la aportación programada', () async {
    final dir = await Directory.systemTemp.createTemp('tupucash-mig');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/db.sqlite');

    var db = AppDatabase(NativeDatabase(file));
    var repo = Repository(db);
    final jar = await repo.ensureDefaultJar('es');
    final cajamar = await repo.createAccount(jarId: jar, name: 'Cajamar', group: 'available', currency: 'EUR', openingMinor: 0, locale: 'es');
    final myinv = await repo.createAccount(jarId: jar, name: 'MyInvestor', group: 'available', currency: 'EUR', openingMinor: 0, locale: 'es');
    final sp = await repo.createAccount(jarId: jar, name: 'S&P 500', group: 'investment', currency: 'EUR', openingMinor: 0, locale: 'es');
    final directo = await repo.createAccount(jarId: jar, name: 'Fondo directo', group: 'investment', currency: 'EUR', openingMinor: 0, locale: 'es');
    final sin = await repo.createAccount(jarId: jar, name: 'Sin aportación', group: 'investment', currency: 'EUR', openingMinor: 0, locale: 'es');
    // A través de otra cuenta: Cajamar → MyInvestor (día 28) y MyInvestor → S&P 500 (día 6).
    await repo.createSchedule(jarId: jar, kind: 'transfer', accountId: cajamar, toAccountId: myinv, amountMinor: 20000, startDate: '2026-12-28');
    await repo.createSchedule(jarId: jar, kind: 'transfer', accountId: myinv, toAccountId: sp, amountMinor: 20000, startDate: '2027-01-06');
    // Directa: Cajamar → fondo.
    await repo.createSchedule(jarId: jar, kind: 'transfer', accountId: cajamar, toAccountId: directo, amountMinor: 5000, startDate: '2026-12-28');
    final balances = {for (final b in await repo.watchAccounts(jar).first) b.account.id: b.balanceMinor};
    // Como si fuera la base de la 14: sin la columna nueva.
    await db.customStatement('ALTER TABLE accounts DROP COLUMN cash_account_id');
    await db.customStatement('PRAGMA user_version = 14');
    await db.close();

    db = AppDatabase(NativeDatabase(file));
    repo = Repository(db);
    Future<String?> cashOf(String id) async => (await (db.select(db.accounts)..where((a) => a.id.equals(id))).getSingle()).cashAccountId;
    expect(await cashOf(sp), myinv, reason: 'la cuenta intermedia (la del bróker)');
    expect(await cashOf(directo), cajamar, reason: 'directa: la de origen');
    expect(await cashOf(sin), isNull);
    expect(await cashOf(cajamar), isNull, reason: 'las cuentas normales no');
    expect({for (final b in await repo.watchAccounts(jar).first) b.account.id: b.balanceMinor}, balances, reason: 'ningún saldo cambia');
    await db.close();
  });
}
