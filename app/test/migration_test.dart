import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tupucash/data/db.dart';
import 'package:tupucash/data/repository.dart';

void main() {
  test('v1 → v2: las subcategorías genéricas reciben icono propio; las personalizadas se respetan', () async {
    final dir = await Directory.systemTemp.createTemp('tupucash_mig');
    final file = File('${dir.path}/db.sqlite');

    // Simula una instalación 0.1: subcategorías con el icono del padre y schema 1.
    var db = AppDatabase(NativeDatabase(file));
    await Repository(db).ensureDefaultJar('es');
    await db.customStatement('''
      UPDATE categories SET icon = (SELECT p.icon FROM categories p WHERE p.id = categories.parent_id)
      WHERE parent_id IS NOT NULL''');
    await db.customStatement("UPDATE categories SET icon = 'heart' WHERE name = 'Gimnasio'"); // personalizada
    await db.customStatement("UPDATE categories SET icon = 'mio' WHERE name = 'Farmacia'"); // personalizada
    // Quita lo que añaden las versiones posteriores (v3: secciones).
    await db.customStatement('ALTER TABLE accounts DROP COLUMN section_id');
    await db.customStatement('ALTER TABLE accounts DROP COLUMN asset_id');
    await db.customStatement('ALTER TABLE accounts DROP COLUMN units_since');
    await db.customStatement('ALTER TABLE accounts DROP COLUMN invest_delay_days');
    await db.customStatement('ALTER TABLE accounts DROP COLUMN counterparty_id');
    await db.customStatement('ALTER TABLE accounts DROP COLUMN due_date');
    await db.customStatement('DROP TABLE contacts');
    await db.customStatement('ALTER TABLE schedules DROP COLUMN remind_days');
    await db.customStatement('ALTER TABLE schedules DROP COLUMN time');
    for (final t in ['payees', 'tags', 'transaction_tags', 'attachments', 'positions', 'loans']) {
      await db.customStatement('DROP TABLE $t');
    }
    await db.customStatement('DROP TABLE assets');
    await db.customStatement('DROP TABLE prices');
    await db.customStatement('DROP TABLE sections');
    await db.customStatement('DROP TABLE schedules');
    await db.customStatement('DROP TABLE interest_rules');
    await db.customStatement('DROP TABLE budget_items');
    await db.customStatement('PRAGMA user_version = 1');
    await db.close();

    db = AppDatabase(NativeDatabase(file));
    Future<String> icon(String name) async =>
        (await (db.select(db.categories)..where((c) => c.name.equals(name))).get()).first.icon;
    expect(await icon('Combustible'), 'fuel');
    expect(await icon('Supermercado'), 'cart');
    expect(await icon('Veterinario'), 'vet');
    expect(await icon('Cripto'), 'bitcoin');
    expect(await icon('Farmacia'), 'mio', reason: 'icono elegido por el usuario');
    expect(await icon('Transporte'), 'car', reason: 'las categorías padre no cambian');
    // «Gimnasio» tenía el icono del padre (heart), así que sí se actualiza.
    expect(await icon('Gimnasio'), 'gym');
    // v3: las cuentas existentes siguen ahí y admiten sección.
    final accs = await db.select(db.accounts).get();
    expect(accs.length, 2);
    expect(accs.every((a) => a.sectionId == null), isTrue);
    await db.close();
    await dir.delete(recursive: true);
  });

  test('v9 → v10: programados con hora y «Automóvil» deja de tener el icono del teléfono', () async {
    final dir = await Directory.systemTemp.createTemp('tupucash_mig');
    final file = File('${dir.path}/db.sqlite');
    var db = AppDatabase(NativeDatabase(file));
    final repo = Repository(db);
    final jar = await repo.ensureDefaultJar('es');
    await repo.createCategory(jarId: jar, kind: 'expense', name: 'Automóvil', icon: 'phone', color: 1);
    await repo.createCategory(jarId: jar, kind: 'expense', name: 'Móvil', icon: 'phone', color: 1);
    await db.customStatement('ALTER TABLE schedules DROP COLUMN time');
    await db.customStatement('ALTER TABLE categories DROP COLUMN default_account_id');
    await db.customStatement('PRAGMA user_version = 9');
    await db.close();

    db = AppDatabase(NativeDatabase(file));
    Future<String> icon(String name) async => (await (db.select(db.categories)..where((c) => c.name.equals(name))).get()).first.icon;
    expect(await icon('Automóvil'), 'car');
    expect(await icon('Móvil'), 'phone');
    final cols = (await db.customSelect("PRAGMA table_info('schedules')").get()).map((r) => r.read<String>('name'));
    expect(cols, contains('time'));
    final catCols = (await db.customSelect("PRAGMA table_info('categories')").get()).map((r) => r.read<String>('name'));
    expect(catCols, contains('default_account_id'), reason: 'v11');
    await db.close();
    await dir.delete(recursive: true);
  });

  test('v12 → v13: programados en día hábil, días hasta que llega el dinero y fracción mínima de compra', () async {
    final dir = await Directory.systemTemp.createTemp('tupucash_mig');
    final file = File('${dir.path}/db.sqlite');
    var db = AppDatabase(NativeDatabase(file));
    final repo = Repository(db);
    final jar = await repo.ensureDefaultJar('es');
    final acc = (await db.select(db.accounts).get()).first.id;
    await repo.createSchedule(jarId: jar, kind: 'transfer', accountId: acc, toAccountId: acc, amountMinor: 100, startDate: '2026-12-28');
    await db.customStatement('ALTER TABLE schedules DROP COLUMN business_day');
    await db.customStatement('ALTER TABLE schedules DROP COLUMN arrival_days');
    await db.customStatement('ALTER TABLE assets DROP COLUMN min_fraction');
    await db.customStatement('PRAGMA user_version = 12');
    await db.close();

    db = AppDatabase(NativeDatabase(file));
    final sc = (await db.select(db.schedules).get()).single;
    expect(sc.businessDay, isFalse);
    expect(sc.arrivalDays, isNull);
    final cols = (await db.customSelect("PRAGMA table_info('assets')").get()).map((r) => r.read<String>('name'));
    expect(cols, contains('min_fraction'));
    await db.close();
    await dir.delete(recursive: true);
  });

  test('v13 → v14: hora opcional de cada movimiento (los de antes, sin hora)', () async {
    final dir = await Directory.systemTemp.createTemp('tupucash_mig');
    final file = File('${dir.path}/db.sqlite');
    var db = AppDatabase(NativeDatabase(file));
    final repo = Repository(db);
    final jar = await repo.ensureDefaultJar('es');
    final acc = (await db.select(db.accounts).get()).first.id;
    final cat = (await db.select(db.categories).get()).firstWhere((c) => c.kind == 'expense').id;
    await repo.addIncomeExpense(jarId: jar, kind: 'expense', accountId: acc, currency: 'EUR', split: [(cat, 500)], date: '2026-12-01');
    await db.customStatement('ALTER TABLE transactions DROP COLUMN time');
    await db.customStatement('PRAGMA user_version = 13');
    await db.close();

    db = AppDatabase(NativeDatabase(file));
    final t = (await db.select(db.txns).get()).firstWhere((t) => t.kind == 'expense');
    expect(t.time, isNull);
    final id = await Repository(db).addIncomeExpense(jarId: jar, kind: 'expense', accountId: acc, currency: 'EUR', split: [(cat, 700)],
        date: '2026-12-02', time: '10:30');
    expect((await (db.select(db.txns)..where((x) => x.id.equals(id))).getSingle()).time, '10:30');
    await db.close();
    await dir.delete(recursive: true);
  });
}
