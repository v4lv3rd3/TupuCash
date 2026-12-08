import 'package:drift/drift.dart' show Variable;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/ids.dart';
import '../core/money.dart';
import '../data/repository.dart';
import '../l10n/strings.dart';
import '../state/providers.dart';
import 'account_page.dart' show parseSigned;
import 'theme.dart';
import 'widgets.dart';

/// Tarjetas de lo pendiente: pagos programados vencidos o de hoy e intereses por confirmar (SPEC §11.2).
class PendingSection extends ConsumerWidget {
  const PendingSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final items = ref.watch(pendingProvider).value ?? const <TxnView>[];
    if (items.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(6, 18, 6, 8),
        child: Text(s.pending, style: T.tx(13, FontWeight.w700, T.textDim)),
      ),
      for (final v in items) Padding(padding: const EdgeInsets.only(bottom: 8), child: _PendingCard(v)),
    ]);
  }
}

class _PendingCard extends ConsumerWidget {
  final TxnView v;
  const _PendingCard(this.v);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final a = context.accent;
    final locale = Localizations.localeOf(context).languageCode;
    final t = v.txn;
    final isYield = t.kind == 'yield';
    final due = parseDateKey(t.date);
    final today = DateTime.now();
    final days = DateTime(today.year, today.month, today.day).difference(due).inDays;
    final title = isYield
        ? s.interestOf(v.account?.name ?? '')
        : (t.note.isNotEmpty ? t.note : (v.category?.name ?? (v.toAccount != null ? '${v.account?.name} → ${v.toAccount?.name}' : s.transfer)));
    final sub = '${s.shortDate(due)} · ${s.sinceDays(days)}';
    final color = isYield ? T.transfer : (days > 0 ? T.expense : T.warning);

    return Panel(
      radius: 24,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tx(14, FontWeight.w700, T.text)),
              Text(sub, style: T.tx(12, FontWeight.w600, color)),
            ]),
          ),
          Text(Money.format(v.displayMinor, v.currency, locale: locale, signed: true), style: T.tx(15, FontWeight.w800, T.text)),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: FilledButton(
              onPressed: () => isYield ? confirmYield(context, ref, v) : _markPaid(context, ref),
              style: FilledButton.styleFrom(backgroundColor: a.color, foregroundColor: a.ink, minimumSize: const Size(0, 44)),
              child: Text(isYield ? s.recordIncome : s.markPaid, style: T.tx(13, FontWeight.w800)),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton(
              onPressed: () => isYield ? _changeAmount(context, ref) : _reschedule(context, ref),
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
              child: Text(isYield ? s.changeAmount : s.reschedule, style: T.tx(13, FontWeight.w700)),
            ),
          ),
        ]),
      ]),
    );
  }

  Future<void> _markPaid(BuildContext context, WidgetRef ref) async {
    HapticFeedback.mediumImpact();
    await ref.read(repositoryProvider).markPaid(v.txn.id);
  }

  Future<void> _reschedule(BuildContext context, WidgetRef ref) async {
    final now = DateTime.now();
    final d = await showDatePicker(context: context, initialDate: now, firstDate: DateTime(now.year - 1), lastDate: DateTime(now.year + 5));
    if (d != null) await ref.read(repositoryProvider).reschedule(v.txn.id, dateKey(d));
  }

  Future<void> _changeAmount(BuildContext context, WidgetRef ref) async {
    final s = context.s;
    final v0 = Money.format(v.displayMinor, v.currency).replaceAll(RegExp(r'[^0-9,]'), '');
    final text = await askText(context, title: s.changeAmount, initial: v0);
    final amount = parseSigned(text ?? '');
    if (amount == null || amount <= 0 || !context.mounted) return;
    await confirmYield(context, ref, v, amountMinor: amount);
  }
}

/// Confirmar un interés. Si se confirma otro día distinto al de pago, pregunta la fecha (SPEC §11.2).
Future<void> confirmYield(BuildContext context, WidgetRef ref, TxnView v, {int? amountMinor}) async {
  final s = context.s;
  final repo = ref.read(repositoryProvider);
  final due = v.txn.date;
  final today = dateKey(DateTime.now());
  var chosen = due;
  if (due != today) {
    final r = await showOptionsSheet<String>(context, title: s.whenReceived, options: [
      (label: s.dueDay(s.shortDate(parseDateKey(due))), sub: s.recommended, trailing: null, value: due, selected: true),
      (label: s.todayIs(s.shortDate(DateTime.now())), sub: null, trailing: null, value: today, selected: false),
      (label: s.otherDay, sub: null, trailing: null, value: '__other__', selected: false),
    ]);
    if (r == null || !context.mounted) return;
    if (r == '__other__') {
      final d = await showDatePicker(context: context, initialDate: parseDateKey(due), firstDate: DateTime(2000), lastDate: DateTime.now());
      if (d == null) return;
      chosen = dateKey(d);
    } else {
      chosen = r;
    }
  }
  HapticFeedback.mediumImpact();
  await repo.confirmPending(v.txn.id, date: chosen, amountMinor: amountMinor);
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(notice(
      s.recorded(s.shortDate(parseDateKey(chosen))),
      kind: NoticeKind.success,
      duration: const Duration(seconds: 5),
      action: SnackBarAction(
        label: s.undo,
        onPressed: () => repo.db.customUpdate("UPDATE transactions SET status = 'planned', pending_confirmation = 1, date = ? WHERE id = ?",
            variables: [Variable.withString(due), Variable.withString(v.txn.id)], updates: {repo.db.txns}),
      ),
    ));
  }
}
