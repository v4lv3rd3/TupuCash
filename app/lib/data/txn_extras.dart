import 'dart:io';

import 'package:drift/drift.dart';

import '../core/ids.dart';
import 'db.dart';
import 'repository.dart';

/// Beneficiarios, etiquetas, adjuntos, papelera, conciliación y búsqueda de movimientos (0.8.3).
extension TxnExtras on Repository {
  // ───────────── Beneficiarios ─────────────

  Stream<List<Payee>> watchPayees(String jarId) => (db.select(db.payees)
        ..where((p) => p.jarId.equals(jarId) & p.deletedAt.isNull())
        ..orderBy([(p) => OrderingTerm.asc(p.name)]))
      .watch();

  /// El beneficiario con ese nombre (sin distinguir mayúsculas) o uno nuevo. Vacío = ninguno.
  Future<String?> payeeNamed(String jarId, String name) async {
    final n = name.trim();
    if (n.isEmpty) return null;
    final all = await (db.select(db.payees)..where((p) => p.jarId.equals(jarId) & p.deletedAt.isNull())).get();
    final found = all.where((p) => p.name.toLowerCase() == n.toLowerCase()).firstOrNull;
    if (found != null) return found.id;
    final id = newId();
    final now = nowMs();
    await db.into(db.payees).insert(PayeesCompanion.insert(id: id, createdAt: now, updatedAt: now, jarId: jarId, name: n));
    return id;
  }

  Future<void> renamePayee(String id, String name) =>
      (db.update(db.payees)..where((p) => p.id.equals(id))).write(PayeesCompanion(name: Value(name.trim()), updatedAt: Value(nowMs())));

  /// Borra el beneficiario (los movimientos se quedan sin él).
  Future<void> deletePayee(String id) async {
    final now = nowMs();
    await (db.update(db.payees)..where((p) => p.id.equals(id))).write(PayeesCompanion(deletedAt: Value(now), updatedAt: Value(now)));
    await (db.update(db.txns)..where((t) => t.payeeId.equals(id))).write(TxnsCompanion(payeeId: const Value(null), updatedAt: Value(now)));
  }

  Future<void> setPayee(String txnId, String? payeeId) => (db.update(db.txns)..where((t) => t.id.equals(txnId)))
      .write(TxnsCompanion(payeeId: Value(payeeId), updatedAt: Value(nowMs())));

  Future<Payee?> payeeOf(String txnId) async {
    final t = await (db.select(db.txns)..where((t) => t.id.equals(txnId))).getSingleOrNull();
    if (t?.payeeId == null) return null;
    return (db.select(db.payees)..where((p) => p.id.equals(t!.payeeId!))).getSingleOrNull();
  }

  // ───────────── Etiquetas ─────────────

  Stream<List<Tag>> watchTags(String jarId) => (db.select(db.tags)
        ..where((t) => t.jarId.equals(jarId) & t.deletedAt.isNull())
        ..orderBy([(t) => OrderingTerm.asc(t.name)]))
      .watch();

  Future<String> createTag(String jarId, String name, {int color = 0}) async {
    final all = await (db.select(db.tags)..where((t) => t.jarId.equals(jarId) & t.deletedAt.isNull())).get();
    final found = all.where((t) => t.name.toLowerCase() == name.trim().toLowerCase()).firstOrNull;
    if (found != null) return found.id;
    final id = newId();
    final now = nowMs();
    await db.into(db.tags).insert(TagsCompanion.insert(id: id, createdAt: now, updatedAt: now, jarId: jarId, name: name.trim(), color: Value(color)));
    return id;
  }

  Future<void> renameTag(String id, String name) =>
      (db.update(db.tags)..where((t) => t.id.equals(id))).write(TagsCompanion(name: Value(name.trim()), updatedAt: Value(nowMs())));

  Future<void> deleteTag(String id) async {
    final now = nowMs();
    await (db.update(db.tags)..where((t) => t.id.equals(id))).write(TagsCompanion(deletedAt: Value(now), updatedAt: Value(now)));
    await (db.update(db.txnTags)..where((t) => t.tagId.equals(id) & t.deletedAt.isNull()))
        .write(TxnTagsCompanion(deletedAt: Value(now), updatedAt: Value(now)));
  }

  Future<Set<String>> tagIdsOf(String txnId) async =>
      (await (db.select(db.txnTags)..where((t) => t.transactionId.equals(txnId) & t.deletedAt.isNull())).get()).map((t) => t.tagId).toSet();

  /// Deja el movimiento con exactamente esas etiquetas.
  Future<void> setTags(String jarId, String txnId, Set<String> tagIds) async {
    final now = nowMs();
    final current = await (db.select(db.txnTags)..where((t) => t.transactionId.equals(txnId) & t.deletedAt.isNull())).get();
    for (final t in current.where((t) => !tagIds.contains(t.tagId))) {
      await (db.update(db.txnTags)..where((x) => x.id.equals(t.id))).write(TxnTagsCompanion(deletedAt: Value(now), updatedAt: Value(now)));
    }
    final have = current.map((t) => t.tagId).toSet();
    for (final id in tagIds.where((id) => !have.contains(id))) {
      await db.into(db.txnTags).insert(TxnTagsCompanion.insert(id: newId(), createdAt: now, updatedAt: now, jarId: jarId, transactionId: txnId, tagId: id));
    }
  }

  /// Etiquetas de muchos movimientos a la vez (para listas y búsqueda): movimiento → nombres.
  Future<Map<String, List<String>>> tagNamesOf(Iterable<String> txnIds) async {
    final ids = txnIds.toList();
    if (ids.isEmpty) return const {};
    final rows = await db.customSelect(
      '''
      SELECT tt.transaction_id AS t, g.name AS n FROM transaction_tags tt JOIN tags g ON g.id = tt.tag_id
      WHERE tt.deleted_at IS NULL AND g.deleted_at IS NULL AND tt.transaction_id IN (${List.filled(ids.length, '?').join(',')})
      ''',
      variables: [for (final i in ids) Variable.withString(i)],
    ).get();
    final out = <String, List<String>>{};
    for (final r in rows) {
      out.putIfAbsent(r.read<String>('t'), () => []).add(r.read<String>('n'));
    }
    return out;
  }

  // ───────────── Adjuntos ─────────────

  /// Carpeta de adjuntos dentro de [base] (la de documentos de la app).
  static Directory attachmentsDir(Directory base) => Directory('${base.path}/attachments');

  /// Fichero de un adjunto. El id y el nombre vienen de los datos (que pueden llegar de otro miembro de una hucha
  /// compartida o de una copia): solo se usan si son nombres normales; si no, un nombre seguro derivado del id. Así
  /// nunca se lee, escribe ni borra nada fuera de la carpeta de adjuntos.
  static File attachmentFile(Directory base, Attachment a) {
    final dot = a.filename.lastIndexOf('.');
    final rawExt = dot < 0 ? '' : a.filename.substring(dot);
    final ext = RegExp(r'^\.[A-Za-z0-9]{1,10}$').hasMatch(rawExt) ? rawExt : '';
    final id = RegExp(r'^[A-Za-z0-9_-]{1,80}$').hasMatch(a.id) ? a.id : 'x${a.id.hashCode.toUnsigned(32).toRadixString(16)}';
    return File('${attachmentsDir(base).path}/$id$ext');
  }

  /// Copia [src] a la carpeta de la app y lo enlaza al movimiento.
  Future<Attachment> addAttachment(String jarId, String txnId, File src, Directory base, {String? name, String mime = 'image/jpeg'}) async {
    final id = newId();
    final now = nowMs();
    final filename = name ?? src.uri.pathSegments.last;
    final row = AttachmentsCompanion.insert(
        id: id, createdAt: now, updatedAt: now, jarId: jarId, transactionId: txnId, filename: filename, mime: Value(mime), size: Value(await src.length()));
    await db.into(db.attachments).insert(row);
    final a = await (db.select(db.attachments)..where((x) => x.id.equals(id))).getSingle();
    final dest = attachmentFile(base, a);
    await dest.parent.create(recursive: true);
    await src.copy(dest.path);
    return a;
  }

  Stream<List<Attachment>> watchAttachments(String txnId) =>
      (db.select(db.attachments)..where((a) => a.transactionId.equals(txnId) & a.deletedAt.isNull())).watch();

  Future<void> deleteAttachment(String id) =>
      (db.update(db.attachments)..where((a) => a.id.equals(id))).write(AttachmentsCompanion(deletedAt: Value(nowMs()), updatedAt: Value(nowMs())));

  /// Cuántos adjuntos tiene cada movimiento (para el clip en las listas).
  Future<Map<String, int>> attachmentCounts(Iterable<String> txnIds) async {
    final ids = txnIds.toList();
    if (ids.isEmpty) return const {};
    final rows = await db.customSelect(
      'SELECT transaction_id AS t, COUNT(*) AS n FROM attachments WHERE deleted_at IS NULL AND transaction_id IN (${List.filled(ids.length, '?').join(',')}) GROUP BY transaction_id',
      variables: [for (final i in ids) Variable.withString(i)],
    ).get();
    return {for (final r in rows) r.read<String>('t'): r.read<int>('n')};
  }

  // ───────────── Papelera ─────────────

  /// Movimientos borrados de la hucha (los más recientes primero). Los de sistema no.
  Stream<List<TxnView>> watchTrash(String jarId) {
    final q = db.select(db.txns)
      ..where((t) => t.jarId.equals(jarId) & t.deletedAt.isNotNull() & t.kind.isNotIn(const ['opening', 'revaluation']))
      ..orderBy([(t) => OrderingTerm.desc(t.deletedAt)])
      ..limit(500);
    return q.watch().asyncMap((txns) async {
      // Las líneas también están borradas: se leen aparte, con el borrado del mismo momento.
      final views = <TxnView>[];
      for (final t in txns) {
        final lines = await (db.select(db.txnLines)
              ..where((l) => l.transactionId.equals(t.id))
              ..orderBy([(l) => OrderingTerm.asc(l.sort)]))
            .get();
        final live = lines.where((l) => l.deletedAt == t.deletedAt).toList();
        final cat = live.where((l) => l.categoryId != null).firstOrNull;
        final c = cat == null ? null : await (db.select(db.categories)..where((x) => x.id.equals(cat.categoryId!))).getSingleOrNull();
        final p = c?.parentId == null ? null : await (db.select(db.categories)..where((x) => x.id.equals(c!.parentId!))).getSingleOrNull();
        final accLines = live.where((l) => l.accountId != null).toList();
        final from = accLines.where((l) => l.amountMinor < 0).firstOrNull ?? accLines.firstOrNull;
        final to = t.kind == 'transfer' ? accLines.where((l) => l.amountMinor > 0).firstOrNull : null;
        Future<Account?> acc(String? id) async => id == null ? null : (db.select(db.accounts)..where((a) => a.id.equals(id))).getSingleOrNull();
        views.add(TxnView(t, live, c, p, await acc(from?.accountId), await acc(to?.accountId)));
      }
      return views;
    });
  }

  /// Recupera un movimiento de la papelera (con sus líneas del mismo borrado).
  Future<void> restoreFromTrash(String txnId) async {
    final t = await (db.select(db.txns)..where((t) => t.id.equals(txnId))).getSingle();
    final now = nowMs();
    await db.transaction(() async {
      await (db.update(db.txns)..where((x) => x.id.equals(txnId))).write(TxnsCompanion(deletedAt: const Value(null), updatedAt: Value(now)));
      await (db.update(db.txnLines)..where((l) => l.transactionId.equals(txnId) & l.deletedAt.equals(t.deletedAt!)))
          .write(TxnLinesCompanion(deletedAt: const Value(null), updatedAt: Value(now)));
    });
  }

  /// Borra para siempre (movimiento, líneas, etiquetas y adjuntos).
  Future<void> purgeTxn(String txnId, {Directory? attachmentsBase}) async {
    final atts = await (db.select(db.attachments)..where((a) => a.transactionId.equals(txnId))).get();
    await db.transaction(() async {
      await (db.delete(db.txnLines)..where((l) => l.transactionId.equals(txnId))).go();
      await (db.delete(db.txnTags)..where((l) => l.transactionId.equals(txnId))).go();
      await (db.delete(db.attachments)..where((l) => l.transactionId.equals(txnId))).go();
      await (db.delete(db.txns)..where((t) => t.id.equals(txnId))).go();
    });
    if (attachmentsBase != null) {
      for (final a in atts) {
        final f = TxnExtras.attachmentFile(attachmentsBase, a);
        if (await f.exists()) await f.delete();
      }
    }
  }

  /// Vacía lo que lleva más de [days] días en la papelera. Devuelve cuántos.
  Future<int> purgeOldTrash(String jarId, {int days = 30, Directory? attachmentsBase}) async {
    final limit = nowMs() - Duration(days: days).inMilliseconds;
    final old = await (db.select(db.txns)..where((t) => t.jarId.equals(jarId) & t.deletedAt.isSmallerThanValue(limit))).get();
    for (final t in old) {
      await purgeTxn(t.id, attachmentsBase: attachmentsBase);
    }
    return old.length;
  }

  // ───────────── Conciliación ─────────────

  Future<void> setReconcile(String accountId, bool on) => (db.update(db.accounts)..where((a) => a.id.equals(accountId)))
      .write(AccountsCompanion(reconcileEnabled: Value(on), updatedAt: Value(nowMs())));

  /// Marca (o desmarca) como conciliada la parte de [accountId] de un movimiento.
  Future<void> setCleared(String txnId, String accountId, bool cleared) =>
      (db.update(db.txnLines)..where((l) => l.transactionId.equals(txnId) & l.accountId.equals(accountId) & l.deletedAt.isNull()))
          .write(TxnLinesCompanion(cleared: Value(cleared), updatedAt: Value(nowMs())));

  /// Saldo conciliado: solo lo comprobado con el banco (más el saldo inicial, que es el punto de partida).
  Stream<int> watchClearedBalance(String accountId) => db.customSelect(
        '''
        SELECT COALESCE(SUM(l.amount_minor), 0) AS v FROM transaction_lines l JOIN transactions t ON t.id = l.transaction_id
        WHERE l.account_id = ? AND t.deleted_at IS NULL AND l.deleted_at IS NULL AND t.status = 'paid'
          AND (l.cleared = 1 OR t.kind IN ('opening', 'revaluation'))
        ''',
        variables: [Variable.withString(accountId)],
        readsFrom: {db.txnLines, db.txns},
      ).watchSingle().map((r) => r.read<int>('v'));

  // ───────────── Búsqueda ─────────────

  /// Movimientos de la hucha que encajan con [query]: nota, referencia, categoría, cuenta, beneficiario, etiqueta o
  /// importe («12,5» encuentra 12,50 €). Más recientes primero.
  Future<List<TxnView>> searchTxns(String jarId, String query, {String? from, String? to, String? kind, Set<String>? tagIds, int limit = 300}) async {
    final q = query.trim().toLowerCase();
    final amount = double.tryParse(q.replaceAll('€', '').replaceAll('.', '').replaceAll(',', '.').trim());
    final cents = amount == null ? null : (amount * 100).round();
    final rows = await db.customSelect(
      '''
      SELECT DISTINCT t.id AS id FROM transactions t
      JOIN transaction_lines l ON l.transaction_id = t.id AND l.deleted_at IS NULL
      LEFT JOIN categories c ON c.id = l.category_id
      LEFT JOIN categories pc ON pc.id = c.parent_id
      LEFT JOIN accounts a ON a.id = l.account_id
      LEFT JOIN payees p ON p.id = t.payee_id
      LEFT JOIN transaction_tags tt ON tt.transaction_id = t.id AND tt.deleted_at IS NULL
      LEFT JOIN tags g ON g.id = tt.tag_id AND g.deleted_at IS NULL
      WHERE t.jar_id = ? AND t.deleted_at IS NULL AND t.kind NOT IN ('opening', 'revaluation')
        AND (? IS NULL OR t.date >= ?) AND (? IS NULL OR t.date <= ?) AND (? IS NULL OR t.kind = ?)
        AND (? = '' OR LOWER(t.note) LIKE ? OR LOWER(t.reference) LIKE ? OR LOWER(c.name) LIKE ? OR LOWER(pc.name) LIKE ?
             OR LOWER(a.name) LIKE ? OR LOWER(p.name) LIKE ? OR LOWER(g.name) LIKE ? OR ABS(l.amount_minor) = ?)
      ORDER BY t.date DESC, COALESCE(t.time, strftime('%H:%M', t.created_at / 1000, 'unixepoch', 'localtime')) DESC, t.created_at DESC LIMIT ?
      ''',
      variables: [
        Variable.withString(jarId),
        Variable(from), Variable(from), Variable(to), Variable(to), Variable(kind), Variable(kind),
        Variable.withString(q),
        for (var i = 0; i < 7; i++) Variable.withString('%$q%'),
        Variable.withInt(cents ?? -1),
        Variable.withInt(limit),
      ],
    ).get();
    var ids = rows.map((r) => r.read<String>('id')).toList();
    if (tagIds != null && tagIds.isNotEmpty) {
      final tagged = (await (db.select(db.txnTags)..where((t) => t.tagId.isIn(tagIds) & t.deletedAt.isNull())).get()).map((t) => t.transactionId).toSet();
      ids = ids.where(tagged.contains).toList();
    }
    if (ids.isEmpty) return const [];
    final txns = await (db.select(db.txns)..where((t) => t.id.isIn(ids))).get();
    final order = {for (var i = 0; i < ids.length; i++) ids[i]: i};
    txns.sort((a, b) => order[a.id]!.compareTo(order[b.id]!));
    return viewsOf(txns);
  }
}
