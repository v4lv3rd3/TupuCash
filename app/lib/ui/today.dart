import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/ids.dart';
import '../core/money.dart';
import '../data/repository.dart';
import '../l10n/strings.dart';
import '../l10n/sync_strings.dart';
import '../state/providers.dart';
import '../state/sharing.dart';
import 'calendar.dart';
import 'debts.dart';
import 'jar_picker.dart';
import 'txn_pages.dart';
import 'pending.dart';
import 'sync_refresh.dart';
import 'theme.dart';
import 'update_ui.dart';
import 'txn_actions.dart';
import 'widgets.dart';
import 'wide.dart';
import 'guide.dart';

/// Suma de un día para la cabecera: ingresos − gastos (sin transferencias, ajustes ni saldos iniciales).
int daySum(List<TxnView> list) =>
    list.where((v) => v.txn.kind == 'expense' || v.txn.kind == 'income').fold(0, (x, v) => x + v.displayMinor);

/// Pantalla «Hoy»: fecha (abre el calendario), «+», lo de hoy y lo de mañana.
class TodayPage extends ConsumerWidget {
  final VoidCallback? onAdded;
  const TodayPage({super.key, this.onAdded});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final locale = Localizations.localeOf(context).languageCode;
    final now = DateTime.now();
    final today = dateKey(now);
    final tomorrow = dateKey(addDays(now, 1));
    final jar = ref.watch(currentJarProvider);
    final list = ref.watch(rangeTxnsProvider((today, tomorrow))).value ?? const <TxnView>[];
    final showSummary = ref.watch(settingsProvider.select((x) => x.todaySummary));
    final totals = ref.watch(monthTotalsProvider(monthOf(now))).value ?? (income: 0, expense: 0);
    if (jar == null) return const SizedBox.shrink();
    final cur = jar.baseCurrency;
    final todays = list.where((v) => v.txn.date == today).toList();
    final tomorrows = list.where((v) => v.txn.date == tomorrow).toList();
    final weekday = MaterialLocalizations.of(context).formatFullDate(now).split(',').first;

    Widget dayBlock(String label, List<TxnView> items, {String? empty}) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 18, 6, 8),
            child: Row(children: [
              Expanded(child: Text(label, style: T.tx(13, FontWeight.w700, T.textDim))),
              if (items.isNotEmpty) Text(Money.format(daySum(items), cur, locale: locale, signed: true), style: T.tx(13, FontWeight.w600, T.textDim)),
            ]),
          ),
          if (items.isEmpty && empty != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 28),
              child: Center(child: Text(empty, style: T.tx(15, FontWeight.w600, T.textFaint))),
            )
          else
            Panel(
              padding: const EdgeInsets.symmetric(vertical: 4),
              radius: 24,
              child: Column(children: [for (final (i, v) in items.indexed) i == 0 ? GuideTarget('today.first', child: SwipeableTxnTile(v)) : SwipeableTxnTile(v)]),
            ),
        ]);

    final listView = SafeArea(
      bottom: false,
      child: SyncRefresh(child: ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.fromLTRB(16, 12, 16, 104), children: [
        Row(children: [
          Expanded(
            child: Semantics(
              button: true,
              label: '${s.openCalendar}, $weekday ${now.day}',
              excludeSemantics: true,
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => Navigator.push(context, appPageRoute(maxWidth: 1200, name: 'CalendarPage', builder: (_) => const CalendarPage())),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                  child: Row(children: [
                    Text('${now.day}', style: T.tx(56, FontWeight.w800, T.text).copyWith(height: 1, letterSpacing: -2)),
                    Container(width: 2, height: 52, margin: const EdgeInsets.symmetric(horizontal: 14), color: T.outline),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        FittedBox(
                            fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(weekday, maxLines: 1, style: T.tx(18, FontWeight.w600, T.text))),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(locale == 'en' ? s.monthYear(now) : s.monthYear(now).toLowerCase(),
                              maxLines: 1, style: T.tx(18, FontWeight.w600, T.textDim)),
                        ),
                      ]),
                    ),
                  ]),
                ),
              ),
            ),
          ),
          const PrivacyButton(),
          IconButton(
            tooltip: s.searchTxns,
            onPressed: () => Navigator.push(context, appPageRoute(name: 'SearchPage', builder: (_) => const SearchPage())),
            icon: const Icon(Icons.search_rounded, size: 26),
          ),
        ]),
        const SizedBox(height: 10),
        const Align(alignment: Alignment.centerLeft, child: GuideTarget('today.jar', child: JarChip(maxWidth: 220))),
        if (!ref.watch(canEditJarProvider)) ...[
          const SizedBox(height: 10),
          Panel(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            radius: 18,
            child: Row(children: [
              Icon(Icons.visibility_rounded, color: T.textDim, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text.rich(TextSpan(children: [
                  TextSpan(text: '${s.readOnly} · ', style: T.tx(13, FontWeight.w800, T.text)),
                  TextSpan(text: s.readOnlyJar, style: T.tx(13, FontWeight.w500, T.textDim)),
                ])),
              ),
            ]),
          ),
        ],
        if (showSummary) ...[
          const SizedBox(height: 14),
          SummaryPanel(income: totals.income, expense: totals.expense, currency: cur),
        ],
        const UpdateBanner(),
        const DebtsReminder(),
        const PendingSection(),
        dayBlock(s.today_, todays.where((v) => v.txn.status != 'planned').toList(), empty: s.nothingToday),
        if (tomorrows.isNotEmpty) dayBlock(s.tomorrow, tomorrows),
      ])),
    );
    if (!isWideLayout(context)) return listView;
    // Pantalla ancha: la lista a la izquierda y el detalle del movimiento elegido a la derecha.
    final selected = ref.watch(selectedTxnProvider);
    final open = list.where((v) => v.txn.id == selected).firstOrNull;
    return TwoPane(
      list: TxnSelectScope(child: listView),
      detail: open == null ? null : TxnDetailPane(open, key: ValueKey(open.txn.id)),
      emptyIcon: Icons.receipt_long_outlined,
      emptyText: s.pickTxnToSee,
    );
  }
}
