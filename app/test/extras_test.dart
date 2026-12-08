import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tupucash/data/db.dart';
import 'package:tupucash/data/repository.dart';
import 'package:tupucash/data/txn_extras.dart';

void main() {
  late AppDatabase db;
  late Repository repo;
  late String jar;
  late Account bank;
  late Category food, home, sup;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    repo = Repository(db);
    jar = await repo.ensureDefaultJar('es');
    bank = await (db.select(db.accounts)..where((a) => a.name.equals('Banco'))).getSingle();
    food = await (db.select(db.categories)..where((c) => c.name.equals('Comida') & c.parentId.isNull())).getSingle();
    home = await (db.select(db.categories)..where((c) => c.name.equals('Casa') & c.parentId.isNull())).getSingle();
    sup = await (db.select(db.categories)..where((c) => c.name.equals('Supermercado'))).getSingle();
  });
  tearDown(() => db.close());

  Future<int> bal() async => (await repo.watchAccounts(jar).first).firstWhere((b) => b.account.id == bank.id).balanceMinor;

  test('repartir entre categorías al editar y deshacer un borrado sin duplicar', () async {
    final id = await repo.addIncomeExpense(jarId: jar, kind: 'expense', accountId: bank.id, currency: 'EUR', split: [(food.id, 5000)], date: '2026-12-01');
    await repo.updateTxn(id, kind: 'expense', accountId: bank.id, amountMinor: 0, currency: 'EUR', date: '2026-12-01', split: [(sup.id, 3000), (home.id, 2500)]);
    expect(await bal(), -5500);
    final lines = await (db.select(db.txnLines)..where((l) => l.transactionId.equals(id) & l.deletedAt.isNull() & l.categoryId.isNotNull())).get();
    expect(lines.map((l) => (l.categoryId, l.amountMinor)), [(sup.id, 3000), (home.id, 2500)]);
    await repo.deleteTxn(id);
    expect(await bal(), 0);
    await repo.restoreTxn(id);
    expect(await bal(), -5500, reason: 'no vuelven las líneas de antes de la edición');
  });

  test('beneficiario, etiquetas y búsqueda por texto, etiqueta e importe', () async {
    final id = await repo.addIncomeExpense(jarId: jar, kind: 'expense', accountId: bank.id, currency: 'EUR', split: [(sup.id, 1250)], date: '2026-12-02', note: 'compra semanal');
    await repo.addIncomeExpense(jarId: jar, kind: 'expense', accountId: bank.id, currency: 'EUR', split: [(home.id, 9900)], date: '2026-12-03', note: 'luz');
    final p = await repo.payeeNamed(jar, 'Mercadona');
    expect(await repo.payeeNamed(jar, ' mercadona'), p);
    await repo.setPayee(id, p);
    final viaje = await repo.createTag(jar, 'Viaje');
    await repo.setTags(jar, id, {viaje});
    expect(await repo.tagIdsOf(id), {viaje});
    Future<List<String>> find(String q, {Set<String>? tags}) async => (await repo.searchTxns(jar, q, tagIds: tags)).map((v) => v.txn.id).toList();
    expect(await find('mercadona'), [id]);
    expect(await find('semanal'), [id]);
    expect(await find('viaje'), [id]);
    expect(await find('12,5'), [id], reason: 'por importe');
    expect(await find('supermercado'), [id], reason: 'por categoría');
    expect((await find('')).length, 2);
    expect(await find('', tags: {viaje}), [id]);
    await repo.setTags(jar, id, {});
    expect(await repo.tagIdsOf(id), isEmpty);
  });

  test('papelera: recuperar y borrar para siempre (con adjuntos)', () async {
    final dir = await Directory.systemTemp.createTemp('att');
    final id = await repo.addIncomeExpense(jarId: jar, kind: 'expense', accountId: bank.id, currency: 'EUR', split: [(food.id, 700)], date: '2026-12-02');
    final img = File('${dir.path}/ticket.jpg')..writeAsBytesSync([1, 2, 3]);
    final a = await repo.addAttachment(jar, id, img, dir);
    expect(TxnExtras.attachmentFile(dir, a).existsSync(), isTrue);
    await repo.deleteTxn(id);
    expect((await repo.watchTrash(jar).first).map((v) => v.txn.id), [id]);
    expect((await repo.watchTrash(jar).first).single.displayMinor, -700);
    await repo.restoreFromTrash(id);
    expect(await bal(), -700);
    await repo.deleteTxn(id);
    await repo.purgeTxn(id, attachmentsBase: dir);
    expect(await repo.watchTrash(jar).first, isEmpty);
    expect(TxnExtras.attachmentFile(dir, a).existsSync(), isFalse);
    await dir.delete(recursive: true);
  });

  test('conciliación: el saldo conciliado solo cuenta lo marcado; editar no lo desmarca', () async {
    await repo.adjustOpening(jarId: jar, accountId: bank.id, diff: 100000, currency: 'EUR');
    final a = await repo.addIncomeExpense(jarId: jar, kind: 'expense', accountId: bank.id, currency: 'EUR', split: [(food.id, 2000)], date: '2026-12-02');
    await repo.addIncomeExpense(jarId: jar, kind: 'expense', accountId: bank.id, currency: 'EUR', split: [(food.id, 3000)], date: '2026-12-03');
    expect(await repo.watchClearedBalance(bank.id).first, 100000, reason: 'el saldo inicial es el punto de partida');
    await repo.setCleared(a, bank.id, true);
    expect(await repo.watchClearedBalance(bank.id).first, 98000);
    await repo.updateTxn(a, kind: 'expense', accountId: bank.id, categoryId: food.id, amountMinor: 2100, currency: 'EUR', date: '2026-12-02');
    expect(await repo.watchClearedBalance(bank.id).first, 97900);
  });

  test('el fichero de un adjunto nunca sale de su carpeta, venga de donde venga el nombre', () {
    final base = Directory('/datos/app');
    Attachment att(String id, String name) =>
        Attachment(id: id, createdAt: 0, createdBy: '', updatedAt: 0, updatedBy: '', clock: '', jarId: 'j', transactionId: 't', filename: name, mime: 'image/jpeg', size: 1, sha256: '');
    expect(TxnExtras.attachmentFile(base, att('abc-123', 'foto.jpg')).path, '/datos/app/attachments/abc-123.jpg');
    for (final (id, name) in [
      ('../tupucash', 'x.sqlite'),
      ('abc', 'foto./../../tupucash.sqlite'),
      ('..', '.jpg'),
      ('a/b', 'x.png'),
      ('ok', 'x.jpg/../../y'),
    ]) {
      final f = TxnExtras.attachmentFile(base, att(id, name)).path;
      expect(f.startsWith('/datos/app/attachments/'), isTrue, reason: f);
      expect(f.substring('/datos/app/attachments/'.length).contains('/'), isFalse, reason: f);
      expect(f.contains('..'), isFalse, reason: f);
    }
  });
}
