import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/ids.dart';
import '../core/money.dart';
import '../data/repository.dart';
import '../data/txn_extras.dart';
import '../l10n/strings.dart';
import '../l10n/sync_strings.dart';
import '../state/providers.dart';
import '../state/sharing.dart';
import 'quick_entry.dart';
import 'theme.dart';
import 'txn_pages.dart';
import 'widgets.dart';
import 'wide.dart';

String _label(S s, TxnView v) => v.txn.note.isNotEmpty
    ? v.txn.note
    : switch (v.txn.kind) {
        'transfer' => s.transfer,
        'adjustment' => s.adjustment,
        'opening' => s.opening,
        'trade' => v.lines.any((l) => l.assetId != null && l.amountMinor < 0) ? s.tradeSell : s.tradeBuy,
        _ => v.category?.name ?? '',
      };

/// Importe para enseñar en avisos: en una compra o venta de cartera, lo comprado (para la cuenta suma 0).
int _shownMinor(TxnView v) =>
    v.txn.kind == 'trade' ? (v.lines.where((l) => l.assetId != null).firstOrNull?.amountMinor.abs() ?? 0) : v.displayMinor;

bool canDuplicate(TxnView v) => const {'expense', 'income', 'transfer'}.contains(v.txn.kind);

/// Los datos de [v] para la entrada rápida. [edit]: se guardará encima de [v] con su fecha.
EntryDraft draftFrom(TxnView v, {bool edit = false}) {
  final kind = switch (v.txn.kind) { 'income' => EntryKind.income, 'transfer' => EntryKind.transfer, _ => EntryKind.expense };
  final amount = v.displayMinor.abs();
  final cents = Currencies.scaleOf(v.currency) == 2 ? amount : (amount * 100 / _pow10(Currencies.scaleOf(v.currency))).round();
  return EntryDraft(
    kind: kind,
    categoryId: v.category?.id,
    accountId: v.account?.id,
    toAccountId: v.toAccount?.id,
    amountCents: cents,
    note: v.txn.note,
    editTxnId: edit ? v.txn.id : null,
    date: edit ? parseDateKey(v.txn.date) : null,
    time: edit ? v.txn.time : null,
    split: () {
      final cats = v.lines.where((l) => l.categoryId != null).toList();
      if (cats.length < 2) return null;
      final sign = v.txn.kind == 'income' ? -1 : 1;
      return [for (final l in cats) (l.categoryId!, sign * l.amountMinor)];
    }(),
    sourceTxnId: v.txn.id,
    unitsMinor: v.lines.where((l) => l.accountId == v.account?.id && l.quantityMinor != null).firstOrNull?.quantityMinor,
  );
}

/// Abre la entrada rápida rellena con los datos de [v] y fecha de hoy. No guarda nada por sí sola.
Future<void> duplicateTxn(BuildContext context, TxnView v) async {
  final s = context.s;
  if (!canDuplicate(v)) {
    ScaffoldMessenger.of(context).showSnackBar(notice(s.cantDuplicate, kind: NoticeKind.warning));
    return;
  }
  await QuickEntryPage.open(context, draft: draftFrom(v));
}

/// Abre el movimiento para cambiarlo (categoría, importe, cuenta, fecha, nota).
Future<void> editTxn(BuildContext context, TxnView v) => QuickEntryPage.open(context, draft: draftFrom(v, edit: true));

int _pow10(int n) => [1, 10, 100, 1000, 10000, 100000, 1000000, 10000000, 100000000][n.clamp(0, 8)];

/// Borrar con doble confirmación (y «Deshacer» después). Devuelve true si se borró.
Future<bool> deleteTxnConfirmed(BuildContext context, WidgetRef ref, TxnView v) async {
  final s = context.s;
  final locale = Localizations.localeOf(context).languageCode;
  final what = '${_label(s, v)} · ${Money.format(_shownMinor(v), v.currency, locale: locale)}';

  Future<bool> ask(String title, String? body, String confirm, {bool danger = false}) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: T.surf2,
          title: Text(title, style: T.tx(18, FontWeight.w800, T.text)),
          content: body == null ? null : Text(body, style: T.tx(14, FontWeight.w500, T.textDim)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.cancel)),
            FilledButton(
              style: danger ? FilledButton.styleFrom(backgroundColor: T.expense, foregroundColor: T.onExpense) : null,
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(confirm),
            ),
          ],
        ),
      ) ??
      false;

  if (!await ask(s.deleteQ1, what, s.delete)) return false;
  if (!context.mounted) return false;
  if (!await ask(s.deleteQ2, s.deleteQ2Body(what), s.yesDelete, danger: true)) return false;
  if (!context.mounted) return false;

  final repo = ref.read(repositoryProvider);
  await repo.deleteTxn(v.txn.id);
  HapticFeedback.mediumImpact();
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(notice(
      s.deleted,
      kind: NoticeKind.success,
      duration: const Duration(seconds: 5),
      action: SnackBarAction(label: s.undo, onPressed: () => repo.restoreTxn(v.txn.id)),
    ));
  }
  return true;
}

/// Hoja de acciones al tocar un movimiento.
Future<void> showTxnActions(BuildContext context, WidgetRef ref, TxnView v) async {
  final s = context.s;
  // En una hucha compartida de solo lectura solo se ven los adjuntos; y quién lo apuntó, si fue otro.
  final edit = ref.read(canEditJarProvider);
  final author = authorName(ref.read(currentJarAccessProvider), ref.read(myUserIdProvider), v.txn.createdBy);
  final head = v.txn.time == null ? _label(s, v) : '${_label(s, v)} · ${v.txn.time}';
  final r = await showOptionsSheet<String>(context, title: author == null ? head : '$head · ${s.addedBy(author)}', options: [
    if (edit && canDuplicate(v)) (label: s.edit, sub: s.editHint, trailing: null, value: 'edit', selected: false),
    if (edit && canDuplicate(v)) (label: s.duplicate, sub: s.duplicateHint, trailing: null, value: 'dup', selected: false),
    // Los adjuntos son ficheros del móvil: en el navegador no hay.
    if (!kIsWeb) (label: s.viewAttachments, sub: null, trailing: null, value: 'files', selected: false),
    if (edit && v.account?.reconcileEnabled == true && v.txn.status == 'paid')
      v.lines.any((l) => l.accountId == v.account!.id && l.cleared)
          ? (label: s.unmarkReconciled, sub: null, trailing: null, value: 'unclear', selected: false)
          : (label: s.markReconciled, sub: null, trailing: null, value: 'clear', selected: false),
    if (edit) (label: s.delete, sub: null, trailing: null, value: 'delete', selected: false),
  ], icons: const {
    'edit': Icons.edit_rounded,
    'dup': Icons.content_copy_rounded,
    'files': Icons.attach_file_rounded,
    'clear': Icons.task_alt_rounded,
    'unclear': Icons.remove_done_rounded,
    'delete': Icons.delete_outline_rounded,
  }, danger: const {
    'delete'
  });
  if (!context.mounted) return;
  if (r == 'files') return showAttachmentsSheet(context, ref, v);
  if (r == 'clear' || r == 'unclear') return ref.read(repositoryProvider).setCleared(v.txn.id, v.account!.id, r == 'clear');
  if (r == 'edit') {
    await editTxn(context, v);
  } else if (r == 'dup') {
    await duplicateTxn(context, v);
  } else if (r == 'delete') {
    await deleteTxnConfirmed(context, ref, v);
  }
}

/// Detalle de un movimiento (columna derecha de Hoy en pantalla ancha): lo mismo que la fila y sus datos, con las
/// acciones a mano.
class TxnDetailPane extends ConsumerWidget {
  final TxnView v;
  const TxnDetailPane(this.v, {super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final edit = ref.watch(canEditJarProvider);
    final author = authorName(ref.watch(currentJarAccessProvider), ref.watch(myUserIdProvider), v.txn.createdBy);
    final cat = v.category == null ? null : (v.parentCategory == null ? v.category!.name : '${v.parentCategory!.name} › ${v.category!.name}');
    Widget row(String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 120, child: Text(label, style: T.tx(13, FontWeight.w600, T.textDim))),
            Expanded(child: Text(value, style: T.tx(14, FontWeight.w600, T.text))),
          ]),
        );
    return ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 24), children: [
      Panel(padding: const EdgeInsets.symmetric(vertical: 4), radius: 24, child: TxnTile(v)),
      const SizedBox(height: 12),
      Panel(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          row(s.date, s.dayLabel(parseDateKey(v.txn.date), DateTime.now(), withMonth: true)),
          if (v.txn.time != null) row(s.timeQ, v.txn.time!),
          if (v.account != null) row(s.account, v.toAccount == null ? v.account!.name : '${v.account!.name} → ${v.toAccount!.name}'),
          if (cat != null) row(s.category, cat),
          if (v.txn.note.isNotEmpty) row(s.note, v.txn.note),
          if (v.txn.status == 'planned') row('', s.planned),
          if (author != null) row('', s.addedBy(author)),
        ]),
      ),
      const SizedBox(height: 14),
      Wrap(spacing: 8, runSpacing: 8, children: [
        if (edit && canDuplicate(v))
          FilledButton.icon(onPressed: () => editTxn(context, v), icon: const Icon(Icons.edit_rounded, size: 18), label: Text(s.edit)),
        if (edit && canDuplicate(v))
          OutlinedButton.icon(onPressed: () => duplicateTxn(context, v), icon: const Icon(Icons.content_copy_rounded, size: 18), label: Text(s.duplicate)),
        if (edit)
          OutlinedButton.icon(
            onPressed: () async {
              if (await deleteTxnConfirmed(context, ref, v)) ref.read(selectedTxnProvider.notifier).set(null);
            },
            style: OutlinedButton.styleFrom(foregroundColor: T.expense),
            icon: const Icon(Icons.delete_outline_rounded, size: 18),
            label: Text(s.delete),
          ),
        TextButton(onPressed: () => showTxnActions(context, ref, v), child: Text(s.moreActions)),
      ]),
    ]);
  }
}

/// Fila de movimiento deslizable: → duplicar, ← borrar (con doble confirmación).
class SwipeableTxnTile extends ConsumerWidget {
  final TxnView v;
  const SwipeableTxnTile(this.v, {super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final a = context.accent;
    Widget bg(Alignment align, Color color, Color fg, IconData icon, String label) => Container(
          color: color,
          alignment: align,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (align == Alignment.centerRight) Text(label, style: T.tx(14, FontWeight.w800, fg)),
            if (align == Alignment.centerRight) const SizedBox(width: 8),
            Icon(icon, color: fg),
            if (align == Alignment.centerLeft) const SizedBox(width: 8),
            if (align == Alignment.centerLeft) Text(label, style: T.tx(14, FontWeight.w800, fg)),
          ]),
        );
    // Solo lectura: sin deslizar para duplicar ni borrar.
    // Hoy en pantalla ancha: tocar elige el movimiento (su detalle se ve al lado).
    if (TxnSelectScope.active(context)) {
      final selected = ref.watch(selectedTxnProvider) == v.txn.id;
      return Ink(
        color: selected ? context.accent.container.withValues(alpha: 0.5) : null,
        child: TxnTile(v, onTap: () => ref.read(selectedTxnProvider.notifier).set(v.txn.id)),
      );
    }
    if (!ref.watch(canEditJarProvider)) return TxnTile(v, onTap: () => showTxnActions(context, ref, v));
    return Dismissible(
      key: ValueKey('swipe-${v.txn.id}'),
      direction: canDuplicate(v) ? DismissDirection.horizontal : DismissDirection.endToStart,
      dismissThresholds: const {DismissDirection.startToEnd: 0.3, DismissDirection.endToStart: 0.3},
      background: bg(Alignment.centerLeft, a.container, a.light, Icons.content_copy_rounded, s.duplicate),
      secondaryBackground: bg(Alignment.centerRight, T.light ? const Color(0xFFFBE1DA) : const Color(0xFF3D2119), T.light ? const Color(0xFFB2381B) : const Color(0xFFFFB4A0), Icons.delete_rounded, s.delete),
      // Nunca se descarta la fila: la acción la hace el diálogo/la entrada rápida y la lista se actualiza sola.
      confirmDismiss: (dir) async {
        HapticFeedback.selectionClick();
        if (dir == DismissDirection.startToEnd) {
          await duplicateTxn(context, v);
        } else {
          await deleteTxnConfirmed(context, ref, v);
        }
        return false;
      },
      child: TxnTile(v, onTap: () => showTxnActions(context, ref, v)),
    );
  }
}
