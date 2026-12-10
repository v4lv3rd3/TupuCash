import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/ids.dart';
import '../core/money.dart';
import '../data/db.dart';
import '../data/recurring.dart';
import '../l10n/strings.dart';
import '../data/reminders.dart';
import '../state/providers.dart';
import 'account_page.dart' show parseSigned;
import 'quick_entry.dart';
import 'theme.dart';
import 'fund.dart';
import 'widgets.dart';
import 'guide.dart';

/// Elección de repetición en la entrada rápida.
class RepeatChoice {
  final String freq; // once | day | week | month | year
  final int interval;
  final DateTime? end;
  final bool autoPost;

  /// Hora («HH:mm») o null.
  final String? time;
  const RepeatChoice({this.freq = 'month', this.interval = 1, this.end, this.autoPost = true, this.time});

  RepeatChoice copyWith({String? freq, int? interval, DateTime? end, bool clearEnd = false, bool? autoPost, String? time, bool clearTime = false}) =>
      RepeatChoice(
        freq: freq ?? this.freq,
        interval: interval ?? this.interval,
        end: clearEnd ? null : (end ?? this.end),
        autoPost: autoPost ?? this.autoPost,
        time: clearTime ? null : (time ?? this.time),
      );
}

/// Hoja «Repetir». Devuelve null si se elige «No repetir».
Future<(bool, RepeatChoice?)> showRepeatSheet(BuildContext context, RepeatChoice? current) async {
  final s = context.s;
  var choice = current ?? const RepeatChoice();
  var enabled = current != null;
  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setState) {
      Widget opt(String label, String? freq) => RadioListTile<String?>(
            value: freq,
            title: Text(label, style: T.tx(15, FontWeight.w600, T.text)),
          );
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 8), child: Text(s.repeat, style: T.tx(18, FontWeight.w800, T.text))),
              RadioGroup<String?>(
                groupValue: enabled ? choice.freq : null,
                onChanged: (v) => setState(() {
                  enabled = v != null;
                  // Una sola vez: por defecto pendiente de confirmar (para poner el importe de verdad).
                  if (v != null) choice = choice.copyWith(freq: v, autoPost: v == 'once' ? false : null);
                }),
                child: Column(children: [
                  opt(s.noRepeat, null),
                  opt(s.onceOnly, 'once'),
                  opt(s.everyDay, 'day'),
                  opt(s.everyWeek, 'week'),
                  GuideTarget('rep.month', child: opt(s.everyMonth, 'month')),
                  opt(s.everyYear, 'year'),
                ]),
              ),
              if (enabled && choice.freq == 'once')
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                  child: Text(s.onceOnlySub, style: T.tx(12, FontWeight.w500, T.textDim)),
                ),
              if (enabled) ...[
                Divider(color: T.surf3),
                if (choice.freq != 'once') ListTile(
                  title: Text(s.freqLabel(choice.freq, choice.interval), style: T.tx(15, FontWeight.w600, T.text)),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(
                      tooltip: '−',
                      onPressed: choice.interval > 1 ? () => setState(() => choice = choice.copyWith(interval: choice.interval - 1)) : null,
                      icon: const Icon(Icons.remove_rounded),
                    ),
                    Text('${choice.interval}', style: T.tx(16, FontWeight.w800, T.text)),
                    IconButton(
                      tooltip: '+',
                      onPressed: () => setState(() => choice = choice.copyWith(interval: choice.interval + 1)),
                      icon: const Icon(Icons.add_rounded),
                    ),
                  ]),
                ),
                if (choice.freq != 'once') ListTile(
                  title: Text(s.until, style: T.tx(15, FontWeight.w600, T.text)),
                  trailing: Text(choice.end == null ? s.noEnd : s.shortDate(choice.end!), style: T.tx(14, FontWeight.w700, T.textDim)),
                  onTap: () async {
                    final now = DateTime.now();
                    final d = await showDatePicker(
                        context: ctx, initialDate: choice.end ?? DateTime(now.year + 1, now.month, now.day), firstDate: now, lastDate: DateTime(now.year + 30));
                    setState(() => choice = d == null ? choice.copyWith(clearEnd: true) : choice.copyWith(end: d));
                  },
                ),
                GuideTarget('rep.time', child: ListTile(
                  title: Text(s.scheduleTime, style: T.tx(15, FontWeight.w600, T.text)),
                  subtitle: Text(s.scheduleTimeHint, style: T.tx(12, FontWeight.w500, T.textDim)),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text(choice.time ?? s.noTime, style: T.tx(14, FontWeight.w700, choice.time == null ? T.textDim : T.text)),
                    if (choice.time != null)
                      IconButton(
                        tooltip: s.noTime,
                        onPressed: () => setState(() => choice = choice.copyWith(clearTime: true)),
                        icon: const Icon(Icons.close_rounded, size: 18),
                      ),
                  ]),
                  onTap: () async {
                    final t = await pickTime(ctx, choice.time);
                    if (t != null) setState(() => choice = choice.copyWith(time: t));
                  },
                )),
                GuideTarget('rep.auto', child: SwitchListTile(
                  value: choice.autoPost,
                  onChanged: (v) => setState(() => choice = choice.copyWith(autoPost: v)),
                  title: Text(s.autoPost, style: T.tx(15, FontWeight.w600, T.text)),
                  subtitle: Text(s.autoPostHint, style: T.tx(12, FontWeight.w500, T.textDim)),
                )),
              ],
              const SizedBox(height: 8),
              GuideTarget('rep.save', child: FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(s.save, style: T.tx(15, FontWeight.w800)))),
            ]),
          ),
        ),
      );
    }),
  );
  if (result != true) return (false, current);
  return (true, enabled ? choice : null);
}

/// Selector de hora del sistema; devuelve «HH:mm» o null si se cancela.
Future<String?> pickTime(BuildContext context, String? current) async {
  final hm = parseTime(current) ?? (9, 0);
  final t = await showTimePicker(
    context: context,
    initialTime: TimeOfDay(hour: hm.$1, minute: hm.$2),
    builder: (ctx, child) => MediaQuery(data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true), child: child!),
  );
  return t == null ? null : formatTime(t.hour, t.minute);
}

/// Lista de programados de la hucha: editar importe/frecuencia/fin/automático o terminarlos.
class SchedulesPage extends ConsumerWidget {
  const SchedulesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final locale = Localizations.localeOf(context).languageCode;
    final list = ref.watch(schedulesProvider).value ?? const <Schedule>[];
    final accounts = {for (final b in ref.watch(accountsProvider).value ?? const []) b.account.id: b.account};
    final cats = {for (final c in ref.watch(categoriesProvider).value ?? const <Category>[]) c.id: c};
    final today = dateKey(DateTime.now());
    return Scaffold(
      appBar: AppBar(title: Text(s.schedules, style: T.tx(20, FontWeight.w800, T.text)), backgroundColor: T.bg),
      // Nuevo programado: la entrada rápida con «Repetir» ya abierto.
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _newSchedule(context, ref),
        icon: const Icon(Icons.add_rounded),
        label: Text(s.newSchedule),
      ),
      body: list.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(s.noSchedules, textAlign: TextAlign.center, style: T.tx(14, FontWeight.w500, T.textDim)),
              ),
            )
          : ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
              GuideTarget('sch.list', child: Panel(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(children: [
                  for (final sc in list)
                    () {
                      final acc = accounts[sc.accountId];
                      final cat = cats[sc.categoryId];
                      final next = occurrences(start: sc.startDate, freq: sc.freq, interval: sc.interval, afterExclusive: today,
                              until: dateKey(DateTime(DateTime.now().year + 30)), end: sc.endDate)
                          .take(1)
                          .firstOrNull;
                      final title = sc.note.isNotEmpty
                          ? sc.note
                          : (sc.kind == 'transfer' ? '${acc?.name ?? ''} → ${accounts[sc.toAccountId]?.name ?? ''}' : (cat?.name ?? ''));
                      final color = sc.kind == 'transfer' ? context.accent.color : T.categoryColor(cat?.color ?? 6);
                      return ListTile(
                        minTileHeight: 64,
                        leading: TonalIcon(sc.kind == 'transfer' ? 'chart' : (cat?.icon ?? 'dots'), color),
                        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tx(14, FontWeight.w700, T.text)),
                        subtitle: Text(
                            // Una sola vez: su fecha (ya pasada o no); si no, la próxima.
                            '${s.freqLabel(sc.freq, sc.interval)} · ${sc.freq == 'once' ? s.shortDate(parseDateKey(sc.startDate)) : next == null ? s.noEnd : s.nextOn(s.shortDate(parseDateKey(next)))}${sc.time == null ? '' : ' · ${sc.time}'}',
                            style: T.tx(12, FontWeight.w500, T.textDim)),
                        trailing: Text(Money.format(sc.kind == 'expense' ? -sc.amountMinor : sc.amountMinor, acc?.currency ?? 'EUR', locale: locale),
                            style: T.tx(14, FontWeight.w800, sc.kind == 'income' ? T.income : T.text)),
                        onTap: () => _edit(context, ref, sc),
                      );
                    }(),
                ]),
              )),
            ]),
    );
  }

  Future<void> _edit(BuildContext context, WidgetRef ref, Schedule sc) async {
    final s = context.s;
    final repo = ref.read(repositoryProvider);
    final r = await showOptionsSheet<String>(context, title: s.scheduled, options: [
      (label: s.changeAmount, sub: null, trailing: null, value: 'amount', selected: false),
      (label: s.repeat, sub: s.freqLabel(sc.freq, sc.interval), trailing: null, value: 'freq', selected: false),
      (label: s.scheduleTime, sub: sc.time ?? s.noTime, trailing: null, value: 'time', selected: false),
      (label: s.autoPost, sub: sc.autoPost ? '✓' : '—', trailing: null, value: 'auto', selected: false),
      (
        label: s.scheduleRemind,
        sub: sc.remindDays == null ? s.remindDefault : (sc.remindDays == -1 ? s.remindNone : s.remindBeforeDays(sc.remindDays!)),
        trailing: null,
        value: 'remind',
        selected: false
      ),
      (label: s.endSchedule, sub: s.endScheduleHint, trailing: null, value: 'end', selected: false),
    ], icons: const {'amount': Icons.euro_rounded, 'freq': Icons.event_repeat_rounded, 'time': Icons.schedule_rounded, 'auto': Icons.bolt_rounded, 'remind': Icons.notifications_active_rounded});
    if (r == null || !context.mounted) return;
    switch (r) {
      case 'amount':
        final v = await askText(context, title: s.changeAmount, initial: (sc.amountMinor / 100).toStringAsFixed(2).replaceAll('.', ','));
        final amount = parseSigned(v ?? '');
        if (amount != null && amount > 0) await repo.updateSchedule(sc.id, amountMinor: amount);
      case 'freq':
        final (ok, choice) = await showRepeatSheet(
            context,
            RepeatChoice(
                freq: sc.freq, interval: sc.interval, end: sc.endDate == null ? null : parseDateKey(sc.endDate!), autoPost: sc.autoPost, time: sc.time));
        if (!ok) return;
        if (choice == null) {
          await repo.deleteSchedule(sc.id);
        } else {
          await repo.updateSchedule(sc.id, freq: choice.freq, interval: choice.interval,
              endDate: Value(choice.end == null ? null : dateKey(choice.end!)), autoPost: choice.autoPost);
          if (choice.time != sc.time) await repo.setScheduleTime(sc.id, choice.time);
        }
      case 'time':
        final t = await showOptionsSheet<String>(context, title: s.scheduleTime, options: [
          (label: s.noTime, sub: null, trailing: null, value: '', selected: sc.time == null),
          (label: sc.time == null ? s.scheduleTime : '${s.scheduleTime}: ${sc.time}', sub: s.scheduleTimeHint, trailing: null, value: 'pick', selected: sc.time != null),
        ]);
        if (t == null || !context.mounted) return;
        if (t.isEmpty) {
          await repo.setScheduleTime(sc.id, null);
        } else {
          final v = await pickTime(context, sc.time);
          if (v != null) await repo.setScheduleTime(sc.id, v);
        }
      case 'auto':
        await repo.updateSchedule(sc.id, autoPost: !sc.autoPost);
      case 'remind':
        final v = await showOptionsSheet<int>(context, title: s.scheduleRemind, options: [
          (label: s.remindDefault, sub: null, trailing: null, value: -2, selected: sc.remindDays == null),
          (label: s.remindNone, sub: null, trailing: null, value: -1, selected: sc.remindDays == -1),
          for (final d in const [0, 1, 2, 3, 5, 7])
            (label: d == 0 ? s.remindToday : s.remindBeforeDays(d), sub: null, trailing: null, value: d, selected: sc.remindDays == d),
        ]);
        if (v != null) await repo.setScheduleRemind(sc.id, v == -2 ? null : v);
      case 'end':
        await repo.deleteSchedule(sc.id);
    }
  }
}


/// «Nuevo» en Programados: un movimiento que se repite o una aportación a inversión (con su asistente).
Future<void> _newSchedule(BuildContext context, WidgetRef ref) async {
  final s = context.s;
  final hasInvest = (ref.read(accountsProvider).value ?? const [])
      .any((b) => isInvestLike(b.account));
  final r = hasInvest
      ? await showOptionsSheet<String>(context, title: s.scheduleKindQ, options: [
          (label: s.scheduleNormal, sub: s.scheduleNormalSub, trailing: null, value: 'normal', selected: false),
          (label: s.scheduleInvest, sub: s.scheduleInvestSub, trailing: null, value: 'invest', selected: false),
        ])
      : 'normal';
  if (r == null || !context.mounted) return;
  if (r == 'invest') return openContributionPicker(context, ref);
  await QuickEntryPage.open(context, startRepeating: true);
}
