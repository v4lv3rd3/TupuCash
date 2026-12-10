import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as raw;
import 'package:tupucash/data/backup.dart';
import 'package:tupucash/data/db.dart';
import 'package:tupucash/data/repository.dart';

void main() {
  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('tupucash_backup'));
  tearDown(() => dir.delete(recursive: true));

  Future<int> bankBalance(Repository repo, String jar) async =>
      (await repo.watchAccounts(jar).first).firstWhere((b) => b.account.name == 'Banco').balanceMinor;

  test('guardar y recuperar: los datos de la copia sustituyen a los actuales; los ajustes del móvil se quedan', () async {
    // Móvil A con un gasto y un ajuste.
    final a = AppDatabase(NativeDatabase.memory());
    final ra = Repository(a);
    final jarA = await ra.ensureDefaultJar('es');
    await ra.renameJar(jarA, 'Casa');
    final bankA = await (a.select(a.accounts)..where((x) => x.name.equals('Banco'))).getSingle();
    final cat = await (a.select(a.categories)..where((c) => c.name.equals('Comida') & c.parentId.isNull())).getSingle();
    await ra.addIncomeExpense(jarId: jarA, kind: 'expense', accountId: bankA.id, currency: 'EUR', split: [(cat.id, 1234)], date: '2026-12-01');
    final file = await Backup(a).exportTo(dir, now: DateTime(2026, 12, 5));
    expect(file.path.endsWith('TupuCash-2026-12-05.tupucash'), isTrue);
    final info = Backup.inspect(file.path, currentSchema: a.schemaVersion);
    expect((info.jars, info.txns), (1, 1));
    await a.close();

    // Móvil B con otros datos: tras recuperar, solo queda lo de A.
    final b = AppDatabase(NativeDatabase.memory());
    final rb = Repository(b);
    final jarB = await rb.ensureDefaultJar('es');
    await rb.setPref('theme', 'dark');
    final watched = rb.watchJars();
    final restored = await Backup(b).restore(file.path, dir);
    expect(restored.txns, 1);
    final jars = await watched.first;
    expect(jars.map((j) => j.name), ['Casa']);
    expect(jars.single.id, jarA);
    expect(jars.any((j) => j.id == jarB), isFalse);
    expect(await bankBalance(rb, jarA), -1234);
    expect((await rb.readPrefs())['theme'], 'dark', reason: 'los ajustes de este móvil no vienen en la copia');
    await b.close();
  });

  test('recuperar con ajustes: viajan tema, idioma, avisos…; el PIN y la carpeta de la copia externa no', () async {
    final a = AppDatabase(NativeDatabase.memory());
    final ra = Repository(a);
    await ra.ensureDefaultJar('es');
    for (final e in {'theme': 'light', 'locale': 'en', 'simple': '1', 'notify': '{"expense":{"on":false}}', 'updateEvery': 'week',
      'lockPin': 'hash-de-a', 'lockSalt': 'sal-a', 'extBackupUri': 'content://a', 'lastAutoBackup': '1'}.entries) {
      await ra.setPref(e.key, e.value);
    }
    final file = await Backup(a).exportTo(dir, now: DateTime(2026, 12, 6));
    await a.close();

    final b = AppDatabase(NativeDatabase.memory());
    final rb = Repository(b);
    await rb.ensureDefaultJar('es');
    await rb.setPref('theme', 'dark');
    await rb.setPref('lockPin', 'hash-de-b');
    await rb.setPref('extBackupUri', 'content://b');
    // Solo datos: los ajustes de B no cambian.
    await Backup(b).restore(file.path, dir);
    expect((await rb.readPrefs())['theme'], 'dark');
    // Datos y ajustes.
    await Backup(b).restore(file.path, dir, settings: true);
    final p = await rb.readPrefs();
    expect((p['theme'], p['locale'], p['simple'], p['updateEvery']), ('light', 'en', '1', 'week'));
    expect(p['notify'], contains('"on":false'));
    expect(p['lockPin'], 'hash-de-b', reason: 'el PIN no viaja: no te quedas fuera en otro móvil');
    expect(p['extBackupUri'], 'content://b', reason: 'el permiso de la carpeta es de este móvil');
    expect(p.containsKey('lastAutoBackup'), isFalse);
    await b.close();
  });

  test('una copia de una versión anterior se pone al día al recuperarla', () async {
    final path = '${dir.path}/vieja.sqlite';
    final old = AppDatabase(NativeDatabase(File(path)));
    final r = Repository(old);
    final jar = await r.ensureDefaultJar('es');
    await old.customStatement('ALTER TABLE accounts DROP COLUMN counterparty_id');
    await old.customStatement('ALTER TABLE accounts DROP COLUMN due_date');
    await old.customStatement('DROP TABLE contacts');
    await old.customStatement('PRAGMA user_version = 7');
    await old.close();

    final b = AppDatabase(NativeDatabase.memory());
    await Repository(b).ensureDefaultJar('es');
    final info = await Backup(b).restore(path, dir);
    expect(info.schema, 7);
    final jars = await b.select(b.jars).get();
    expect(jars.single.id, jar);
    expect(await b.select(b.contacts).get(), isEmpty, reason: 'la tabla nueva existe y está vacía');
    await b.close();
  });

  test('ficheros que no son copias', () async {
    final txt = File('${dir.path}/nota.txt')..writeAsStringSync('hola');
    expect(() => Backup.inspect(txt.path, currentSchema: 8), throwsA(isA<BackupException>().having((e) => e.kind, 'kind', 'invalid')));
    final path = '${dir.path}/otra.sqlite';
    final other = AppDatabase(NativeDatabase(File(path)));
    await Repository(other).ensureDefaultJar('es');
    await other.close();
    expect(() => Backup.inspect(path, currentSchema: 7), throwsA(isA<BackupException>().having((e) => e.kind, 'kind', 'tooNew')));
  });

  test('una copia con código dentro: vistas se rechazan; disparadores ajenos no se ejecutan al recuperar', () async {
    final a = AppDatabase(NativeDatabase.memory());
    await Repository(a).ensureDefaultJar('es');
    final file = await Backup(a).exportTo(dir, now: DateTime(2026, 12, 7));
    await a.close();

    final withView = File('${dir.path}/vista.tupucash');
    file.copySync(withView.path);
    var db = raw.sqlite3.open(withView.path);
    db.execute('CREATE VIEW v AS SELECT * FROM jars');
    db.close();
    expect(() => Backup.inspect(withView.path, currentSchema: 999), throwsA(isA<BackupException>()));

    // Un disparador que, al poner la copia al día, intentaría vaciar las cuentas.
    db = raw.sqlite3.open(file.path);
    db.execute('CREATE TRIGGER malo AFTER UPDATE ON jars BEGIN DELETE FROM accounts; END');
    db.execute('CREATE TRIGGER malo2 AFTER INSERT ON transactions BEGIN DELETE FROM accounts; END');
    db.close();
    final b = AppDatabase(NativeDatabase.memory());
    await Backup(b).restore(file.path, dir);
    expect(await b.select(b.accounts).get(), isNotEmpty);
    final triggers = await b.customSelect("SELECT name FROM sqlite_master WHERE type = 'trigger' AND name LIKE 'malo%'").get();
    expect(triggers, isEmpty);
    await b.close();
  });

  test('copia fila a fila (la del navegador): todo pasa a una base vacía y se recupera igual, sin tocar los ajustes', () async {
    final a = AppDatabase(NativeDatabase.memory());
    final ra = Repository(a);
    final jar = await ra.ensureDefaultJar('es');
    await ra.renameJar(jar, 'Casa');
    final bank = await (a.select(a.accounts)..where((x) => x.name.equals('Banco'))).getSingle();
    final cat = await (a.select(a.categories)..where((c) => c.name.equals('Comida') & c.parentId.isNull())).getSingle();
    for (var i = 0; i < 250; i++) {
      await ra.addIncomeExpense(jarId: jar, kind: 'expense', accountId: bank.id, currency: 'EUR', split: [(cat.id, 100 + i)], date: '2026-12-01');
    }
    await ra.setPref('theme', 'light');
    // La copia: una base vacía con el esquema actual.
    final copy = AppDatabase(NativeDatabase.memory());
    await copy.customSelect('SELECT 1').get();
    await Backup(a).copyInto(copy);
    Future<int> n(AppDatabase d, String t) async => (await d.customSelect('SELECT COUNT(*) AS n FROM "$t"').getSingle()).read<int>('n');
    for (final t in ['jars', 'accounts', 'categories', 'transactions', 'transaction_lines', 'prefs']) {
      expect(await n(copy, t), await n(a, t), reason: t);
    }
    // Se recupera en otro dispositivo con sus propios datos: quedan los de la copia; sus ajustes, solo si se pide.
    final b = AppDatabase(NativeDatabase.memory());
    final rb = Repository(b);
    await rb.ensureDefaultJar('es');
    await rb.setPref('theme', 'dark');
    await Backup(b).copyFrom(copy);
    expect((await b.select(b.jars).get()).map((j) => j.name), ['Casa']);
    expect(await n(b, 'transactions'), await n(a, 'transactions'));
    expect(await bankBalance(rb, jar), await bankBalance(ra, jar));
    expect((await rb.readPrefs())['theme'], 'dark');
    await Backup(b).copyFrom(copy, settings: true);
    expect((await rb.readPrefs())['theme'], 'light');
    for (final d in [a, copy, b]) {
      await d.close();
    }
  });
}
