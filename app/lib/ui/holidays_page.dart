import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/business_days.dart';
import '../core/ids.dart';
import '../l10n/strings.dart';
import '../state/providers.dart';
import 'kit.dart';
import 'theme.dart';

/// Días hábiles y festivos (para las aportaciones y los programados «en día hábil»): de qué región, los de este año y
/// el que viene, y los que se añaden o quitan a mano. Se guardan en los ajustes (viajan con la sincronización).
class HolidaysPage extends ConsumerStatefulWidget {
  const HolidaysPage({super.key});

  @override
  ConsumerState<HolidaysPage> createState() => _HolidaysPageState();
}

class _HolidaysPageState extends ConsumerState<HolidaysPage> {
  BusinessCalendar? cal;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final c = await ref.read(repositoryProvider).recurring.calendar();
    if (mounted) setState(() => cal = c);
  }

  Future<void> _save({String? region, Set<String>? extra, Set<String>? removed}) async {
    final repo = ref.read(repositoryProvider);
    if (region != null) await repo.setPref(BusinessCalendar.regionPref, region);
    if (extra != null) await repo.setPref(BusinessCalendar.extraPref, BusinessCalendar.joinDates(extra));
    if (removed != null) await repo.setPref(BusinessCalendar.removedPref, BusinessCalendar.joinDates(removed));
    // Lo programado en día hábil que aún no se ha pagado se recoloca con los festivos nuevos.
    await repo.recurring.runAll();
    await _load();
  }

  Future<void> _add() async {
    final now = DateTime.now();
    final d = await showDatePicker(context: context, firstDate: DateTime(now.year - 1), lastDate: DateTime(now.year + 2, 12, 31), initialDate: now);
    if (d == null || cal == null) return;
    final k = dateKey(d);
    await _save(extra: {...cal!.extra, k}, removed: {...cal!.removed}..remove(k));
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final c = cal;
    final year = DateTime.now().year;
    return Scaffold(
      appBar: AppBar(title: Text(s.holidays, style: T.tx(20, FontWeight.w800, T.text)), backgroundColor: T.bg),
      body: c == null
          ? const SizedBox.shrink()
          : MaxWidth(child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
              Text(s.holidaysHint, style: T.tx(13, FontWeight.w500, T.textDim).copyWith(height: 1.45)),
              const SizedBox(height: 14),
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: [ButtonSegment(value: 'madrid', label: Text(s.regionMadrid)), ButtonSegment(value: 'es', label: Text(s.regionSpain))],
                selected: {c.region},
                onSelectionChanged: (v) => _save(region: v.first),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(onPressed: _add, icon: const Icon(Icons.add_rounded), label: Text(s.addHoliday)),
              ),
              for (final y in [year, year + 1]) ...[
                SectionLabel('$y'),
                Panel(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(children: [
                    for (final k in ({...c.computed(y).keys, ...c.extra.where((x) => x.startsWith('$y-'))}.toList()..sort()))
                      _row(context, c, k, c.computed(y)[k]),
                  ]),
                ),
              ],
            ])),
    );
  }

  Widget _row(BuildContext context, BusinessCalendar c, String k, String? name) {
    final s = context.s;
    final removed = c.removed.contains(k);
    final added = name == null;
    return SwitchListTile(
      dense: true,
      title: Text(s.weekdayShortDate(parseDateKey(k)),
          style: T.tx(14, FontWeight.w600, removed ? T.textFaint : T.text).copyWith(decoration: removed ? TextDecoration.lineThrough : null)),
      subtitle: Text(added ? s.addedByYou : (removed ? s.notAHoliday : name), style: T.tx(12, FontWeight.w500, T.textDim)),
      value: !removed,
      onChanged: (on) {
        if (added) {
          // Un festivo puesto a mano: al apagarlo, se quita sin más.
          if (!on) _save(extra: {...c.extra}..remove(k));
        } else {
          _save(removed: on ? ({...c.removed}..remove(k)) : {...c.removed, k});
        }
      },
    );
  }
}
