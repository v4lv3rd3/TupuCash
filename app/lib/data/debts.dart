import 'package:drift/drift.dart';

import '../core/ids.dart';
import 'db.dart';
import 'repository.dart';

/// Deudas y préstamos personales (SPEC §12).
///
/// Prestar no es un gasto y pedir prestado no es un ingreso: son transferencias.
/// - Prestar 200 € a Juan: Banco −200 → «Por cobrar: Juan» +200 (activo; el patrimonio no cambia).
/// - Juan me presta 50 €: «Por pagar: Juan» −50 → Banco +50 (pasivo).
/// - Devolver: la transferencia al revés, por el importe que sea (parcial o total).
/// - Condonar el resto: gasto (lo que me debían) o ingreso (lo que debía yo) en «Deudas perdonadas».
class Debts {
  final Repository repo;
  Debts(this.repo);
  AppDatabase get db => repo.db;

  static bool isDebt(Account a) => a.subtype == 'receivable' || a.subtype == 'payable';

  /// ¿Me lo deben a mí? Manda el saldo (un préstamo que me devolvieron de más queda en negativo: ahora lo debo yo);
  /// a cero, el tipo de deuda.
  static bool owedToMe(Account a, int balanceMinor) => balanceMinor != 0 ? balanceMinor > 0 : a.subtype == 'receivable';

  Stream<List<Contact>> watchContacts(String jarId) => (db.select(db.contacts)
        ..where((c) => c.jarId.equals(jarId) & c.deletedAt.isNull())
        ..orderBy([(c) => OrderingTerm.asc(c.name)]))
      .watch();

  /// La persona con ese nombre (sin distinguir mayúsculas), o una nueva.
  Future<String> contactNamed(String jarId, String name) async {
    final n = name.trim();
    final all = await (db.select(db.contacts)..where((c) => c.jarId.equals(jarId) & c.deletedAt.isNull())).get();
    final found = all.where((c) => c.name.toLowerCase() == n.toLowerCase()).firstOrNull;
    if (found != null) return found.id;
    final id = newId();
    final now = nowMs();
    await db.into(db.contacts).insert(ContactsCompanion.insert(id: id, createdAt: now, updatedAt: now, jarId: jarId, name: n));
    return id;
  }

  static String accountName(String person, bool receivable, String locale) => locale == 'en'
      ? '${receivable ? 'Receivable' : 'Payable'}: $person'
      : '${receivable ? 'Por cobrar' : 'Por pagar'}: $person';

  /// Nombre por defecto de una deuda sin concepto.
  static String defaultConcept(bool receivable, String locale) =>
      locale == 'en' ? (receivable ? 'Loan' : 'Debt') : (receivable ? 'Préstamo' : 'Deuda');

  /// Una deuda nueva con la persona: su propia cuenta («Restaurante», «Pantalón»…), con su vencimiento e historial.
  Future<Account> newDebtAccount(String jarId, String contactId,
      {required bool receivable, required String locale, String concept = '', String? dueDate}) async {
    final jar = await (db.select(db.jars)..where((j) => j.id.equals(jarId))).getSingle();
    final name = concept.trim().isEmpty ? defaultConcept(receivable, locale) : concept.trim();
    final id = await repo.createAccount(
      jarId: jarId,
      name: name,
      group: receivable ? 'asset' : 'liability',
      currency: jar.baseCurrency,
      icon: 'handshake',
      locale: locale,
    );
    await (db.update(db.accounts)..where((a) => a.id.equals(id))).write(AccountsCompanion(
        subtype: Value(receivable ? 'receivable' : 'payable'), counterpartyId: Value(contactId), dueDate: Value(dueDate)));
    return (db.select(db.accounts)..where((a) => a.id.equals(id))).getSingle();
  }

  /// Le presto [amountMinor] a la persona desde [accountId]: una deuda nueva con [concept], o más a [intoDebtId].
  Future<String> lend({
    required String jarId,
    required String contactId,
    required String accountId,
    required int amountMinor,
    required String date,
    required String locale,
    String note = '',
    String? dueDate,
    String concept = '',
    String? intoDebtId,
  }) async {
    final debt = intoDebtId != null
        ? await (db.select(db.accounts)..where((a) => a.id.equals(intoDebtId))).getSingle()
        : await newDebtAccount(jarId, contactId, receivable: true, locale: locale, concept: concept, dueDate: dueDate);
    if (intoDebtId != null && dueDate != null) await setDueDate(debt.id, dueDate);
    return repo.addTransfer(jarId: jarId, fromAccountId: accountId, toAccountId: debt.id, amountMinor: amountMinor,
        currency: debt.currency, date: date, note: note.isEmpty ? concept : note);
  }

  /// La persona me presta [amountMinor], que llega a [accountId]: una deuda nueva con [concept], o más a [intoDebtId].
  Future<String> borrow({
    required String jarId,
    required String contactId,
    required String accountId,
    required int amountMinor,
    required String date,
    required String locale,
    String note = '',
    String? dueDate,
    String concept = '',
    String? intoDebtId,
  }) async {
    final debt = intoDebtId != null
        ? await (db.select(db.accounts)..where((a) => a.id.equals(intoDebtId))).getSingle()
        : await newDebtAccount(jarId, contactId, receivable: false, locale: locale, concept: concept, dueDate: dueDate);
    if (intoDebtId != null && dueDate != null) await setDueDate(debt.id, dueDate);
    return repo.addTransfer(jarId: jarId, fromAccountId: debt.id, toAccountId: accountId, amountMinor: amountMinor,
        currency: debt.currency, date: date, note: note.isEmpty ? concept : note);
  }

  /// Cambiar el concepto o el vencimiento de una deuda.
  Future<void> editDebt(String accountId, {required String concept, required String? dueDate}) =>
      (db.update(db.accounts)..where((a) => a.id.equals(accountId)))
          .write(AccountsCompanion(name: Value(concept.trim()), dueDate: Value(dueDate), updatedAt: Value(nowMs())));

  /// Las deudas de antes (una por persona, «Por cobrar: Juan») pasan a llamarse por su concepto: la nota de su primer
  /// movimiento, o «Préstamo»/«Deuda». Solo toca las que siguen con el nombre automático.
  Future<int> migrateLegacyNames(String locale) async {
    final legacy = RegExp(r'^(Por cobrar|Por pagar|Receivable|Payable): ');
    final accs = await (db.select(db.accounts)..where((a) => a.subtype.isIn(['receivable', 'payable']) & a.deletedAt.isNull())).get();
    var n = 0;
    for (final a in accs.where((a) => legacy.hasMatch(a.name))) {
      final first = await db.customSelect(
        "SELECT t.note AS note FROM transaction_lines l JOIN transactions t ON t.id = l.transaction_id "
        "WHERE l.account_id = ? AND t.deleted_at IS NULL AND l.deleted_at IS NULL AND TRIM(t.note) <> '' "
        'ORDER BY t.date, t.created_at LIMIT 1',
        variables: [Variable.withString(a.id)],
      ).getSingleOrNull();
      final name = first?.read<String>('note').trim() ?? defaultConcept(a.subtype == 'receivable', locale);
      await (db.update(db.accounts)..where((x) => x.id.equals(a.id))).write(AccountsCompanion(name: Value(name), updatedAt: Value(nowMs())));
      n++;
    }
    return n;
  }

  /// Devolución (parcial o total): me devuelven a [accountId] o devuelvo desde [accountId] (según hacia qué lado esté
  /// el saldo: si me devolvieron de más un préstamo, ahora devuelvo yo).
  Future<String> repay({required Account debt, required String accountId, required int amountMinor, required String date, String note = ''}) async =>
      owedToMe(debt, await balance(debt.id))
          ? repo.addTransfer(jarId: debt.jarId, fromAccountId: debt.id, toAccountId: accountId, amountMinor: amountMinor,
              currency: debt.currency, date: date, note: note)
          : repo.addTransfer(jarId: debt.jarId, fromAccountId: accountId, toAccountId: debt.id, amountMinor: amountMinor,
              currency: debt.currency, date: date, note: note);

  /// Saldo de una cuenta (movimientos pagados).
  Future<int> balance(String accountId) async {
    final r = await db.customSelect(
      '''
      SELECT COALESCE(SUM(l.amount_minor), 0) AS v FROM transaction_lines l JOIN transactions t ON t.id = l.transaction_id
      WHERE l.account_id = ? AND t.deleted_at IS NULL AND l.deleted_at IS NULL AND t.status = 'paid'
      ''',
      variables: [Variable.withString(accountId)],
    ).getSingle();
    return r.read<int>('v');
  }

  /// Condonar lo que queda: si me lo debían, es un gasto; si lo debía yo, un ingreso. La deuda queda a cero.
  ///
  /// Manda el signo del saldo, no el tipo de deuda: si me devolvieron de más (un préstamo que queda en negativo, ahora
  /// lo debo yo) quedármelo es un ingreso; si pagué de más una deuda mía, perdonarlo es un gasto.
  Future<void> forgive({required Account debt, required String date, required String locale}) async {
    final rest = await balance(debt.id);
    if (rest == 0) return;
    final kind = rest > 0 ? 'expense' : 'income';
    final cat = await _forgivenCategory(debt.jarId, kind, locale);
    await repo.addIncomeExpense(jarId: debt.jarId, kind: kind, accountId: debt.id, currency: debt.currency,
        split: [(cat, rest.abs())], date: date, note: locale == 'en' ? 'Forgiven' : 'Condonado');
  }

  Future<String> _forgivenCategory(String jarId, String kind, String locale) async {
    final name = locale == 'en' ? 'Forgiven debts' : 'Deudas perdonadas';
    final found = await (db.select(db.categories)
          ..where((c) => c.jarId.equals(jarId) & c.kind.equals(kind) & c.name.equals(name) & c.parentId.isNull() & c.deletedAt.isNull()))
        .getSingleOrNull();
    return found?.id ?? await repo.createCategory(jarId: jarId, kind: kind, name: name, icon: 'handshake', color: 2);
  }

  Future<void> setDueDate(String accountId, String? date) => (db.update(db.accounts)..where((a) => a.id.equals(accountId)))
      .write(AccountsCompanion(dueDate: Value(date), updatedAt: Value(nowMs())));

  /// Cambia el nombre de la persona (las deudas conservan su concepto).
  Future<void> renameContact(String contactId, String name, String locale) =>
      (db.update(db.contacts)..where((c) => c.id.equals(contactId))).write(ContactsCompanion(name: Value(name.trim()), updatedAt: Value(nowMs())));

  /// Fecha desde la que se debe lo pendiente: el primer movimiento después de la última vez que estuvo a cero.
  Future<String?> outstandingSince(String accountId) async {
    final rows = await db.customSelect(
      '''
      SELECT t.date AS d, SUM(l.amount_minor) AS v FROM transaction_lines l JOIN transactions t ON t.id = l.transaction_id
      WHERE l.account_id = ? AND t.deleted_at IS NULL AND l.deleted_at IS NULL AND t.status = 'paid'
      GROUP BY t.date ORDER BY t.date
      ''',
      variables: [Variable.withString(accountId)],
    ).get();
    var running = 0;
    String? since;
    for (final r in rows) {
      final before = running;
      running += r.read<int>('v');
      if (before == 0 && running != 0) since = r.read<String>('d');
      if (running == 0) since = null;
    }
    return since;
  }

  /// Coste de oportunidad: la cuenta de la que salió la mayor parte de lo prestado y su TAE, si es remunerada.
  Future<(String accountName, double apy)?> opportunitySource(String receivableId) async {
    final from = await lentFrom(receivableId);
    if (from.isEmpty) return null;
    final main = (from.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first.key;
    final rules = await (db.select(db.interestRules)
          ..where((r) => r.accountId.equals(main) & r.deletedAt.isNull())
          ..orderBy([(r) => OrderingTerm.desc(r.validFrom)]))
        .get();
    final rule = rules.firstOrNull;
    if (rule == null || rule.rateType != 'apy') return null;
    final rate = double.tryParse(rule.rate.replaceAll(',', '.'));
    if (rate == null || rate <= 0) return null;
    final acc = await (db.select(db.accounts)..where((a) => a.id.equals(main))).getSingle();
    return (acc.name, rate);
  }

  /// La cuenta de la que salió (o a la que llegó) la mayor parte de la deuda: la que se propone al devolverla o al
  /// añadir más. Solo cuentas normales que sigan existiendo.
  Future<String?> originAccount(Account debt) async {
    final out = debt.subtype == 'receivable';
    final rows = await db.customSelect(
      '''
      SELECT o.account_id AS a, SUM(ABS(o.amount_minor)) AS v FROM transaction_lines l
      JOIN transactions t ON t.id = l.transaction_id
      JOIN transaction_lines o ON o.transaction_id = t.id AND o.id <> l.id AND o.account_id IS NOT NULL AND o.deleted_at IS NULL
      JOIN accounts a ON a.id = o.account_id AND a.deleted_at IS NULL AND a.subtype NOT IN ('receivable', 'payable')
      WHERE l.account_id = ? AND l.amount_minor ${out ? '>' : '<'} 0 AND t.deleted_at IS NULL AND l.deleted_at IS NULL
      GROUP BY o.account_id ORDER BY v DESC LIMIT 1
      ''',
      variables: [Variable.withString(debt.id)],
    ).getSingleOrNull();
    return rows?.read<String>('a');
  }

  /// Desde qué cuentas salió lo prestado (para el coste de oportunidad).
  Future<Map<String, int>> lentFrom(String receivableId) async {
    final rows = await db.customSelect(
      '''
      SELECT o.account_id AS a, SUM(-o.amount_minor) AS v FROM transaction_lines l
      JOIN transactions t ON t.id = l.transaction_id
      JOIN transaction_lines o ON o.transaction_id = t.id AND o.id <> l.id AND o.account_id IS NOT NULL AND o.deleted_at IS NULL
      WHERE l.account_id = ? AND l.amount_minor > 0 AND t.deleted_at IS NULL AND l.deleted_at IS NULL AND t.status = 'paid'
      GROUP BY o.account_id
      ''',
      variables: [Variable.withString(receivableId)],
    ).get();
    return {for (final r in rows) r.read<String>('a'): r.read<int>('v')};
  }
}

/// Lo que hay con una persona o entidad: cada deuda por separado y el neto (lo que te debe menos lo que le debes).
class PersonDebt {
  final Contact contact;

  /// Todas sus deudas (cuentas «por cobrar» y «por pagar»), pendientes y saldadas.
  final List<AccountBalance> debts;
  const PersonDebt(this.contact, this.debts);

  /// Lo que me deben y lo que debo, por el signo del saldo de cada deuda (no por su tipo: un préstamo que me
  /// devolvieron de más cuenta como lo que debo).
  int get owedToMe => debts.where((b) => b.balanceMinor > 0).fold(0, (a, b) => a + b.balanceMinor);
  int get iOwe => -debts.where((b) => b.balanceMinor < 0).fold(0, (a, b) => a + b.balanceMinor);
  int get net => owedToMe - iOwe;
  bool get settled => debts.every((b) => b.balanceMinor == 0);

  /// Pendientes, primero las que vencen antes.
  List<AccountBalance> get open => debts.where((b) => b.balanceMinor != 0).toList()
    ..sort((a, b) => (a.account.dueDate ?? '9999').compareTo(b.account.dueDate ?? '9999'));
  List<AccountBalance> get closed => debts.where((b) => b.balanceMinor == 0).toList();

  /// La fecha límite más próxima de lo que sigue pendiente.
  String? get dueDate => (open.map((b) => b.account.dueDate).whereType<String>().toList()..sort()).firstOrNull;

  bool overdue(String today) => dueDate != null && dueDate!.compareTo(today) < 0;
}

/// Agrupa las deudas por persona; primero las que tienen algo pendiente (las vencidas antes).
List<PersonDebt> summarizeDebts(List<Contact> contacts, List<AccountBalance> accounts) {
  final out = <PersonDebt>[];
  for (final c in contacts) {
    final mine = accounts.where((b) => b.account.counterpartyId == c.id && Debts.isDebt(b.account)).toList();
    if (mine.isEmpty) continue;
    out.add(PersonDebt(c, mine));
  }
  final today = dateKey(DateTime.now());
  int rank(PersonDebt d) => d.settled ? 2 : (d.overdue(today) ? 0 : 1);
  out.sort((a, b) {
    final r = rank(a).compareTo(rank(b));
    if (r != 0) return r;
    final da = a.dueDate ?? '9999', db = b.dueDate ?? '9999';
    final d = da.compareTo(db);
    return d != 0 ? d : a.contact.name.toLowerCase().compareTo(b.contact.name.toLowerCase());
  });
  return out;
}
