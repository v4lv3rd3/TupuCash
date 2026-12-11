import 'dart:math' show min;
import 'dart:convert';

import 'package:drift/drift.dart';

import '../core/ids.dart';
import 'db.dart';
import 'recurring.dart';
import 'seed.dart';

/// Cuenta con su saldo calculado (los saldos nunca se guardan).
class AccountBalance {
  final Account account;
  final int balanceMinor;
  const AccountBalance(this.account, this.balanceMinor);
}

/// Una transacción lista para mostrar en listas.
class TxnView {
  final Txn txn;
  final List<TxnLine> lines;
  final Category? category;
  final Category? parentCategory;
  final Account? account;
  final Account? toAccount;

  const TxnView(this.txn, this.lines, this.category, this.parentCategory, this.account, this.toAccount);

  /// Importe con signo desde el punto de vista del usuario: gasto negativo, ingreso positivo,
  /// transferencia positiva (se muestra neutra).
  int get displayMinor {
    switch (txn.kind) {
      case 'transfer':
        return lines.where((l) => l.accountId != null && l.amountMinor > 0).fold(0, (a, l) => a + l.amountMinor);
      default:
        return lines.where((l) => l.accountId != null).fold(0, (a, l) => a + l.amountMinor);
    }
  }

  String get currency => lines.firstWhere((l) => l.accountId != null, orElse: () => lines.first).currency;
}

class Repository {
  final AppDatabase db;
  Repository(this.db);

  // ───────────────────────── Huchas ─────────────────────────

  /// Crea la hucha inicial si no hay ninguna. Devuelve el id de la primera hucha.
  Future<String> ensureDefaultJar(String locale) async {
    final existing = await (db.select(db.jars)..where((j) => j.deletedAt.isNull())).get();
    if (existing.isNotEmpty) return existing.first.id;
    return createJar('Personal', locale: locale, color: 0); // la primera, en verde (color por defecto)
  }

  /// [seed]: crea las cuentas y categorías genéricas (false al importar). Las de sistema se crean siempre.
  Future<String> createJar(String name,
      {required String locale, String currency = 'EUR', int? color, bool seed = true}) async {
    final jarId = newId();
    final now = nowMs();
    // Sin color indicado: el primero que no use otra hucha (es el acento de la app mientras se usa).
    if (color == null) {
      final used = {for (final j in await (db.select(db.jars)..where((j) => j.deletedAt.isNull())).get()) j.color % 8};
      color = List.generate(6, (i) => i).firstWhere((i) => !used.contains(i), orElse: () => 0);
    }
    await db.transaction(() async {
      await db.into(db.jars).insert(JarsCompanion.insert(
            id: jarId, createdAt: now, updatedAt: now, name: name,
            baseCurrency: Value(currency), color: Value(color!),
          ));
      var order = 0;
      for (final (icon, es, en) in seed ? accountSeed : const <(String, String, String)>[]) {
        await db.into(db.accounts).insert(AccountsCompanion.insert(
              id: newId(), createdAt: now, updatedAt: now, jarId: jarId,
              name: locale == 'en' ? en : es, icon: Value(icon), currency: Value(currency),
              sortOrder: Value(order++),
            ));
      }
      Future<void> seedCats(List<SeedCategory> list, String kind) async {
        var i = 0;
        for (final c in list) {
          final id = newId();
          await db.into(db.categories).insert(CategoriesCompanion.insert(
                id: id, createdAt: now, updatedAt: now, jarId: jarId, kind: kind,
                name: c.name(locale), icon: Value(c.icon), color: Value(c.color), sortOrder: Value(i++),
              ));
          var j = 0;
          for (final (es, en, icon) in c.subs) {
            await db.into(db.categories).insert(CategoriesCompanion.insert(
                  id: newId(), createdAt: now, updatedAt: now, jarId: jarId, kind: kind, parentId: Value(id),
                  name: locale == 'en' ? en : es, icon: Value(icon), color: Value(c.color), sortOrder: Value(j++),
                ));
          }
        }
      }

      if (seed) {
        await seedCats(expenseSeed, 'expense');
        await seedCats(incomeSeed, 'income');
      }
      for (final (key, es, en) in systemCategories) {
        await db.into(db.categories).insert(CategoriesCompanion.insert(
              id: newId(), createdAt: now, updatedAt: now, jarId: jarId, kind: 'system',
              name: locale == 'en' ? en : es, systemKey: Value(key),
            ));
      }
    });
    await ensureSections(jarId, locale);
    return jarId;
  }

  Stream<List<Jar>> watchJars() =>
      (db.select(db.jars)..where((j) => j.deletedAt.isNull())..orderBy([(j) => OrderingTerm.asc(j.createdAt)])).watch();

  /// Dinero que ha entrado (+) o salido (−) de una cuenta entre [fromExcl] y [toIncl], sin contar valoraciones ni
  /// ajustes de saldo: lo aportado o retirado, para separar la rentabilidad de la variación del saldo.
  Future<int> netFlowsMinor(String accountId, String fromExcl, String toIncl) async {
    final r = await db.customSelect(
      '''
      SELECT COALESCE(SUM(l.amount_minor), 0) AS v FROM transaction_lines l JOIN transactions t ON t.id = l.transaction_id
      WHERE l.account_id = ? AND t.deleted_at IS NULL AND l.deleted_at IS NULL AND t.status = 'paid'
        AND t.date > ? AND t.date <= ? AND t.kind NOT IN ('revaluation', 'adjustment')
      ''',
      variables: [Variable.withString(accountId), Variable.withString(fromExcl), Variable.withString(toIncl)],
    ).getSingle();
    return r.read<int>('v');
  }

  /// Color de la hucha. Es **tuyo** (ajuste `jarColor:<hucha>`, viaja entre tus dispositivos): en una hucha compartida
  /// cada miembro la ve con el suyo. Con [shared] en falso también pasa a ser el color de partida de la hucha.
  Future<void> setJarColor(String jarId, int color, {bool shared = false}) async {
    await setPref('jarColor:$jarId', '$color');
    if (!shared) {
      await (db.update(db.jars)..where((j) => j.id.equals(jarId))).write(JarsCompanion(color: Value(color), updatedAt: Value(nowMs())));
    }
  }

  /// Tu color para la hucha (o el suyo de partida).
  Future<int?> jarColor(String jarId) async {
    final mine = int.tryParse((await (db.select(db.prefs)..where((p) => p.key.equals('jarColor:$jarId'))).getSingleOrNull())?.value ?? '');
    return mine ?? (await (db.select(db.jars)..where((j) => j.id.equals(jarId))).getSingleOrNull())?.color;
  }

  Future<void> renameJar(String jarId, String name) => (db.update(db.jars)..where((j) => j.id.equals(jarId)))
      .write(JarsCompanion(name: Value(name), updatedAt: Value(nowMs())));

  /// Borra de verdad una hucha y todo lo suyo (la de prácticas de las guías: no deja rastro ni va a la papelera).
  Future<void> purgeJar(String jarId) async {
    await db.transaction(() async {
      for (final t in db.allTables) {
        final name = t.actualTableName;
        if (name == 'jars' || name == 'prefs') continue;
        final cols = (await db.customSelect('PRAGMA table_info("$name")').get()).map((r) => r.read<String>('name'));
        if (cols.contains('jar_id')) await db.customStatement('DELETE FROM "$name" WHERE jar_id = ?', [jarId]);
      }
      await db.customStatement('DELETE FROM jars WHERE id = ?', [jarId]);
      await db.customStatement('DELETE FROM prefs WHERE key IN (?, ?)', ['lastAccount:$jarId', 'defaultAccount:$jarId']);
    });
    db.notifyUpdates({for (final t in db.allTables) TableUpdate.onTable(t)});
  }

  /// Borra (lógicamente) una hucha y todo su contenido.
  Future<void> deleteJar(String jarId) async {
    final now = nowMs();
    await db.transaction(() async {
      for (final table in ['transaction_lines', 'transactions', 'categories', 'accounts', 'sections', 'schedules', 'interest_rules', 'budget_items']) {
        await db.customUpdate('UPDATE $table SET deleted_at = ?, updated_at = ? WHERE jar_id = ? AND deleted_at IS NULL',
            variables: [Variable.withInt(now), Variable.withInt(now), Variable.withString(jarId)],
            updates: {db.txnLines, db.txns, db.categories, db.accounts, db.sections, db.schedules, db.interestRules, db.budgetItems});
      }
      await (db.update(db.jars)..where((j) => j.id.equals(jarId)))
          .write(JarsCompanion(deletedAt: Value(now), updatedAt: Value(now)));
    });
  }

  /// Hucha sin nada propio: ni movimientos (tampoco saldos iniciales), ni programados, ni presupuesto,
  /// ni intereses. Las cuentas y categorías de serie no cuentan.
  Future<bool> isJarEmpty(String jarId) async {
    final r = await db.customSelect(
      '''
      SELECT (SELECT COUNT(*) FROM transactions WHERE jar_id = ?1 AND deleted_at IS NULL)
           + (SELECT COUNT(*) FROM schedules WHERE jar_id = ?1 AND deleted_at IS NULL)
           + (SELECT COUNT(*) FROM budget_items WHERE jar_id = ?1 AND deleted_at IS NULL)
           + (SELECT COUNT(*) FROM interest_rules WHERE jar_id = ?1 AND deleted_at IS NULL) AS n
      ''',
      variables: [Variable.withString(jarId)],
    ).getSingle();
    return r.read<int>('n') == 0;
  }

  Map<String, dynamic> _settings(Jar jar) {
    try {
      return (jsonDecode(jar.settings) as Map).cast<String, dynamic>();
    } catch (_) {
      return {};
    }
  }

  // ───────────── Inversión como gasto (SPEC §11, por hucha) ─────────────

  static const investmentCategoryId = 'virtual:investment';

  /// Ajuste de la hucha «Contar las aportaciones a inversión como gasto» (por defecto, no).
  bool investmentAsExpenseOf(Jar jar) => _settings(jar)['investment_as_expense'] == true;

  Future<bool> investmentAsExpense(String jarId) async =>
      investmentAsExpenseOf(await (db.select(db.jars)..where((j) => j.id.equals(jarId))).getSingle());

  Future<void> setInvestmentAsExpense(String jarId, bool v) async {
    final jar = await (db.select(db.jars)..where((j) => j.id.equals(jarId))).getSingle();
    final st = _settings(jar)..['investment_as_expense'] = v;
    await (db.update(db.jars)..where((j) => j.id.equals(jarId))).write(JarsCompanion(settings: Value(jsonEncode(st)), updatedAt: Value(nowMs())));
  }

  /// Categoría virtual «Inversión» (no se guarda): para mostrar las aportaciones como gasto.
  static Category investmentCategory(String jarId, String name) => Category(
        id: investmentCategoryId, createdAt: 0, createdBy: 'local', updatedAt: 0, updatedBy: 'local', clock: '{}', jarId: jarId,
        kind: 'expense', name: name, icon: 'chart', color: 3, sortOrder: 9999, systemKey: 'investment');

  /// Lo aportado desde cuentas corrientes a inversión, cripto u otros activos (no deudas) entre dos fechas,
  /// en moneda de la hucha. Por día, para poder repartirlo en meses.
  Future<Map<String, int>> investedByDate(String jarId, String from, String to) async {
    final rows = await db.customSelect(
      '''
      SELECT t.date AS d, SUM(l.base_minor) AS v FROM transaction_lines l
      JOIN transactions t ON t.id = l.transaction_id
      JOIN accounts a ON a.id = l.account_id
      WHERE t.jar_id = ? AND t.kind = 'transfer' AND l.amount_minor > 0 AND t.deleted_at IS NULL AND l.deleted_at IS NULL
        AND t.status = 'paid' AND t.date BETWEEN ? AND ?
        AND a."group" IN ('investment', 'crypto', 'asset') AND a.subtype NOT IN ('receivable', 'payable')
        AND EXISTS (SELECT 1 FROM transaction_lines o JOIN accounts oa ON oa.id = o.account_id
                    WHERE o.transaction_id = t.id AND o.amount_minor < 0 AND o.deleted_at IS NULL AND oa."group" = 'available')
      GROUP BY t.date
      ''',
      variables: [Variable.withString(jarId), Variable.withString(from), Variable.withString(to)],
    ).get();
    return {for (final r in rows) r.read<String>('d'): r.read<int>('v')};
  }

  /// Tipos de cambio de la hucha: unidades de cada moneda por 1 unidad de la moneda principal.
  Map<String, double> ratesOf(Jar jar) =>
      {for (final e in ((_settings(jar)['rates'] as Map?) ?? {}).entries) e.key as String: (e.value as num).toDouble()};

  /// Ajuste suelto de la hucha (JSON `settings`).
  Object? jarSetting(Jar jar, String key) => _settings(jar)[key];

  Future<void> setJarSetting(String jarId, String key, Object? value) async {
    final jar = await (db.select(db.jars)..where((j) => j.id.equals(jarId))).getSingle();
    final st = _settings(jar)..[key] = value;
    await (db.update(db.jars)..where((j) => j.id.equals(jarId))).write(JarsCompanion(settings: Value(jsonEncode(st)), updatedAt: Value(nowMs())));
  }

  Future<void> setRates(String jarId, Map<String, double> rates) async {
    final jar = await (db.select(db.jars)..where((j) => j.id.equals(jarId))).getSingle();
    final st = _settings(jar)..['rates'] = {...ratesOf(jar), ...rates};
    await (db.update(db.jars)..where((j) => j.id.equals(jarId)))
        .write(JarsCompanion(settings: Value(jsonEncode(st)), updatedAt: Value(nowMs())));
  }

  // ───────────────────────── Secciones de Saldo ─────────────────────────

  static const defaultSections = <(String group, String es, String en)>[
    ('available', 'Cuentas corrientes', 'Current accounts'),
    ('investment', 'Inversión', 'Investments'),
    ('crypto', 'Cripto', 'Crypto'),
    ('asset', 'Otros activos', 'Other assets'),
    ('credit_card', 'Tarjetas de crédito', 'Credit cards'),
    ('liability', 'Pasivos', 'Liabilities'),
  ];

  /// Crea las secciones por defecto de la hucha si aún no tiene ninguna.
  Future<void> ensureSections(String jarId, String locale) async {
    final existing = await (db.select(db.sections)..where((x) => x.jarId.equals(jarId) & x.deletedAt.isNull())).get();
    if (existing.isNotEmpty) return;
    final now = nowMs();
    var i = 0;
    for (final (group, es, en) in defaultSections) {
      await db.into(db.sections).insert(SectionsCompanion.insert(
          id: newId(), createdAt: now, updatedAt: now, jarId: jarId, name: locale == 'en' ? en : es,
          groupKey: Value(group), sortOrder: Value(i++)));
    }
  }

  Stream<List<Section>> watchSections(String jarId) => (db.select(db.sections)
        ..where((x) => x.jarId.equals(jarId) & x.deletedAt.isNull())
        ..orderBy([(x) => OrderingTerm.asc(x.sortOrder)]))
      .watch();

  Future<String> createSection(String jarId, String name) async {
    final id = newId();
    final now = nowMs();
    final n = await (db.select(db.sections)..where((x) => x.jarId.equals(jarId))).get();
    await db.into(db.sections).insert(SectionsCompanion.insert(
        id: id, createdAt: now, updatedAt: now, jarId: jarId, name: name, sortOrder: Value(n.length)));
    return id;
  }

  Future<void> renameSection(String id, String name) => (db.update(db.sections)..where((x) => x.id.equals(id)))
      .write(SectionsCompanion(name: Value(name), updatedAt: Value(nowMs())));

  /// Borra una sección; sus cuentas vuelven a la sección por defecto de su tipo.
  Future<void> deleteSection(String id) async {
    final now = nowMs();
    await db.transaction(() async {
      await (db.update(db.accounts)..where((a) => a.sectionId.equals(id)))
          .write(AccountsCompanion(sectionId: const Value(null), updatedAt: Value(now)));
      await (db.update(db.sections)..where((x) => x.id.equals(id)))
          .write(SectionsCompanion(deletedAt: Value(now), updatedAt: Value(now)));
    });
  }

  Future<void> reorderSections(List<String> ids) async {
    final now = nowMs();
    await db.transaction(() async {
      for (var i = 0; i < ids.length; i++) {
        await (db.update(db.sections)..where((x) => x.id.equals(ids[i])))
            .write(SectionsCompanion(sortOrder: Value(i), updatedAt: Value(now)));
      }
    });
  }

  Future<void> reorderAccounts(List<String> ids) async {
    final now = nowMs();
    await db.transaction(() async {
      for (var i = 0; i < ids.length; i++) {
        await (db.update(db.accounts)..where((a) => a.id.equals(ids[i])))
            .write(AccountsCompanion(sortOrder: Value(i), updatedAt: Value(now)));
      }
    });
  }

  // ───────────────────────── Cuentas ─────────────────────────

  /// Movimientos (no borrados) que tocan la cuenta, sin contar el saldo inicial.
  Future<int> accountTxnCount(String accountId) async {
    final r = await db.customSelect(
      '''SELECT COUNT(DISTINCT t.id) AS n FROM transactions t JOIN transaction_lines l ON l.transaction_id = t.id
         WHERE l.account_id = ? AND t.deleted_at IS NULL AND l.deleted_at IS NULL AND t.kind NOT IN ('opening', 'revaluation') AND t.status = 'paid' ''',
      variables: [Variable.withString(accountId)],
    ).getSingle();
    return r.read<int>('n');
  }

  /// Borra la cuenta con todos sus movimientos (también las transferencias, que desaparecen de la otra cuenta),
  /// sus programados y su regla de interés.
  Future<void> deleteAccount(String accountId) async {
    final now = nowMs();
    final v = [Variable.withInt(now), Variable.withInt(now), Variable.withString(accountId)];
    await db.transaction(() async {
      const txIds = 'SELECT transaction_id FROM transaction_lines WHERE account_id = ?';
      await db.customUpdate(
          'UPDATE transaction_lines SET deleted_at = ?, updated_at = ? WHERE deleted_at IS NULL AND transaction_id IN ($txIds)',
          updates: {db.txnLines}, variables: v);
      await db.customUpdate('UPDATE transactions SET deleted_at = ?, updated_at = ? WHERE deleted_at IS NULL AND id IN ($txIds)',
          updates: {db.txns}, variables: v);
      await db.customUpdate(
          'UPDATE schedules SET deleted_at = ?, updated_at = ? WHERE deleted_at IS NULL AND (account_id = ? OR to_account_id = ?)',
          updates: {db.schedules}, variables: [...v, Variable.withString(accountId)]);
      await db.customUpdate('UPDATE interest_rules SET deleted_at = ?, updated_at = ? WHERE deleted_at IS NULL AND account_id = ?',
          updates: {db.interestRules}, variables: v);
      await db.customUpdate('UPDATE accounts SET deleted_at = ?, updated_at = ? WHERE id = ?', updates: {db.accounts}, variables: v);
    });
  }

  Future<void> updateAccount(String id,
      {String? name, String? description, String? group, String? icon, bool? hidden, Value<String?> sectionId = const Value.absent()}) =>
      (db.update(db.accounts)..where((a) => a.id.equals(id))).write(AccountsCompanion(
        name: name == null ? const Value.absent() : Value(name),
        description: description == null ? const Value.absent() : Value(description),
        group: group == null ? const Value.absent() : Value(group),
        icon: icon == null ? const Value.absent() : Value(icon),
        hidden: hidden == null ? const Value.absent() : Value(hidden),
        sectionId: sectionId,
        updatedAt: Value(nowMs()),
      ));

  /// Cambia el saldo inicial de una cuenta en [diff] (crea el saldo inicial si no tiene, el día de su
  /// primer movimiento). Sirve para cuadrar saldos sin que aparezca un «ajuste» como movimiento.
  /// [date]: fecha del saldo inicial si hay que crearlo y la cuenta no tiene movimientos (por defecto, hoy).
  Future<void> adjustOpening({required String jarId, required String accountId, required int diff, required String currency, String? date}) async {
    if (diff == 0) return;
    final rows = await db.customSelect(
      '''
      SELECT t.id AS tid FROM transactions t JOIN transaction_lines l ON l.transaction_id = t.id
      WHERE t.kind = 'opening' AND l.account_id = ? AND t.deleted_at IS NULL LIMIT 1
      ''',
      variables: [Variable.withString(accountId)],
    ).get();
    if (rows.isEmpty) {
      final first = await db.customSelect(
        '''
        SELECT MIN(t.date) AS d FROM transactions t JOIN transaction_lines l ON l.transaction_id = t.id
        WHERE l.account_id = ? AND t.deleted_at IS NULL
        ''',
        variables: [Variable.withString(accountId)],
      ).getSingle();
      await _systemTxn(jarId: jarId, accountId: accountId, amountMinor: diff, currency: currency,
          systemKey: 'opening', kind: 'opening', date: first.read<String?>('d') ?? date ?? dateKey(DateTime.now()));
      return;
    }
    final tid = rows.first.read<String>('tid');
    final now = nowMs();
    await db.transaction(() async {
      for (final l in await (db.select(db.txnLines)..where((l) => l.transactionId.equals(tid))).get()) {
        final sign = l.accountId != null ? 1 : -1;
        await (db.update(db.txnLines)..where((x) => x.id.equals(l.id))).write(TxnLinesCompanion(
            amountMinor: Value(l.amountMinor + sign * diff), baseMinor: Value(l.baseMinor + sign * diff), updatedAt: Value(now)));
      }
    });
  }

  /// Movimientos de una cuenta (más recientes primero).
  Stream<List<TxnView>> watchAccountTxns(String accountId, {int limit = 300}) {
    final q = db.customSelect(
      '''
      SELECT DISTINCT t.id AS id FROM transactions t JOIN transaction_lines l ON l.transaction_id = t.id
      WHERE l.account_id = ? AND t.deleted_at IS NULL AND l.deleted_at IS NULL AND t.kind NOT IN ('opening', 'revaluation')
      ORDER BY t.date DESC, COALESCE(t.time, strftime('%H:%M', t.created_at / 1000, 'unixepoch', 'localtime')) DESC, t.created_at DESC LIMIT ?
      ''',
      variables: [Variable.withString(accountId), Variable.withInt(limit)],
      readsFrom: {db.txns, db.txnLines},
    );
    return q.watch().asyncMap((rows) async {
      final ids = rows.map((r) => r.read<String>('id')).toList();
      final txns = await (db.select(db.txns)..where((t) => t.id.isIn(ids))).get();
      txns.sort((a, b) => b.date.compareTo(a.date) != 0 ? b.date.compareTo(a.date) : b.createdAt.compareTo(a.createdAt));
      return _views(txns);
    });
  }


  Stream<List<AccountBalance>> watchAccounts(String jarId) {
    final query = db.customSelect(
      '''
      SELECT a.id AS id, COALESCE(SUM(CASE WHEN t.id IS NOT NULL THEN l.amount_minor END), 0) AS balance
      FROM accounts a
      LEFT JOIN transaction_lines l ON l.account_id = a.id AND l.deleted_at IS NULL
      LEFT JOIN transactions t ON t.id = l.transaction_id AND t.deleted_at IS NULL AND t.status = 'paid'
      WHERE a.jar_id = ? AND a.deleted_at IS NULL
      GROUP BY a.id
      ''',
      variables: [Variable.withString(jarId)],
      readsFrom: {db.accounts, db.txnLines, db.txns},
    );
    return query.watch().asyncMap((rows) async {
      final balances = {for (final r in rows) r.read<String>('id'): r.read<int>('balance')};
      final accounts = await (db.select(db.accounts)
            ..where((a) => a.jarId.equals(jarId) & a.deletedAt.isNull())
            ..orderBy([(a) => OrderingTerm.asc(a.sortOrder), (a) => OrderingTerm.asc(a.createdAt)]))
          .get();
      return [for (final a in accounts) AccountBalance(a, balances[a.id] ?? 0)];
    });
  }

  Future<String> createAccount({
    required String jarId,
    required String name,
    required String group,
    required String currency,
    String icon = 'bank',
    int openingMinor = 0,
    required String locale,
  }) async {
    final id = newId();
    final now = nowMs();
    await db.transaction(() async {
      final count = await (db.select(db.accounts)..where((a) => a.jarId.equals(jarId))).get();
      await db.into(db.accounts).insert(AccountsCompanion.insert(
            id: id, createdAt: now, updatedAt: now, jarId: jarId, name: name, group: Value(group),
            currency: Value(currency), icon: Value(icon), sortOrder: Value(count.length),
          ));
      if (openingMinor != 0) {
        await _systemTxn(jarId: jarId, accountId: id, amountMinor: openingMinor, currency: currency,
            systemKey: 'opening', kind: 'opening', date: dateKey(DateTime.now()));
      }
    });
    return id;
  }

  /// Ajuste de saldo: fija el saldo real y genera la transacción de diferencia.
  Future<void> adjustBalance({required String jarId, required String accountId, required int targetMinor,
      required int currentMinor, required String currency}) async {
    final diff = targetMinor - currentMinor;
    if (diff == 0) return;
    await _systemTxn(jarId: jarId, accountId: accountId, amountMinor: diff, currency: currency,
        systemKey: 'adjustment', kind: 'adjustment', date: dateKey(DateTime.now()));
  }

  Future<void> _systemTxn({required String jarId, required String accountId, required int amountMinor,
      required String currency, required String systemKey, required String kind, required String date}) async {
    final cat = await (db.select(db.categories)
          ..where((c) => c.jarId.equals(jarId) & c.systemKey.equals(systemKey)))
        .getSingle();
    final txnId = newId();
    final now = nowMs();
    await db.into(db.txns).insert(TxnsCompanion.insert(
        id: txnId, createdAt: now, updatedAt: now, jarId: jarId, date: date, kind: kind));
    await db.into(db.txnLines).insert(TxnLinesCompanion.insert(
        id: newId(), createdAt: now, updatedAt: now, jarId: jarId, transactionId: txnId,
        accountId: Value(accountId), amountMinor: amountMinor, currency: Value(currency), baseMinor: amountMinor));
    await db.into(db.txnLines).insert(TxnLinesCompanion.insert(
        id: newId(), createdAt: now, updatedAt: now, jarId: jarId, transactionId: txnId,
        categoryId: Value(cat.id), amountMinor: -amountMinor, currency: Value(currency), baseMinor: -amountMinor,
        sort: const Value(1)));
  }

  // ───────────────────────── Categorías ─────────────────────────

  Stream<List<Category>> watchCategories(String jarId) => (db.select(db.categories)
        ..where((c) => c.jarId.equals(jarId) & c.deletedAt.isNull() & c.archivedAt.isNull())
        ..orderBy([(c) => OrderingTerm.asc(c.sortOrder), (c) => OrderingTerm.asc(c.name)]))
      .watch();

  /// Cuenta que se propone al apuntar con esta categoría (null: ninguna propia).
  Future<void> setCategoryAccount(String categoryId, String? accountId) => (db.update(db.categories)..where((c) => c.id.equals(categoryId)))
      .write(CategoriesCompanion(defaultAccountId: Value(accountId), updatedAt: Value(nowMs())));

  Future<String> createCategory({required String jarId, required String kind, required String name,
      String? parentId, String icon = 'dots', int color = 6}) async {
    final id = newId();
    final now = nowMs();
    await db.into(db.categories).insert(CategoriesCompanion.insert(
        id: id, createdAt: now, updatedAt: now, jarId: jarId, kind: kind, name: name,
        parentId: Value(parentId), icon: Value(icon), color: Value(color), sortOrder: const Value(999)));
    return id;
  }

  /// Todas las categorías (incluidas las archivadas) para la pantalla de gestión.
  Stream<List<Category>> watchAllCategories(String jarId) => (db.select(db.categories)
        ..where((c) => c.jarId.equals(jarId) & c.deletedAt.isNull() & c.kind.equals('system').not())
        ..orderBy([(c) => OrderingTerm.asc(c.sortOrder), (c) => OrderingTerm.asc(c.name)]))
      .watch();

  /// Número de movimientos por categoría.
  Stream<Map<String, int>> watchCategoryUsage(String jarId) => db.customSelect(
        '''
        SELECT l.category_id AS c, COUNT(*) AS n FROM transaction_lines l JOIN transactions t ON t.id = l.transaction_id
        WHERE t.jar_id = ? AND t.deleted_at IS NULL AND l.deleted_at IS NULL AND l.category_id IS NOT NULL
        GROUP BY l.category_id
        ''',
        variables: [Variable.withString(jarId)],
        readsFrom: {db.txnLines, db.txns},
      ).watch().map((rows) => {for (final r in rows) r.read<String>('c'): r.read<int>('n')});

  Future<void> updateCategory(String id, {String? name, String? icon, int? color, Value<String?> parentId = const Value.absent()}) =>
      (db.update(db.categories)..where((c) => c.id.equals(id))).write(CategoriesCompanion(
        name: name == null ? const Value.absent() : Value(name),
        icon: icon == null ? const Value.absent() : Value(icon),
        color: color == null ? const Value.absent() : Value(color),
        parentId: parentId,
        updatedAt: Value(nowMs()),
      ));

  Future<void> setCategoryArchived(String id, bool archived) => (db.update(db.categories)..where((c) => c.id.equals(id)))
      .write(CategoriesCompanion(archivedAt: Value(archived ? nowMs() : null), updatedAt: Value(nowMs())));

  Future<void> reorderCategories(List<String> ids) async {
    final now = nowMs();
    await db.transaction(() async {
      for (var i = 0; i < ids.length; i++) {
        await (db.update(db.categories)..where((c) => c.id.equals(ids[i])))
            .write(CategoriesCompanion(sortOrder: Value(i), updatedAt: Value(now)));
      }
    });
  }

  /// Borra una categoría (y sus subcategorías) pasando todos sus movimientos, programados y
  /// reglas de interés a [moveToId]. Nada se pierde.
  Future<void> deleteCategory(String id, {required String moveToId}) async {
    final now = nowMs();
    await db.transaction(() async {
      final children = await (db.select(db.categories)..where((c) => c.parentId.equals(id))).get();
      final ids = [id, ...children.map((c) => c.id)];
      assert(!ids.contains(moveToId));
      await (db.update(db.txnLines)..where((l) => l.categoryId.isIn(ids)))
          .write(TxnLinesCompanion(categoryId: Value(moveToId), updatedAt: Value(now)));
      await (db.update(db.schedules)..where((x) => x.categoryId.isIn(ids)))
          .write(SchedulesCompanion(categoryId: Value(moveToId), updatedAt: Value(now)));
      await (db.update(db.interestRules)..where((x) => x.incomeCategoryId.isIn(ids)))
          .write(InterestRulesCompanion(incomeCategoryId: Value(moveToId), updatedAt: Value(now)));
      await (db.update(db.categories)..where((c) => c.id.isIn(ids)))
          .write(CategoriesCompanion(deletedAt: Value(now), updatedAt: Value(now)));
    });
  }

  /// Categorías usadas más recientemente (para la fila de favoritas de la entrada rápida).
  Future<List<String>> recentCategoryIds(String jarId, String kind, {int limit = 6}) async {
    final rows = await db.customSelect(
      '''
      WITH recent AS (
        SELECT id, created_at FROM transactions WHERE jar_id = ? AND deleted_at IS NULL ORDER BY created_at DESC LIMIT 600
      )
      SELECT l.category_id AS cid, MAX(t.created_at) AS last
      FROM recent t
      JOIN transaction_lines l ON l.transaction_id = t.id
      JOIN categories c ON c.id = l.category_id
      WHERE l.deleted_at IS NULL AND c.kind = ?
      GROUP BY l.category_id ORDER BY last DESC LIMIT ?
      ''',
      variables: [Variable.withString(jarId), Variable.withString(kind), Variable.withInt(limit)],
      readsFrom: {db.txnLines, db.txns, db.categories},
    ).get();
    return [for (final r in rows) r.read<String>('cid')];
  }

  // ───────────────────────── Transacciones ─────────────────────────

  /// Gasto o ingreso simple (o con split si se pasan varias categorías).
  Future<String> addIncomeExpense({
    required String jarId,
    required String kind, // expense | income
    required String accountId,
    required String currency,
    required List<(String categoryId, int amountMinor)> split,
    required String date,
    String? time,
    String note = '',
    String status = 'paid',
  }) async {
    assert(kind == 'expense' || kind == 'income');
    final total = split.fold<int>(0, (a, s) => a + s.$2);
    final sign = kind == 'expense' ? -1 : 1;
    final txnId = newId();
    final now = nowMs();
    await db.transaction(() async {
      await db.into(db.txns).insert(TxnsCompanion.insert(
          id: txnId, createdAt: now, updatedAt: now, jarId: jarId, date: date, time: Value(time), kind: kind,
          note: Value(note), status: Value(status)));
      await db.into(db.txnLines).insert(TxnLinesCompanion.insert(
          id: newId(), createdAt: now, updatedAt: now, jarId: jarId, transactionId: txnId,
          accountId: Value(accountId), amountMinor: sign * total, currency: Value(currency), baseMinor: sign * total));
      var i = 1;
      for (final (cid, amount) in split) {
        await db.into(db.txnLines).insert(TxnLinesCompanion.insert(
            id: newId(), createdAt: now, updatedAt: now, jarId: jarId, transactionId: txnId,
            categoryId: Value(cid), amountMinor: -sign * amount, currency: Value(currency),
            baseMinor: -sign * amount, sort: Value(i++)));
      }
    });
    return txnId;
  }

  Future<String> addTransfer({
    required String jarId,
    required String fromAccountId,
    required String toAccountId,
    required int amountMinor,
    int? toAmountMinor,
    required String currency,
    String? toCurrency,
    required String date,
    String? time,
    String note = '',
  }) async {
    final txnId = newId();
    final now = nowMs();
    await db.transaction(() async {
      await db.into(db.txns).insert(TxnsCompanion.insert(
          id: txnId, createdAt: now, updatedAt: now, jarId: jarId, date: date, time: Value(time), kind: 'transfer', note: Value(note)));
      await db.into(db.txnLines).insert(TxnLinesCompanion.insert(
          id: newId(), createdAt: now, updatedAt: now, jarId: jarId, transactionId: txnId,
          accountId: Value(fromAccountId), amountMinor: -amountMinor, currency: Value(currency),
          baseMinor: -amountMinor));
      await db.into(db.txnLines).insert(TxnLinesCompanion.insert(
          id: newId(), createdAt: now, updatedAt: now, jarId: jarId, transactionId: txnId,
          accountId: Value(toAccountId), amountMinor: toAmountMinor ?? amountMinor,
          currency: Value(toCurrency ?? currency), baseMinor: amountMinor, sort: const Value(1)));
    });
    return txnId;
  }

  /// Edita un gasto, ingreso o transferencia sin cambiar su id: se reescriben cabecera y líneas.
  /// Las unidades de un fondo (si las tenía) se recalculan después al precio de su fecha.
  Future<void> updateTxn(
    String txnId, {
    required String kind, // expense | income | transfer
    required String accountId,
    String? toAccountId,
    String? categoryId,
    required int amountMinor,
    int? toAmountMinor,
    required String currency,
    String? toCurrency,
    required String date,
    // Sin pasar, la hora se queda como estaba (quien no la conoce no la borra).
    Value<String?> time = const Value.absent(),
    String note = '',
    List<(String categoryId, int amountMinor)>? split,
  }) async {
    final now = nowMs();
    final old = await (db.select(db.txns)..where((t) => t.id.equals(txnId))).getSingle();
    // Conciliado: se conserva por cuenta (si sigue siendo la misma).
    final oldAccountLines = await (db.select(db.txnLines)..where((l) => l.transactionId.equals(txnId) & l.deletedAt.isNull() & l.accountId.isNotNull())).get();
    final cleared = {for (final l in oldAccountLines) l.accountId!: l.cleared};
    await db.transaction(() async {
      await (db.update(db.txns)..where((t) => t.id.equals(txnId)))
          .write(TxnsCompanion(kind: Value(kind), date: Value(date), time: time, note: Value(note), updatedAt: Value(now)));
      // Las líneas que ya existen se editan en su sitio (mismo ID) y solo en lo que cambia; las que faltan llevan un
      // ID determinista y las que sobran van a la papelera. Así, si dos dispositivos editan el mismo movimiento (uno
      // la nota, otro el importe), al sincronizar se juntan campo a campo en vez de quedar líneas duplicadas.
      final desired = <({String? account, String? category, int amount, String cur, int base})>[];
      if (kind == 'transfer') {
        desired.add((account: accountId, category: null, amount: -amountMinor, cur: currency, base: -amountMinor));
        desired.add((account: toAccountId, category: null, amount: toAmountMinor ?? amountMinor, cur: toCurrency ?? currency, base: amountMinor));
      } else {
        final sign = kind == 'expense' ? -1 : 1;
        final parts = split ?? [(categoryId!, amountMinor)];
        final total = parts.fold(0, (a, p) => a + p.$2);
        desired.add((account: accountId, category: null, amount: sign * total, cur: currency, base: sign * total));
        for (final p in parts) {
          desired.add((account: null, category: p.$1, amount: -sign * p.$2, cur: currency, base: -sign * p.$2));
        }
      }
      final existing = await (db.select(db.txnLines)
            ..where((l) => l.transactionId.equals(txnId) & l.deletedAt.isNull())
            ..orderBy([(l) => OrderingTerm.asc(l.sort), (l) => OrderingTerm.asc(l.id)]))
          .get();
      final usedIds = {for (final l in existing) l.id};
      for (var i = 0; i < desired.length; i++) {
        final d = desired[i];
        final clr = d.account != null && (cleared[d.account] ?? false);
        if (i < existing.length) {
          final e = existing[i];
          final sameAccount = e.accountId == d.account;
          // Unidades (fondos, cripto): si la cuenta y el importe no cambian, se conservan tal cual (no se recalculan).
          final keepUnits = sameAccount && e.amountMinor == d.amount;
          final changed = !sameAccount || e.categoryId != d.category || e.amountMinor != d.amount || e.currency != d.cur ||
              e.baseMinor != d.base || e.sort != i || (!sameAccount && e.cleared != clr) || (!keepUnits && (e.quantityMinor != null || e.assetId != null));
          if (!changed) continue;
          await (db.update(db.txnLines)..where((l) => l.id.equals(e.id))).write(TxnLinesCompanion(
                accountId: Value(d.account), categoryId: Value(d.category), amountMinor: Value(d.amount), currency: Value(d.cur),
                baseMinor: Value(d.base), sort: Value(i), updatedAt: Value(now),
                cleared: sameAccount ? const Value.absent() : Value(clr),
                quantityMinor: keepUnits ? const Value.absent() : const Value(null),
                assetId: keepUnits ? const Value.absent() : const Value(null),
              ));
        } else {
          var id = deterministicId(txnId, 'line$i');
          if (usedIds.contains(id)) id = newId();
          await db.into(db.txnLines).insert(
                TxnLinesCompanion.insert(
                  id: id, createdAt: now, updatedAt: now, jarId: old.jarId, transactionId: txnId,
                  accountId: Value(d.account), categoryId: Value(d.category), amountMinor: d.amount, currency: Value(d.cur), baseMinor: d.base,
                  sort: Value(i), cleared: Value(clr), deletedAt: const Value(null),
                ),
                mode: InsertMode.insertOrReplace,
              );
        }
      }
      for (final e in existing.skip(desired.length)) {
        await (db.update(db.txnLines)..where((l) => l.id.equals(e.id))).write(TxnLinesCompanion(deletedAt: Value(now), updatedAt: Value(now)));
      }
    });
  }

  /// Borrado lógico (se propaga por sync; recuperable desde la papelera).
  Future<void> deleteTxn(String txnId) async {
    await db.transaction(() async {
      // Solo las líneas vivas, con una marca de tiempo posterior a la de las ya borradas por ediciones: así deshacer
      // (o recuperar de la papelera) devuelve exactamente lo que había.
      final prev = await db.customSelect('SELECT MAX(deleted_at) AS m FROM transaction_lines WHERE transaction_id = ?',
          variables: [Variable.withString(txnId)]).getSingle();
      final m = prev.read<int?>('m') ?? 0;
      final now = nowMs() > m ? nowMs() : m + 1;
      await (db.update(db.txns)..where((t) => t.id.equals(txnId)))
          .write(TxnsCompanion(deletedAt: Value(now), updatedAt: Value(now)));
      await (db.update(db.txnLines)..where((l) => l.transactionId.equals(txnId) & l.deletedAt.isNull()))
          .write(TxnLinesCompanion(deletedAt: Value(now), updatedAt: Value(now)));
    });
  }

  /// Deshace un borrado: solo vuelven las líneas borradas en ese mismo momento (no las de ediciones anteriores,
  /// que también están marcadas como borradas y duplicarían el importe).
  Future<void> restoreTxn(String txnId) async {
    final now = nowMs();
    final t = await (db.select(db.txns)..where((t) => t.id.equals(txnId))).getSingleOrNull();
    if (t == null || t.deletedAt == null) return;
    await db.transaction(() async {
      await (db.update(db.txns)..where((x) => x.id.equals(txnId)))
          .write(TxnsCompanion(deletedAt: const Value(null), updatedAt: Value(now)));
      await (db.update(db.txnLines)..where((l) => l.transactionId.equals(txnId) & l.deletedAt.equals(t.deletedAt!)))
          .write(TxnLinesCompanion(deletedAt: const Value(null), updatedAt: Value(now)));
    });
  }

  /// Dentro de un día, por hora: la suya o, sin hora, la de cuando se apuntó.
  static final _dayTime = const CustomExpression<String>(
      "COALESCE(transactions.time, strftime('%H:%M', transactions.created_at / 1000, 'unixepoch', 'localtime'))");

  /// Movimientos de una hucha entre dos fechas (incluidas), más recientes primero.
  Stream<List<TxnView>> watchTxns(String jarId, String from, String to) {
    final q = db.select(db.txns)
      ..where((t) =>
          t.jarId.equals(jarId) & t.deletedAt.isNull() & t.date.isBetweenValues(from, to) & t.kind.isNotIn(const ['opening', 'revaluation']))
      ..orderBy([(t) => OrderingTerm.desc(t.date), (_) => OrderingTerm.desc(_dayTime), (t) => OrderingTerm.desc(t.createdAt)]);
    return q.watch().asyncMap((txns) => _views(txns));
  }

  /// Igual que [watchTxns] pero como lectura puntual (informes, cálculos).
  Future<List<TxnView>> txnsBetween(String jarId, String from, String to) async {
    final q = db.select(db.txns)
      ..where((t) =>
          t.jarId.equals(jarId) & t.deletedAt.isNull() & t.date.isBetweenValues(from, to) & t.kind.isNotIn(const ['opening', 'revaluation']))
      ..orderBy([(t) => OrderingTerm.desc(t.date), (_) => OrderingTerm.desc(_dayTime), (t) => OrderingTerm.desc(t.createdAt)]);
    return _views(await q.get());
  }

  Future<List<BudgetItem>> budgetItems(String jarId) =>
      (db.select(db.budgetItems)..where((b) => b.jarId.equals(jarId) & b.deletedAt.isNull())).get();

  /// Vistas para listas de unos movimientos ya leídos.
  Future<List<TxnView>> viewsOf(List<Txn> txns) => _views(txns);

  Future<List<TxnView>> _views(List<Txn> txns) async {
    if (txns.isEmpty) return const [];
    final ids = txns.map((t) => t.id).toList();
    // Por tandas: SQLite admite como mucho 32 766 valores en un «IN (…)» (informes de muchos años).
    final lines = <TxnLine>[];
    for (var i = 0; i < ids.length; i += 4000) {
      final part = ids.sublist(i, min(i + 4000, ids.length));
      lines.addAll(await (db.select(db.txnLines)
            ..where((l) => l.transactionId.isIn(part) & l.deletedAt.isNull())
            ..orderBy([(l) => OrderingTerm.asc(l.sort)]))
          .get());
    }
    final jarIds = txns.map((t) => t.jarId).toSet();
    final cats = {
      for (final c in await (db.select(db.categories)..where((c) => c.jarId.isIn(jarIds))).get()) c.id: c,
    };
    final accs = {
      for (final a in await (db.select(db.accounts)..where((a) => a.jarId.isIn(jarIds))).get()) a.id: a,
    };
    final byTxn = <String, List<TxnLine>>{};
    for (final l in lines) {
      byTxn.putIfAbsent(l.transactionId, () => []).add(l);
    }
    return [
      for (final t in txns)
        () {
          final ls = byTxn[t.id] ?? const <TxnLine>[];
          final catLine = ls.where((l) => l.categoryId != null).firstOrNull;
          final cat = catLine == null ? null : cats[catLine.categoryId];
          final parent = cat?.parentId == null ? null : cats[cat!.parentId];
          final accLines = ls.where((l) => l.accountId != null).toList();
          final from = accLines.where((l) => l.amountMinor < 0).firstOrNull ?? accLines.firstOrNull;
          final to = t.kind == 'transfer' ? accLines.where((l) => l.amountMinor > 0).firstOrNull : null;
          return TxnView(t, ls, cat, parent, from == null ? null : accs[from.accountId],
              to == null ? null : accs[to.accountId]);
        }(),
    ];
  }

  /// Totales de ingresos y gastos (en moneda de la hucha) en un rango de fechas.
  /// Las transferencias no cuentan. Con `investmentAsExpense`, las transferencias hacia
  /// cuentas de inversión cuentan como gasto (SPEC §11).
  Stream<({int income, int expense})> watchTotals(String jarId, String from, String to,
      {bool investmentAsExpense = false}) {
    final q = db.customSelect(
      '''
      SELECT
        COALESCE(SUM(CASE WHEN c.kind = 'income' THEN -l.base_minor END), 0) AS income,
        COALESCE(SUM(CASE WHEN c.kind = 'expense' THEN l.base_minor END), 0) AS expense
      FROM transaction_lines l
      JOIN transactions t ON t.id = l.transaction_id
      JOIN categories c ON c.id = l.category_id
      WHERE t.jar_id = ? AND t.deleted_at IS NULL AND l.deleted_at IS NULL AND t.status = 'paid'
        AND t.date BETWEEN ? AND ?
      ''',
      variables: [Variable.withString(jarId), Variable.withString(from), Variable.withString(to)],
      readsFrom: {db.txnLines, db.txns, db.categories, db.jars},
    );
    return q.watch().asyncMap((rows) async {
      var expense = rows.first.read<int>('expense');
      if (investmentAsExpense || await this.investmentAsExpense(jarId)) {
        expense += (await investedByDate(jarId, from, to)).values.fold(0, (a, b) => a + b);
      }
      return (income: rows.first.read<int>('income'), expense: expense);
    });
  }

  // ───────────────────────── Programados (0.4) ─────────────────────────

  Recurring get recurring => Recurring(db);

  Stream<List<Schedule>> watchSchedules(String jarId) => (db.select(db.schedules)
        ..where((x) => x.jarId.equals(jarId) & x.deletedAt.isNull())
        ..orderBy([(x) => OrderingTerm.asc(x.startDate)]))
      .watch();

  /// Crea un programado y genera sus ocurrencias (la primera, en [startDate]).
  Future<String> createSchedule({
    required String jarId,
    required String kind,
    required String accountId,
    String? toAccountId,
    String? categoryId,
    required int amountMinor,
    int? toAmountMinor,
    String note = '',
    String freq = 'month',
    int interval = 1,
    required String startDate,
    String? endDate,
    bool autoPost = true,
    String? lastGenerated,
    String? time,
    bool businessDay = false,
    int? arrivalDays,
  }) async {
    final id = newId();
    final now = nowMs();
    await db.into(db.schedules).insert(SchedulesCompanion.insert(
          id: id, createdAt: now, updatedAt: now, jarId: jarId, kind: kind, accountId: accountId,
          toAccountId: Value(toAccountId), categoryId: Value(categoryId), amountMinor: amountMinor,
          toAmountMinor: Value(toAmountMinor), note: Value(note), freq: Value(freq), interval: Value(interval),
          startDate: startDate, endDate: Value(endDate), autoPost: Value(autoPost), lastGenerated: Value(lastGenerated),
          time: Value(time), businessDay: Value(businessDay), arrivalDays: Value(arrivalDays),
        ));
    await recurring.runAll();
    return id;
  }

  /// Cambia un programado: las ocurrencias futuras aún no pagadas se regeneran con los datos nuevos.
  /// [startDate]: otro día (las ocurrencias siguen desde ahí). [businessDay], [arrivalDays]: ver `Schedules`.
  Future<void> updateSchedule(String id,
      {int? amountMinor,
      String? note,
      String? freq,
      int? interval,
      Value<String?> endDate = const Value.absent(),
      bool? autoPost,
      String? accountId,
      String? toAccountId,
      String? startDate,
      bool? businessDay,
      Value<int?> arrivalDays = const Value.absent()}) async {
    final today = dateKey(DateTime.now());
    await _dropFuturePlanned(id, today);
    await (db.update(db.schedules)..where((x) => x.id.equals(id))).write(SchedulesCompanion(
          amountMinor: amountMinor == null ? const Value.absent() : Value(amountMinor),
          note: note == null ? const Value.absent() : Value(note),
          freq: freq == null ? const Value.absent() : Value(freq),
          interval: interval == null ? const Value.absent() : Value(interval),
          endDate: endDate,
          autoPost: autoPost == null ? const Value.absent() : Value(autoPost),
          accountId: accountId == null ? const Value.absent() : Value(accountId),
          toAccountId: toAccountId == null ? const Value.absent() : Value(toAccountId),
          startDate: startDate == null ? const Value.absent() : Value(startDate),
          businessDay: businessDay == null ? const Value.absent() : Value(businessDay),
          arrivalDays: arrivalDays,
          lastGenerated: Value(today),
          updatedAt: Value(nowMs()),
        ));
    await recurring.runAll();
  }

  /// Termina un programado: borra sus ocurrencias futuras sin pagar (las pasadas se quedan).
  Future<void> deleteSchedule(String id) async {
    await _dropFuturePlanned(id, dateKey(DateTime.now()));
    final now = nowMs();
    await (db.update(db.schedules)..where((x) => x.id.equals(id)))
        .write(SchedulesCompanion(deletedAt: Value(now), updatedAt: Value(now)));
  }

  Future<void> _dropFuturePlanned(String scheduleId, String today) async {
    final rows = await (db.select(db.txns)
          ..where((t) => t.scheduleId.equals(scheduleId) & t.status.equals('planned') & t.date.isBiggerThanValue(today)))
        .get();
    for (final t in rows) {
      // Borrado físico: así la regeneración puede volver a crear la misma ocurrencia (mismo ID).
      await (db.delete(db.txnLines)..where((l) => l.transactionId.equals(t.id))).go();
      await (db.delete(db.txns)..where((x) => x.id.equals(t.id))).go();
    }
  }

  /// Marcar como pagado un movimiento planificado (opcionalmente con otra fecha).
  Future<void> markPaid(String txnId, {String? date}) => (db.update(db.txns)..where((t) => t.id.equals(txnId))).write(
      TxnsCompanion(status: const Value('paid'), pendingConfirmation: const Value(false), date: date == null ? const Value.absent() : Value(date), updatedAt: Value(nowMs())));

  Future<void> reschedule(String txnId, String date) =>
      (db.update(db.txns)..where((t) => t.id.equals(txnId))).write(TxnsCompanion(date: Value(date), updatedAt: Value(nowMs())));

  /// Confirmar un interés pendiente, con la fecha elegida y, si se quiere, otro importe neto.
  Future<void> confirmPending(String txnId, {required String date, int? amountMinor}) async {
    await db.transaction(() async {
      if (amountMinor != null) {
        for (final l in await (db.select(db.txnLines)..where((l) => l.transactionId.equals(txnId))).get()) {
          final v = l.accountId != null ? amountMinor : -amountMinor;
          await (db.update(db.txnLines)..where((x) => x.id.equals(l.id)))
              .write(TxnLinesCompanion(amountMinor: Value(v), baseMinor: Value(v), updatedAt: Value(nowMs())));
        }
      }
      await markPaid(txnId, date: date);
    });
  }

  /// Pendientes: planificados con fecha ya pasada o de hoy, e intereses por confirmar.
  Stream<List<TxnView>> watchPending(String jarId) {
    final today = dateKey(DateTime.now());
    final q = db.select(db.txns)
      ..where((t) => t.jarId.equals(jarId) & t.deletedAt.isNull() & t.status.equals('planned') & t.date.isSmallerOrEqualValue(today))
      ..orderBy([(t) => OrderingTerm.asc(t.date)]);
    return q.watch().asyncMap(_views);
  }

  // ───────────────────────── Cuentas remuneradas (0.4) ─────────────────────────

  /// La regla de hoy de la cuenta (la de fecha más reciente que ya rige; una con fecha futura es el fin de una
  /// promoción y aún no cuenta).
  Stream<InterestRule?> watchInterestRule(String accountId) => (db.select(db.interestRules)
        ..where((r) => r.accountId.equals(accountId) & r.deletedAt.isNull()))
      .watch()
      .map((rules) => currentRules(rules)[accountId]);

  /// El cambio de tipo ya apuntado de la cuenta (fin de una promoción), leído una vez.
  Future<InterestRule?> nextInterestRule(String accountId) async =>
      nextRules(await (db.select(db.interestRules)..where((r) => r.accountId.equals(accountId) & r.deletedAt.isNull())).get())[accountId];

  /// El cambio de tipo ya apuntado de la cuenta (fin de una promoción): la primera regla con fecha futura.
  Stream<InterestRule?> watchNextInterestRule(String accountId) => (db.select(db.interestRules)
        ..where((r) => r.accountId.equals(accountId) & r.deletedAt.isNull()))
      .watch()
      .map((rules) => nextRules(rules)[accountId]);

  /// Guarda la remuneración de una cuenta. Rige desde hoy: no genera intereses hacia atrás.
  Future<void> setInterestRule({
    required String jarId,
    required String accountId,
    required String rate,
    required String rateType,
    required String frequency,
    required int payDay,
    required bool compound,
    required String basis,
    required String withholdingPct,
    int? capMinor,
    String? incomeCategoryId,
    required bool autoConfirm,
    List<String> pooled = const [],
    String? promoEnd,
    String? afterRate,
  }) async {
    final today = dateKey(DateTime.now());
    final now = nowMs();
    final rules = await (db.select(db.interestRules)..where((r) => r.accountId.equals(accountId) & r.deletedAt.isNull())).get();
    final current = currentRules(rules, today: today)[accountId];
    // El último día de pago ya pasado: el siguiente interés sale en la próxima fecha de pago.
    final past = payDates(frequency: frequency, payDay: payDay,
        after: dateKey(addDays(DateTime.now(), -400)), until: today);
    final lastPaid = past.isEmpty ? today : past.last;
    final companion = InterestRulesCompanion(
      rate: Value(rate), rateType: Value(rateType), frequency: Value(frequency), payDay: Value(payDay),
      compound: Value(compound), basis: Value(basis), withholdingPct: Value(withholdingPct), capMinor: Value(capMinor),
      incomeCategoryId: Value(incomeCategoryId), autoConfirm: Value(autoConfirm), updatedAt: Value(now),
      pooledAccountIds: Value(pooled.where((id) => id != accountId).isEmpty ? null : pooled.where((id) => id != accountId).join(',')),
    );
    // Todo junto (en el navegador cada escritura suelta va a disco).
    await db.transaction(() async {
      if (current != null && current.validFrom == today) {
        await (db.update(db.interestRules)..where((r) => r.id.equals(current.id))).write(companion);
      } else {
        await db.into(db.interestRules).insert(companion.copyWith(
              id: Value(newId()), createdAt: Value(now), jarId: Value(jarId), accountId: Value(accountId),
              validFrom: Value(today), lastPaid: Value(current?.lastPaid ?? lastPaid),
            ));
      }
      // Promoción: el cambio de tipo con fecha (sustituye al que hubiera). Mismos datos que la de hoy, con el tipo de
      // después; empieza a contar el día que acaba la promoción.
      for (final r in rules.where((r) => r.validFrom.compareTo(today) > 0)) {
        await (db.update(db.interestRules)..where((x) => x.id.equals(r.id))).write(InterestRulesCompanion(deletedAt: Value(now), updatedAt: Value(now)));
      }
      if (promoEnd != null && promoEnd.compareTo(today) > 0 && afterRate != null) {
        await db.into(db.interestRules).insert(companion.copyWith(
              id: Value(newId()), createdAt: Value(now), jarId: Value(jarId), accountId: Value(accountId),
              validFrom: Value(promoEnd), rate: Value(afterRate),
            ));
      }
    });
    await recurring.runAll();
  }

  Future<void> removeInterestRule(String accountId) async {
    final now = nowMs();
    await (db.update(db.interestRules)..where((r) => r.accountId.equals(accountId) & r.deletedAt.isNull()))
        .write(InterestRulesCompanion(deletedAt: Value(now), updatedAt: Value(now)));
  }

  /// Todas las reglas de remuneración de la hucha (para recalcular lo acumulado cuando cambian).
  Stream<List<InterestRule>> watchInterestRules(String jarId) =>
      (db.select(db.interestRules)..where((r) => r.jarId.equals(jarId) & r.deletedAt.isNull())).watch();

  /// Regla vigente de cada cuenta remunerada: la de fecha más reciente que ya rige ([today], por defecto hoy). Una
  /// cuenta que solo tiene reglas con fecha futura aún no está remunerada.
  static Map<String, InterestRule> currentRules(Iterable<InterestRule> rules, {String? today}) {
    final t = today ?? dateKey(DateTime.now());
    final out = <String, InterestRule>{};
    for (final r in rules.toList()..sort((a, b) => a.validFrom.compareTo(b.validFrom))) {
      if (r.deletedAt == null && r.validFrom.compareTo(t) <= 0) out[r.accountId] = r;
    }
    return out;
  }

  /// El siguiente cambio de tipo de cada cuenta (la primera regla con fecha futura).
  static Map<String, InterestRule> nextRules(Iterable<InterestRule> rules, {String? today}) {
    final t = today ?? dateKey(DateTime.now());
    final out = <String, InterestRule>{};
    for (final r in rules.toList()..sort((a, b) => a.validFrom.compareTo(b.validFrom))) {
      if (r.deletedAt == null && r.validFrom.compareTo(t) > 0) out.putIfAbsent(r.accountId, () => r);
    }
    return out;
  }

  static List<String> pooledOf(InterestRule r) => r.pooled;

  /// Si [accountId] cobra sus intereses a través de otra cuenta (remuneración compartida): esa regla y esa cuenta.
  Stream<({InterestRule rule, Account recipient})?> watchPoolingRule(String accountId) =>
      (db.select(db.interestRules)..where((r) => r.deletedAt.isNull())).watch().asyncMap((rules) async {
        for (final r in currentRules(rules).values) {
          if (r.accountId == accountId || !pooledOf(r).contains(accountId)) continue;
          final acc = await (db.select(db.accounts)..where((a) => a.id.equals(r.accountId) & a.deletedAt.isNull())).getSingleOrNull();
          if (acc != null) return (rule: r, recipient: acc);
        }
        return null;
      });

  /// Cuentas que se pueden juntar con [account] en una remuneración compartida: de la misma hucha y moneda, de dinero
  /// disponible (no inversiones ni deudas), y que no cobren ya por su cuenta ni a través de otra.
  Future<List<Account>> poolCandidates(Account account) async {
    final rules = currentRules(await (db.select(db.interestRules)..where((r) => r.deletedAt.isNull())).get());
    final busy = <String>{};
    for (final r in rules.values) {
      if (r.accountId != account.id) busy.add(r.accountId);
      if (r.accountId != account.id) busy.addAll(pooledOf(r));
    }
    final accs = await (db.select(db.accounts)
          ..where((a) =>
              a.jarId.equals(account.jarId) & a.deletedAt.isNull() & a.currency.equals(account.currency) &
              a.group.equals('available') & a.subtype.equals('normal') & a.id.isNotValue(account.id))
          ..orderBy([(a) => OrderingTerm.asc(a.sortOrder)]))
        .get();
    return [for (final a in accs) if (!busy.contains(a.id) && a.assetId == null) a];
  }

  /// Cuentas que se podrían juntar con [account] pero no salen porque ya cobran por su cuenta o a través de otra:
  /// para explicarlo en la ficha de la remuneración.
  Future<List<Account>> poolBlocked(Account account) async {
    final ok = {for (final a in await poolCandidates(account)) a.id};
    final accs = await (db.select(db.accounts)
          ..where((a) =>
              a.jarId.equals(account.jarId) & a.deletedAt.isNull() & a.currency.equals(account.currency) &
              a.group.equals('available') & a.subtype.equals('normal') & a.id.isNotValue(account.id))
          ..orderBy([(a) => OrderingTerm.asc(a.sortOrder)]))
        .get();
    return [for (final a in accs) if (!ok.contains(a.id) && a.assetId == null) a];
  }

  /// Saca [accountId] de la remuneración compartida en la que esté (vuelve a ser una cuenta sin remunerar).
  Future<void> unpool(String accountId) async {
    // Todas, también la de después de una promoción (si no, al acabar la promoción volvería a juntarse).
    final rules = await (db.select(db.interestRules)..where((r) => r.deletedAt.isNull())).get();
    for (final r in rules) {
      final ids = pooledOf(r);
      if (!ids.remove(accountId)) continue;
      await (db.update(db.interestRules)..where((x) => x.id.equals(r.id)))
          .write(InterestRulesCompanion(pooledAccountIds: Value(ids.isEmpty ? null : ids.join(',')), updatedAt: Value(nowMs())));
    }
  }

  // ───────────────────────── Presupuesto (0.5) ─────────────────────────

  Stream<List<BudgetItem>> watchBudget(String jarId) =>
      (db.select(db.budgetItems)..where((b) => b.jarId.equals(jarId) & b.deletedAt.isNull())).watch();

  /// Pone (o quita, con null) el límite mensual de una categoría.
  Future<void> setBudget({required String jarId, required String categoryId, int? amountMinor, bool? rollover}) async {
    final now = nowMs();
    final existing = await (db.select(db.budgetItems)
          ..where((b) => b.categoryId.equals(categoryId) & b.deletedAt.isNull()))
        .getSingleOrNull();
    if (existing == null) {
      if (amountMinor == null) return;
      final d = DateTime.now();
      await db.into(db.budgetItems).insert(BudgetItemsCompanion.insert(
          id: newId(), createdAt: now, updatedAt: now, jarId: jarId, categoryId: categoryId, amountMinor: amountMinor,
          rollover: Value(rollover ?? false), validFrom: dateKey(DateTime(d.year, d.month, 1))));
      return;
    }
    await (db.update(db.budgetItems)..where((b) => b.id.equals(existing.id))).write(BudgetItemsCompanion(
          amountMinor: amountMinor == null ? const Value.absent() : Value(amountMinor),
          rollover: rollover == null ? const Value.absent() : Value(rollover),
          deletedAt: Value(amountMinor == null && rollover == null ? now : null),
          updatedAt: Value(now),
        ));
  }

  /// Gastado (o ingresado) por categoría raíz en un mes, en moneda de la hucha.
  Future<Map<String, int>> spentByRoot(String jarId, String from, String to) async {
    final rows = await db.customSelect(
      '''
      SELECT COALESCE(c.parent_id, c.id) AS root, c.kind AS kind, SUM(l.base_minor) AS v
      FROM transaction_lines l JOIN transactions t ON t.id = l.transaction_id JOIN categories c ON c.id = l.category_id
      WHERE t.jar_id = ? AND t.deleted_at IS NULL AND l.deleted_at IS NULL AND t.status = 'paid'
        AND t.date BETWEEN ? AND ? AND c.kind IN ('expense', 'income')
      GROUP BY root, c.kind
      ''',
      variables: [Variable.withString(jarId), Variable.withString(from), Variable.withString(to)],
    ).get();
    final out = {for (final r in rows) r.read<String>('root'): r.read<String>('kind') == 'expense' ? r.read<int>('v') : -r.read<int>('v')};
    if (await investmentAsExpense(jarId)) {
      final inv = (await investedByDate(jarId, from, to)).values.fold(0, (a, b) => a + b);
      if (inv != 0) out[investmentCategoryId] = inv;
    }
    return out;
  }

  /// Fecha del primer movimiento de la hucha (para el periodo «Todo»).
  Future<String?> firstTxnDate(String jarId) async => (await db.customSelect(
        "SELECT MIN(date) AS d FROM transactions WHERE jar_id = ? AND deleted_at IS NULL AND kind NOT IN ('opening', 'revaluation')",
        variables: [Variable.withString(jarId)],
      ).getSingle())
          .read<String?>('d');

  // ───────────────────────── Preferencias ─────────────────────────

  Future<Map<String, String>> readPrefs() async =>
      {for (final p in await db.select(db.prefs).get()) p.key: p.value};

  Future<void> deletePref(String key) => (db.delete(db.prefs)..where((p) => p.key.equals(key))).go();

  Future<void> setPref(String key, String value) =>
      db.into(db.prefs).insertOnConflictUpdate(PrefsCompanion.insert(key: key, value: value));
}
