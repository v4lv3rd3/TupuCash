import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/ids.dart';
import '../core/money.dart';
import '../data/budget.dart' show BudgetKind;
import '../data/db.dart';
import '../data/debts.dart';
import '../data/exporters.dart';
import '../data/inflation.dart';
import '../data/reports.dart';
import '../data/repository.dart';
import '../l10n/strings.dart';
import '../platform/deliver_file.dart';
import '../state/providers.dart';
import 'budget.dart' show barLabel;
import 'charts.dart';
import 'fund.dart' show isInvestLike;
import 'inflation_page.dart';
import 'theme.dart';
import 'widgets.dart';
import 'guide.dart';

enum ReportType {
  incomeExpense,
  categoryTrend,
  comparison,
  savingsRate,
  cashFlow,
  projected,
  fixedVariable,
  assetsLiabilities,
  netWorth,
  inflation,
  investments,
  interest,
  debt,
  personalDebts,
  transactions,
  scheduled,
}

extension ReportTypeX on ReportType {
  String title(S s) => switch (this) {
        ReportType.incomeExpense => s.rIncomeExpense,
        ReportType.categoryTrend => s.rCategoryTrend,
        ReportType.comparison => s.rComparison,
        ReportType.savingsRate => s.rSavingsRate,
        ReportType.cashFlow => s.rCashFlow,
        ReportType.projected => s.rProjected,
        ReportType.fixedVariable => s.rFixedVariable,
        ReportType.assetsLiabilities => s.rAssetsLiabilities,
        ReportType.netWorth => s.rNetWorth,
        ReportType.inflation => s.rInflation,
        ReportType.investments => s.rInvestments,
        ReportType.interest => s.rInterest,
        ReportType.debt => s.rDebt,
        ReportType.personalDebts => s.rPersonalDebts,
        ReportType.transactions => s.rTransactions,
        ReportType.scheduled => s.rScheduled,
      };
  IconData get icon => switch (this) {
        ReportType.incomeExpense => Icons.donut_large_rounded,
        ReportType.categoryTrend => Icons.stacked_bar_chart_rounded,
        ReportType.comparison => Icons.compare_arrows_rounded,
        ReportType.savingsRate => Icons.savings_rounded,
        ReportType.cashFlow => Icons.waterfall_chart_rounded,
        ReportType.projected => Icons.timeline_rounded,
        ReportType.fixedVariable => Icons.push_pin_rounded,
        ReportType.assetsLiabilities => Icons.balance_rounded,
        ReportType.netWorth => Icons.area_chart_rounded,
        ReportType.inflation => Icons.show_chart_rounded,
        ReportType.investments => Icons.trending_up_rounded,
        ReportType.interest => Icons.percent_rounded,
        ReportType.debt => Icons.credit_score_rounded,
        ReportType.personalDebts => Icons.handshake_rounded,
        ReportType.transactions => Icons.receipt_long_rounded,
        ReportType.scheduled => Icons.event_repeat_rounded,
      };
  bool get hasView => const {ReportType.incomeExpense, ReportType.assetsLiabilities, ReportType.cashFlow, ReportType.comparison}.contains(this);
  bool get hasFilter => const {
        ReportType.incomeExpense,
        ReportType.transactions,
        ReportType.comparison,
        ReportType.cashFlow,
        ReportType.projected,
        ReportType.categoryTrend,
        ReportType.savingsRate,
        ReportType.fixedVariable,
        ReportType.inflation,
      }.contains(this);

  /// Informes que no dependen del periodo (se ven enteros, desde el principio).
  bool get wholeHistory => this == ReportType.inflation;
  bool get hasExport => this == ReportType.transactions || this == ReportType.scheduled;

  /// Informes que se ven por meses: el periodo se ajusta a meses completos.
  bool get monthly => const {ReportType.categoryTrend, ReportType.savingsRate, ReportType.fixedVariable, ReportType.interest, ReportType.cashFlow}.contains(this);

  Period defaultPeriod() {
    final now = DateTime.now();
    final last12 = Period(DateTime(now.year - 1, now.month + 1, 1), Period.month(now).to);
    return switch (this) {
      ReportType.netWorth || ReportType.cashFlow || ReportType.debt || ReportType.investments => last12,
      ReportType.categoryTrend || ReportType.savingsRate || ReportType.fixedVariable || ReportType.interest => last12,
      ReportType.personalDebts => Period(DateTime(now.year - 5, 1, 1), DateTime(now.year, now.month, now.day)),
      ReportType.projected => Period(DateTime(now.year, now.month - 3, 1), DateTime(now.year, now.month + 7, 0)),
      ReportType.scheduled => Period(DateTime(now.year, now.month, now.day), DateTime(now.year, now.month + 1, now.day)),
      _ => Period.month(now),
    };
  }
}

/// Grupos de la pestaña Informes.
List<(String, List<ReportType>)> reportGroups(S s) => [
      (s.rgSpending, const [ReportType.incomeExpense, ReportType.categoryTrend, ReportType.comparison, ReportType.fixedVariable, ReportType.transactions]),
      (s.rgSaving, const [ReportType.savingsRate, ReportType.cashFlow, ReportType.projected, ReportType.scheduled]),
      (s.rgWealth, const [ReportType.assetsLiabilities, ReportType.netWorth, ReportType.inflation]),
      (s.rgInvest, const [ReportType.investments, ReportType.interest]),
      (s.rgDebts, const [ReportType.debt, ReportType.personalDebts]),
    ];

/// Pestaña Informes: tarjetas agrupadas por tema.
class ReportsPage extends ConsumerWidget {
  const ReportsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    return SafeArea(
      bottom: false,
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 14, 16, 24), children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
          child: Text(s.reports, style: T.tx(26, FontWeight.w800, T.text).copyWith(letterSpacing: -0.5)),
        ),
        for (final (group, types) in reportGroups(s)) ...[
          SectionLabel(group),
          LayoutBuilder(builder: (ctx, c) {
            final cols = c.maxWidth > 640 ? 3 : 2;
            const gap = 10.0;
            final w = (c.maxWidth - gap * (cols - 1)) / cols;
            return Wrap(spacing: gap, runSpacing: gap, children: [
              for (final t in types)
                SizedBox(width: w, child: t == ReportType.incomeExpense ? GuideTarget('rpt.card0', child: _ReportCard(type: t)) : _ReportCard(type: t)),
            ]);
          }),
        ],
      ]),
    );
  }
}

class _ReportCard extends StatelessWidget {
  final ReportType type;
  const _ReportCard({required this.type});

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final a = context.accent;
    return Material(
      color: T.surf1,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.push(context, appPageRoute(name: 'ReportPage', builder: (_) => ReportPage(type: type))),
        child: SizedBox(
          height: 150,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 12, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(color: a.container, borderRadius: BorderRadius.circular(13)),
                child: Icon(type.icon, color: a.color, size: 21),
              ),
              const Spacer(),
              Text(type.title(s), maxLines: 2, overflow: TextOverflow.ellipsis, style: T.tx(14, FontWeight.w800, T.text).copyWith(height: 1.2)),
              const SizedBox(height: 2),
              Text(s.rShort(type.name), maxLines: 2, overflow: TextOverflow.ellipsis, style: T.tx(12, FontWeight.w500, T.textDim).copyWith(height: 1.25)),
            ]),
          ),
        ),
      ),
    );
  }
}

class ReportPage extends ConsumerStatefulWidget {
  final ReportType type;
  const ReportPage({super.key, required this.type});

  @override
  ConsumerState<ReportPage> createState() => _ReportPageState();
}

class _ReportPageState extends ConsumerState<ReportPage> {
  late Period period = widget.type.defaultPeriod();
  Set<String> accounts = {};
  bool alt = false;
  List<TxnView> lastTxns = const [];
  String? trendCat; // evolución por categoría: categoría raíz elegida (null = todos los gastos)
  bool inflAll = false; // informe de inflación: todas las cuentas (si no, ahorro e inversión)

  ReportsRepo get rr => ReportsRepo(ref.read(repositoryProvider));
  String get jarId => ref.read(currentJarIdProvider);

  Future<void> _pickPreset() async {
    final s = context.s;
    final now = DateTime.now();
    final first = await ref.read(repositoryProvider).firstTxnDate(jarId);
    if (!mounted) return;
    final presets = <(String, Period)>[
      (s.pThisMonth, Period.month(now)),
      (s.pLastMonth, Period.month(DateTime(now.year, now.month - 1))),
      (s.pThisQuarter, Period.quarter(now)),
      (s.pThisYear, Period.year(now.year)),
      (s.pLastYear, Period.year(now.year - 1)),
      (s.pLast12, Period(DateTime(now.year - 1, now.month + 1, 1), Period.month(now).to)),
      if (widget.type == ReportType.projected || widget.type == ReportType.scheduled)
        (s.pNext6, Period(DateTime(now.year, now.month, now.day), DateTime(now.year, now.month + 6, now.day))),
      (s.pAll, Period(first == null ? DateTime(now.year, 1, 1) : DateTime(parseDateKey(first).year, 1, 1), Period.month(now).to)),
    ];
    final r = await showOptionsSheet<int>(context, title: s.periodPresets, options: [
      for (var i = 0; i < presets.length; i++) (label: presets[i].$1, sub: null, trailing: null, value: i, selected: false),
    ]);
    if (r != null) setState(() => period = presets[r].$2);
  }

  Future<void> _pickDate(bool isStart) async {
    final d = await showDatePicker(
      context: context,
      initialDate: isStart ? period.from : period.to,
      firstDate: DateTime(2000),
      lastDate: DateTime(DateTime.now().year + 10),
    );
    if (d == null) return;
    setState(() {
      period = isStart ? Period(d, d.isAfter(period.to) ? d : period.to) : Period(d.isBefore(period.from) ? d : period.from, d);
    });
  }

  Future<void> _filter() async {
    final s = context.s;
    final all = ref.read(accountsProvider).value ?? const <AccountBalance>[];
    final sel = {...accounts};
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(
              title: Text(s.filter, style: T.tx(18, FontWeight.w800, T.text)),
              trailing: TextButton(onPressed: () => setSt(sel.clear), child: Text(s.allAccounts)),
            ),
            Flexible(
              child: ListView(shrinkWrap: true, children: [
                for (final b in all)
                  CheckboxListTile(
                    value: sel.contains(b.account.id),
                    onChanged: (v) => setSt(() => v == true ? sel.add(b.account.id) : sel.remove(b.account.id)),
                    title: Text(b.account.name, style: T.tx(15, FontWeight.w600, T.text)),
                  ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(s.save),
              ),
            ),
          ]),
        ),
      ),
    );
    if (ok == true) setState(() => accounts = sel);
  }

  Future<void> _export() async {
    final s = context.s;
    final locale = Localizations.localeOf(context).languageCode;
    final format = await showOptionsSheet<String>(context, title: s.export, options: [
      (label: 'CSV', sub: s.exportCsvSub, trailing: null, value: 'csv', selected: false),
      (label: 'PDF', sub: s.exportPdfSub, trailing: null, value: 'pdf', selected: false),
      (label: 'QIF', sub: s.exportQifSub, trailing: null, value: 'qif', selected: false),
    ]);
    if (format == null) return;
    final base = 'tupucash-${widget.type.name}-${period.fromKey}_${period.toKey}';
    final Uint8List bytes;
    final String mime, ext;
    switch (format) {
      case 'pdf':
        final font = pw.Font.ttf(await rootBundle.load('assets/fonts/PlusJakartaSans.ttf'));
        bytes = await toPdf(
          title: widget.type.title(s),
          subtitle: '${s.shortDate(period.from)} ${period.from.year} – ${s.shortDate(period.to)} ${period.to.year} · ${ref.read(currentJarProvider)?.name ?? ''}',
          views: lastTxns,
          concept: (v) => _catLabel(s, v).replaceAll('→', '>'),
          money: (m, c) => Money.format(m, c, locale: locale),
          headers: [s.date, s.concept, s.account, s.amount],
          totalLabel: s.total,
          font: font,
        );
        (mime, ext) = ('application/pdf', 'pdf');
      case 'qif':
        bytes = Uint8List.fromList(utf8.encode(toQif(lastTxns)));
        (mime, ext) = ('application/qif', 'qif');
      default:
        final csv = ReportsRepo.toCsv(lastTxns, category: (v) => _catLabel(s, v));
        bytes = Uint8List.fromList(utf8.encode('\uFEFF$csv')); // BOM: Excel abre bien los acentos
        (mime, ext) = ('text/csv', 'csv');
    }
    // En el móvil, «Compartir»; en el navegador, se descarga.
    await deliverFile('$base.$ext', bytes, mime: mime, subject: widget.type.title(s));
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final t = widget.type;
    ref.watch(currentJarIdProvider);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: T.bg,
        title: Text(t.title(s), maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tx(19, FontWeight.w800, T.text)),
        actions: [
          GuideTarget('rpt.help', child: IconButton(tooltip: s.reportHelpTooltip, onPressed: () => showReportHelp(context, t), icon: const Icon(Icons.help_outline_rounded))),
          if (t.hasView) IconButton(tooltip: s.changeView, onPressed: () => setState(() => alt = !alt), icon: Icon(alt ? Icons.notes_rounded : Icons.donut_large_rounded)),
          if (t.hasExport) GuideTarget('rpt.export', child: IconButton(tooltip: s.export, onPressed: _export, icon: const Icon(Icons.ios_share_rounded))),
          if (t.hasFilter)
            IconButton(
              tooltip: s.filter,
              onPressed: _filter,
              icon: Icon(accounts.isEmpty ? Icons.filter_alt_outlined : Icons.filter_alt_rounded, color: accounts.isEmpty ? null : context.accent.color),
            ),
        ],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
        if (!t.wholeHistory) ...[
          _PeriodBar(period: period, onStart: () => _pickDate(true), onEnd: () => _pickDate(false), onMore: _pickPreset,
              onPrev: () => setState(() => period = period.shift(-1)), onNext: () => setState(() => period = period.shift(1))),
          const SizedBox(height: 14),
        ],
        FutureBuilder<Widget>(
          key: ValueKey('${t.name}|${period.fromKey}|${period.toKey}|$accounts|$alt|$trendCat|$inflAll|'
              '${t == ReportType.inflation ? '${ref.watch(inflationProvider.select((x) => (x.enabled, x.series.latest, x.futurePct)))}' : ''}|'
              '${ref.watch(accountsProvider).value?.length}'),
          future: _content(context),
          builder: (ctx, snap) => snap.hasData
              ? snap.data!
              : const Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator())),
        ),
      ]),
    );
  }

  Future<Widget> _content(BuildContext context) async {
    final s = context.s;
    final locale = Localizations.localeOf(context).languageCode;
    final jar = ref.read(currentJarProvider)!;
    final base = jar.baseCurrency;
    final accentColor = context.accent.color; // antes de los await
    String fmt(int v) => Money.format(v, base, locale: locale);
    String compact(double v) => axisLabel(v, Localizations.localeOf(context).languageCode);

    final allAccounts = (ref.read(accountsProvider).value ?? const <AccountBalance>[]).map((b) => b.account).toList();
    final filtered = accounts.isEmpty ? null : accounts;
    Widget empty() => Padding(padding: const EdgeInsets.all(40), child: Center(child: Text(s.noData, style: T.tx(14, FontWeight.w500, T.textDim))));

    switch (widget.type) {
      case ReportType.incomeExpense:
        final exp = await rr.breakdown(jarId, period, 'expense', accountIds: filtered, investmentName: s.investment);
        final inc = await rr.breakdown(jarId, period, 'income', accountIds: filtered);
        final te = exp.fold(0, (a, c) => a + c.amount), ti = inc.fold(0, (a, c) => a + c.amount);
        if (te == 0 && ti == 0) return empty();
        final maxV = te > ti ? te : ti;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (!alt) ...[
            _TotalBar(label: s.income, value: fmt(ti), fraction: ti / maxV, color: T.income),
            const SizedBox(height: 10),
            _TotalBar(label: s.expenses, value: fmt(te), fraction: te / maxV, color: T.warning),
          ] else
            Center(
              child: DonutChart(
                semanticLabel: '${s.income} ${fmt(ti)}, ${s.expenses} ${fmt(te)}',
                segments: [(ti.toDouble(), T.income), (te.toDouble(), T.warning)],
                center: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(fmt(ti - te), style: T.tx(18, FontWeight.w800, T.text)),
                  Text(ti >= te ? s.profit : s.loss, style: T.tx(12, FontWeight.w700, T.textDim)),
                ]),
              ),
            ),
          const SizedBox(height: 18),
          if (exp.isNotEmpty) _CategoryList(title: s.expenses, total: te, rows: exp, fmt: fmt, period: period, accountIds: filtered),
          if (inc.isNotEmpty) _CategoryList(title: s.income, total: ti, rows: inc, fmt: fmt, period: period, accountIds: filtered),
        ]);

      case ReportType.assetsLiabilities:
        final series = await rr.balanceSeries(jarId, Period(period.to, period.to), allAccounts, points: 1);
        final last = series.isEmpty ? <String, int>{} : series.last.$2;
        const liabilityGroups = {'credit_card', 'liability'};
        var assets = 0, liab = 0;
        for (final a in allAccounts) {
          final v = last[a.id] ?? 0;
          if (liabilityGroups.contains(a.group)) {
            liab += -v;
          } else {
            assets += v;
          }
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (!alt) ...[
            _TotalBar(label: s.assets, value: fmt(assets), fraction: 1, color: T.income),
            const SizedBox(height: 10),
            _TotalBar(label: s.liabilities, value: fmt(liab), fraction: assets == 0 ? 0 : (liab / assets).clamp(0, 1), color: T.warning),
          ] else
            Center(
              child: DonutChart(
                semanticLabel: '${s.assets} ${fmt(assets)}, ${s.liabilities} ${fmt(liab)}',
                segments: [(assets.toDouble(), T.income), (liab.toDouble(), T.warning)],
                center: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(fmt(assets - liab), style: T.tx(18, FontWeight.w800, T.text)),
                  Text(s.netWorth.toUpperCase(), style: T.tx(11, FontWeight.w700, T.textDim)),
                ]),
              ),
            ),
          const SizedBox(height: 16),
          Panel(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(children: [
              for (final a in allAccounts.where((a) => (last[a.id] ?? 0) != 0))
                ListTile(
                  title: Text(a.name, style: T.tx(14, FontWeight.w600, T.text)),
                  subtitle: Text(s.groupLabel(a.group), style: T.tx(12, FontWeight.w500, T.textDim)),
                  trailing: Text(fmt(last[a.id]!), style: T.tx(14, FontWeight.w700, T.text)),
                ),
            ]),
          ),
        ]);

      case ReportType.netWorth:
        final which = allAccounts;
        if (which.isEmpty) return empty();
        final series = await rr.balanceSeries(jarId, period, which);
        final values = [for (final p in series) p.$2.values.fold(0, (a, b) => a + b) / 100];
        if (values.isEmpty) return empty();
        return Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(fmt((values.last * 100).round()), style: T.tx(26, FontWeight.w800, T.text)),
            const SizedBox(height: 12),
            LineChart(
              series: [Series(widget.type.title(s), accentColor, values)],
              area: true,
              startLabel: '${s.shortDate(period.from)} ${period.from.year}',
              endLabel: '${s.shortDate(period.to)} ${period.to.year}',
              yLabel: compact,
            ),
          ]),
        );

      case ReportType.projected:
        final which = allAccounts.where((a) => a.group == 'available' && (filtered == null || filtered.contains(a.id))).toList();
        if (which.isEmpty) return empty();
        final series = await rr.balanceSeries(jarId, period, which, includePlanned: true);
        final today = dateKey(DateTime.now());
        final idx = series.indexWhere((p) => dateKey(p.$1).compareTo(today) > 0);
        final colors = T.categoryColors;
        final lines = [
          for (var i = 0; i < which.length; i++)
            Series(which[i].name, colors[i % colors.length], [for (final p in series) (p.$2[which[i].id] ?? 0) / 100]),
        ];
        return Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            LineChart(
              series: lines,
              forecastFrom: idx <= 0 ? null : idx - 1,
              startLabel: '${s.shortDate(period.from)} ${period.from.year}',
              endLabel: '${s.shortDate(period.to)} ${period.to.year}',
              yLabel: compact,
              height: 300,
            ),
            const SizedBox(height: 12),
            Wrap(spacing: 12, runSpacing: 6, children: [
              for (final l in lines)
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Container(width: 10, height: 10, decoration: BoxDecoration(color: l.color, borderRadius: BorderRadius.circular(3))),
                  const SizedBox(width: 6),
                  Text('${l.label} · ${fmt((l.values.last * 100).round())}', style: T.tx(12, FontWeight.w600, T.textDim)),
                ]),
            ]),
          ]),
        );

      case ReportType.comparison:
        final prev = alt
            ? Period(DateTime(period.from.year - 1, period.from.month, period.from.day), DateTime(period.to.year - 1, period.to.month, period.to.day))
            : period.previous;
        Future<Widget> section(String kind, String title) async {
          final cur = await rr.breakdown(jarId, period, kind, accountIds: filtered, investmentName: s.investment);
          final old = await rr.breakdown(jarId, prev, kind, accountIds: filtered, investmentName: s.investment);
          final oldMap = <String, int>{for (final r in old) r.category.id: r.amount, for (final r in old) for (final c in r.children) c.category.id: c.amount};
          final ids = {...cur.map((r) => r.category.id)};
          final rows = [...cur, for (final r in old) if (!ids.contains(r.category.id)) CategoryAmount(r.category, 0)];
          if (rows.isEmpty) return const SizedBox.shrink();
          Widget row(String name, int now, int before, {bool sub = false}) {
            final diff = now - before;
            return Container(
              color: sub ? T.surf1 : T.surf2,
              padding: EdgeInsets.fromLTRB(sub ? 28 : 12, 10, 12, 10),
              child: Row(children: [
                Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tx(14, sub ? FontWeight.w500 : FontWeight.w700, T.text))),
                SizedBox(width: 96, child: Text(fmt(now), textAlign: TextAlign.end, style: T.tx(13, FontWeight.w600, T.text))),
                SizedBox(
                  width: 104,
                  child: Text('${diff > 0 ? '↑' : diff < 0 ? '↓' : ''} ${fmt(diff.abs())}', textAlign: TextAlign.end,
                      style: T.tx(13, FontWeight.w700, diff == 0 ? T.textDim : ((diff > 0) == (kind == 'expense') ? T.expense : T.income))),
                ),
              ]),
            );
          }

          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(padding: const EdgeInsets.fromLTRB(4, 14, 4, 6), child: Text(title.toUpperCase(), style: T.tx(13, FontWeight.w800, T.textDim))),
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Column(children: [
                for (final r in rows) ...[
                  row(r.category.name, r.amount, oldMap[r.category.id] ?? 0),
                  for (final c in r.children) row(c.category.name, c.amount, oldMap[c.category.id] ?? 0, sub: true),
                ],
              ]),
            ),
          ]);
        }

        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(s.vsPeriod('${s.shortDate(prev.from)} ${prev.from.year}', '${s.shortDate(prev.to)} ${prev.to.year}'),
              style: T.tx(13, FontWeight.w600, T.textDim)),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: Text(s.category, style: T.tx(12, FontWeight.w800, T.textDim))),
            SizedBox(width: 96, child: Text(s.amount, textAlign: TextAlign.end, style: T.tx(12, FontWeight.w800, T.textDim))),
            SizedBox(width: 104, child: Text(s.difference, textAlign: TextAlign.end, style: T.tx(12, FontWeight.w800, T.textDim))),
          ]),
          await section('expense', s.expenses),
          await section('income', s.income),
        ]);

      case ReportType.categoryTrend:
        final months = await rr.monthly(jarId, period, accountIds: filtered);
        final cats = {
          for (final c in await ref.read(repositoryProvider).db.select(ref.read(repositoryProvider).db.categories).get()) c.id: c,
          Repository.investmentCategoryId: Repository.investmentCategory(jarId, s.investment),
        };
        final totals = <String, int>{};
        for (final m in months) {
          m.expenseByRoot.forEach((k, v) => totals[k] = (totals[k] ?? 0) + v);
        }
        final roots = totals.entries.where((e) => e.value > 0 && cats[e.key] != null).toList()..sort((a, b) => b.value.compareTo(a.value));
        if (roots.isEmpty) return empty();
        final selected = roots.any((e) => e.key == trendCat) ? trendCat : null; // null = todos los gastos
        int valueOf(MonthFlow m) => selected == null ? m.expense : (m.expenseByRoot[selected] ?? 0);
        final values = [for (final m in months) valueOf(m)];
        final total = values.fold(0, (a, b) => a + b);
        final avg = (total / months.length).round();
        final maxI = values.indexOf(values.reduce((a, b) => a > b ? a : b));
        Widget catChip(String? id, String label) => Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                label: Text(label),
                selected: selected == id,
                showCheckmark: false,
                onSelected: (_) => setState(() => trendCat = id),
              ),
            );
        final names = [for (final m in months) _monthLabel(s, m.month, year: true)];
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [catChip(null, s.allExpenses), for (final e in roots) catChip(e.key, cats[e.key]!.name)]),
          ),
          const SizedBox(height: 12),
          _BarReport(
            items: [for (var i = 0; i < months.length; i++) (_barMonth(s, months[i].month, months.length), values[i] / 100)],
            initial: maxI,
            upColor: accentColor,
            valueLabel: (v) => axisLabel(v, locale),
            names: names,
            above: (_) => const SizedBox.shrink(),
            below: (p) {
              // Todo el periodo: la media por categoría; un mes elegido: lo de ese mes.
              final rows = p == null
                  ? [for (final e in roots) (e.key, (e.value / months.length).round())]
                  : ([for (final e in months[p].expenseByRoot.entries) if (e.value > 0 && cats[e.key] != null) (e.key, e.value)]
                    ..sort((a, b) => b.$2.compareTo(a.$2)));
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const SizedBox(height: 12),
                p == null
                    ? _Stats([(s.monthlyAverage, fmt(avg)), (s.total, fmt(total)), (s.highestMonth, '${_monthLabel(s, months[maxI].month)} · ${fmt(values[maxI])}')])
                    : _Stats([
                        (s.thisMonth_, fmt(values[p])),
                        (s.vsAverage, Money.format(values[p] - avg, base, locale: locale, signed: true)),
                        (s.ofTotal, total == 0 ? '—' : '${(values[p] * 100 / total).round()} %'),
                      ]),
                SectionLabel(p == null ? s.byCategoryAverage : s.byCategoryIn(names[p])),
                Panel(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(children: [
                    for (final (id, v) in rows)
                      ListTile(
                        dense: true,
                        selected: selected == id,
                        onTap: () => setState(() => trendCat = id),
                        title: Text(cats[id]!.name, style: T.tx(14, FontWeight.w600, T.text)),
                        trailing: Text(p == null ? '${fmt(v)}/${s.monthShort}' : fmt(v), style: T.tx(13, FontWeight.w700, T.textDim)),
                      ),
                  ]),
                ),
              ]);
            },
          ),
        ]);

      case ReportType.savingsRate:
        final months = await rr.monthly(jarId, period, accountIds: filtered);
        final inc = months.fold(0, (a, m) => a + m.income), exp = months.fold(0, (a, m) => a + m.expense);
        if (inc == 0 && exp == 0) return empty();
        String pct(double v) => '${(v * 100).toStringAsFixed(0)} %';
        final rated = months.where((m) => m.savingsRate != null).toList();
        final best = rated.isEmpty ? null : rated.reduce((a, b) => a.savingsRate! >= b.savingsRate! ? a : b);
        final worst = rated.isEmpty ? null : rated.reduce((a, b) => a.savingsRate! <= b.savingsRate! ? a : b);
        final names = [for (final m in months) _monthLabel(s, m.month, year: true)];
        return _BarReport(
          items: [for (final m in months) (_barMonth(s, m.month, months.length), ((m.savingsRate ?? 0) * 100).clamp(-200, 100).toDouble())],
          initial: months.length - 1,
          upColor: accentColor, // con el color de acento (no es ingreso ni gasto)
          valueLabel: (v) => '${v.round()} %',
          names: names,
          above: (p) {
            final i = p == null ? inc : months[p].income, e = p == null ? exp : months[p].expense;
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Panel(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(p == null ? s.savingsRateOfPeriod : s.savingsRateOf(names[p]), style: T.tx(13, FontWeight.w500, T.textDim)),
                  Text(i <= 0 ? '—' : pct((i - e) / i), style: T.tx(32, FontWeight.w800, i - e >= 0 ? T.income : T.expense)),
                  Text(s.savedOf(fmt(i - e), fmt(i)), style: T.tx(13, FontWeight.w600, T.textDim)),
                ]),
              ),
              const SizedBox(height: 12),
            ]);
          },
          below: (_) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const SizedBox(height: 12),
            if (best != null && worst != null)
              _Stats([(s.bestMonth, '${_monthLabel(s, best.month)} · ${pct(best.savingsRate!)}'), (s.worstMonth, '${_monthLabel(s, worst.month)} · ${pct(worst.savingsRate!)}')]),
            const SizedBox(height: 8),
            _MonthTable(
              headers: [s.income, s.expenses, s.rate],
              rows: [
                for (final m in months.reversed)
                  (_monthLabel(s, m.month, year: true), [fmt(m.income), fmt(m.expense), m.savingsRate == null ? '—' : pct(m.savingsRate!)], m.net >= 0),
              ],
            ),
          ]),
        );

      case ReportType.cashFlow:
        final which = allAccounts.where((a) => a.group == 'available' && (filtered == null || filtered.contains(a.id))).toList();
        if (which.isEmpty) return empty();
        if (alt) {
          // Vista alternativa: el saldo líquido día a día.
          final series = await rr.balanceSeries(jarId, period, which);
          final values = [for (final p in series) p.$2.values.fold(0, (a, b) => a + b) / 100];
          if (values.isEmpty) return empty();
          return Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(s.liquidBalance, style: T.tx(13, FontWeight.w500, T.textDim)),
              Text(fmt((values.last * 100).round()), style: T.tx(26, FontWeight.w800, T.text)),
              const SizedBox(height: 12),
              LineChart(
                series: [Series(s.liquidBalance, accentColor, values)],
                startLabel: '${s.shortDate(period.from)} ${period.from.year}',
                endLabel: '${s.shortDate(period.to)} ${period.to.year}',
                yLabel: compact,
              ),
            ]),
          );
        }
        final flow = await rr.cashFlow(jarId, period, which);
        final tin = flow.fold(0, (a, f) => a + f.$2), tout = flow.fold(0, (a, f) => a + f.$3);
        if (tin == 0 && tout == 0) return empty();
        return _BarReport(
          items: [for (final f in flow) (_barMonth(s, f.$1, flow.length), (f.$2 - f.$3) / 100)],
          initial: flow.length - 1,
          valueLabel: (v) => '${v >= 0 ? '+' : '−'}${axisLabel(v.abs(), locale)}',
          names: [for (final f in flow) _monthLabel(s, f.$1, year: true)],
          above: (p) {
            final i = p == null ? tin : flow[p].$2, o = p == null ? tout : flow[p].$3;
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _Stats([(s.inflows, fmt(i)), (s.outflows, fmt(o)), (s.netLabel, fmt(i - o))]),
              const SizedBox(height: 12),
            ]);
          },
          below: (_) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const SizedBox(height: 12),
            _MonthTable(
              headers: [s.inflows, s.outflows, s.netLabel],
              rows: [for (final f in flow.reversed) (_monthLabel(s, f.$1, year: true), [fmt(f.$2), fmt(f.$3), fmt(f.$2 - f.$3)], f.$2 >= f.$3)],
            ),
          ]),
        );

      case ReportType.fixedVariable:
        final months = await rr.monthly(jarId, period, accountIds: filtered);
        final exp = months.fold(0, (a, m) => a + m.expense), fixed = months.fold(0, (a, m) => a + m.fixedExpense);
        // Lo de una sola vez no es un compromiso fijo.
        final schedules =
            (ref.read(schedulesProvider).value ?? const []).where((x) => x.deletedAt == null && x.kind == 'expense' && x.freq != 'once').toList();
        double perMonth(String freq, int interval) => switch (freq) {
              'day' => 30.44 / interval,
              'week' => 4.345 / interval,
              'year' => 1 / 12 / interval,
              _ => 1 / interval,
            };
        final commitments = [for (final x in schedules) (x, (x.amountMinor * perMonth(x.freq, x.interval)).round())]
          ..sort((a, b) => b.$2.compareTo(a.$2));
        final committed = commitments.fold(0, (a, c) => a + c.$2);
        if (exp == 0 && commitments.isEmpty) return empty();
        final cats = {for (final c in ref.read(categoriesProvider).value ?? const <Category>[]) c.id: c.name};
        return _BarReport(
          items: [for (final m in months) (_barMonth(s, m.month, months.length), m.fixedExpense / 100)],
          initial: months.length - 1,
          upColor: T.warning,
          valueLabel: (v) => axisLabel(v, locale),
          names: [for (final m in months) _monthLabel(s, m.month, year: true)],
          above: (p) {
            final e = p == null ? exp : months[p].expense, f = p == null ? fixed : months[p].fixedExpense;
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _Stats([
                (s.fixedExpenses, '${fmt(f)}${e > 0 ? ' · ${(f * 100 / e).round()} %' : ''}'),
                (s.variableExpenses, fmt(e - f)),
              ]),
              const SizedBox(height: 12),
            ]);
          },
          below: (_) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const SizedBox(height: 4),
            Text(s.fixedBarsHint, textAlign: TextAlign.center, style: T.tx(12, FontWeight.w500, T.textDim)),
            SectionLabel(s.monthlyCommitments(fmt(committed))),
            Panel(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(children: [
                for (final (x, m) in commitments)
                  ListTile(
                    dense: true,
                    title: Text(x.note.isNotEmpty ? x.note : (cats[x.categoryId] ?? s.expenseOne), style: T.tx(14, FontWeight.w600, T.text)),
                    subtitle: Text('${Money.format(x.amountMinor, base, locale: locale)} · ${s.freqLabel(x.freq, x.interval)}', style: T.tx(12, FontWeight.w500, T.textDim)),
                    trailing: Text('${fmt(m)}/${s.monthShort}', style: T.tx(13, FontWeight.w700, T.text)),
                  ),
              ]),
            ),
          ]),
        );

      case ReportType.investments:
        final inv = allAccounts.where(isInvestLike).toList();
        if (inv.isEmpty) return empty();
        final sums = [for (final a in inv) await rr.investment(a, period.toKey)]..sort((a, b) => b.value.compareTo(a.value));
        final value = sums.fold(0, (a, x) => a + x.value), invested = sums.fold(0, (a, x) => a + x.invested);
        final series = await rr.balanceSeries(jarId, period, inv);
        final values = [for (final p in series) p.$2.values.fold(0, (a, b) => a + b) / 100];
        String pct(double? v) => v == null ? '—' : '${v >= 0 ? '+' : '−'}${(v.abs() * 100).toStringAsFixed(1).replaceAll('.', locale == 'en' ? '.' : ',')} %';
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(s.portfolioValue, style: T.tx(13, FontWeight.w500, T.textDim)),
              Text(fmt(value), style: T.tx(28, FontWeight.w800, T.text)),
              Text('${s.invested} ${fmt(invested)} · ${s.gain} ${Money.format(value - invested, base, locale: locale, signed: true)} (${pct(invested > 0 ? (value - invested) / invested : null)})',
                  style: T.tx(13, FontWeight.w700, value >= invested ? T.income : T.expense)),
              if (values.length > 1) ...[
                const SizedBox(height: 12),
                LineChart(
                  series: [Series(s.portfolioValue, accentColor, values)],
                  area: true,
                  startLabel: '${s.shortDate(period.from)} ${period.from.year}',
                  endLabel: '${s.shortDate(period.to)} ${period.to.year}',
                  yLabel: compact,
                ),
              ],
            ]),
          ),
          SectionLabel(s.byAccount),
          Panel(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(children: [
              for (final x in sums)
                ListTile(
                  title: Text(x.account.name, style: T.tx(14, FontWeight.w700, T.text)),
                  subtitle: Text('${s.invested} ${fmt(x.invested)} · ${s.annualized} ${pct(x.annualized)}', style: T.tx(12, FontWeight.w500, T.textDim)),
                  trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text(fmt(x.value), style: T.tx(14, FontWeight.w700, T.text)),
                    Text('${Money.format(x.gain, base, locale: locale, signed: true)} (${pct(x.gainPct)})',
                        style: T.tx(12, FontWeight.w700, x.gain >= 0 ? T.income : T.expense)),
                  ]),
                ),
            ]),
          ),
        ]);

      case ReportType.interest:
        final (months, byAcc, byMonthAcc) = await rr.interestDetail(jarId, period);
        final total = months.fold(0, (a, m) => a + m.$2);
        if (total == 0) return empty();
        final names = {for (final a in allAccounts) a.id: a.name};
        final avg = total / months.length;
        final labels = [for (final m in months) _monthLabel(s, m.$1, year: true)];
        String key(DateTime m) => '${m.year.toString().padLeft(4, '0')}-${m.month.toString().padLeft(2, '0')}';
        return _BarReport(
          items: [for (final m in months) (_barMonth(s, m.$1, months.length), m.$2 / 100)],
          initial: months.length - 1,
          upColor: accentColor, // con el color de acento
          valueLabel: (v) => axisLabel(v, locale),
          names: labels,
          above: (p) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            p == null
                ? _Stats([(s.total, fmt(total)), (s.monthlyAverage, fmt(avg.round())), (s.perYearAtThisPace, fmt((avg * 12).round()))])
                : _Stats([
                    (s.thisMonth_, fmt(months[p].$2)),
                    (s.vsAverage, Money.format(months[p].$2 - avg.round(), base, locale: locale, signed: true)),
                    (s.perYearAtThisPace, fmt(months[p].$2 * 12)),
                  ]),
            const SizedBox(height: 12),
          ]),
          below: (p) {
            final acc = p == null ? byAcc : (byMonthAcc[key(months[p].$1)] ?? const <String, int>{});
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SectionLabel(s.byAccount),
              Panel(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(children: [
                  for (final e in (acc.entries.toList()..sort((a, b) => b.value.compareTo(a.value))))
                    ListTile(
                      dense: true,
                      title: Text(names[e.key] ?? '—', style: T.tx(14, FontWeight.w600, T.text)),
                      trailing: Text(fmt(e.value), style: T.tx(14, FontWeight.w700, T.income)),
                    ),
                  if (acc.isEmpty) ListTile(dense: true, title: Text(s.noData, style: T.tx(13, FontWeight.w500, T.textDim))),
                ]),
              ),
            ]);
          },
        );

      case ReportType.inflation:
        final infl = ref.read(inflationProvider);
        if (!infl.enabled) {
          return Padding(
            padding: const EdgeInsets.all(24),
            child: Column(children: [
              Text(s.inflReportOff, textAlign: TextAlign.center, style: T.tx(14, FontWeight.w500, T.textDim)),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => Navigator.push(context, appPageRoute(name: 'InflationPage', builder: (_) => const InflationPage())),
                child: Text(s.inflTitle),
              ),
            ]),
          );
        }
        final Set<String> ids;
        if (filtered != null) {
          ids = filtered;
        } else if (inflAll) {
          ids = {
            for (final a in allAccounts)
              if (a.group != 'credit_card' && a.group != 'liability' && a.subtype != 'receivable' && a.subtype != 'payable') a.id,
          };
        } else {
          final remunerated = await rr.remuneratedAccountIds(jarId);
          ids = {
            for (final a in allAccounts)
              if (remunerated.contains(a.id) || a.group == 'investment' || a.group == 'crypto' || a.subtype == 'investment') a.id,
          };
        }
        final years = await rr.inflationYears(jarId, ids, infl.series, infl.futurePct, base: base, rates: ref.read(ratesProvider));
        if (!context.mounted) return empty();
        final scope = Wrap(spacing: 8, runSpacing: 8, children: [
          ChoiceChip(
            label: Text(s.inflScopeSavings),
            selected: filtered == null && !inflAll,
            onSelected: (_) => setState(() => (inflAll = false, accounts = {})),
          ),
          ChoiceChip(
            label: Text(s.inflScopeAll),
            selected: filtered == null && inflAll,
            onSelected: (_) => setState(() => (inflAll = true, accounts = {})),
          ),
          ChoiceChip(label: Text(s.inflScopePick), selected: filtered != null, onSelected: (_) => _filter()),
        ]);
        if (ids.isEmpty || years.isEmpty) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            scope,
            if (ids.isEmpty)
              Padding(padding: const EdgeInsets.all(32), child: Text(s.inflNoAccounts, textAlign: TextAlign.center, style: T.tx(14, FontWeight.w500, T.textDim)))
            else
              empty(),
          ]);
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          scope,
          const SizedBox(height: 12),
          _InflationReport(years: years, fmt: fmt, accent: accentColor, valueLabel: compact),
        ]);

      case ReportType.debt:
        final cards = allAccounts.where((a) => (a.group == 'credit_card' || a.group == 'liability') && !Debts.isDebt(a)).toList();
        final people = allAccounts.where((a) => a.subtype == 'payable').toList();
        if (cards.isEmpty && people.isEmpty) return empty();
        Future<List<double>> line(List<Account> l) async =>
            l.isEmpty ? const [] : [for (final p in await rr.balanceSeries(jarId, period, l)) -p.$2.values.fold(0, (a, b) => a + b) / 100];
        final a = await line(cards), b = await line(people);
        final series = [
          if (a.isNotEmpty) Series(s.cardsAndLiabilities, T.warning, a),
          if (b.isNotEmpty) Series(s.owedToPeople, T.categoryColor(2), b),
        ];
        return Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(fmt((((a.isEmpty ? 0 : a.last) + (b.isEmpty ? 0 : b.last)) * 100).round()), style: T.tx(26, FontWeight.w800, T.text)),
            const SizedBox(height: 12),
            LineChart(
              series: series,
              startLabel: '${s.shortDate(period.from)} ${period.from.year}',
              endLabel: '${s.shortDate(period.to)} ${period.to.year}',
              yLabel: compact,
            ),
            const SizedBox(height: 10),
            Wrap(spacing: 12, runSpacing: 6, children: [
              for (final l in series)
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Container(width: 10, height: 10, decoration: BoxDecoration(color: l.color, borderRadius: BorderRadius.circular(3))),
                  const SizedBox(width: 6),
                  Text('${l.label} · ${fmt((l.values.last * 100).round())}', style: T.tx(12, FontWeight.w600, T.textDim)),
                ]),
            ]),
          ]),
        );

      case ReportType.personalDebts:
        final list = ref.read(personDebtsProvider).where((d) => !d.settled).toList();
        if (list.isEmpty) return empty();
        final debts = ref.read(debtsProvider);
        final now = DateTime.now();
        final rows = <(PersonDebt, int?)>[];
        for (final d in list) {
          final ids = d.open.map((b) => b.account.id);
          String? since;
          for (final id in ids) {
            final x = await debts.outstandingSince(id);
            if (x != null && (since == null || x.compareTo(since) < 0)) since = x;
          }
          rows.add((d, since == null ? null : now.difference(parseDateKey(since)).inDays));
        }
        rows.sort((a, b) => (b.$2 ?? 0).compareTo(a.$2 ?? 0));
        final owed = list.fold(0, (a, d) => a + d.owedToMe), owe = list.fold(0, (a, d) => a + d.iOwe);
        final buckets = [(s.ageUnder30, 0, 30), (s.age30to90, 30, 90), (s.age90to180, 90, 180), (s.ageOver180, 180, 1 << 30)];
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _Stats([(s.owedToMe, fmt(owed)), (s.iOweLabel, fmt(owe)), (s.netLabel, fmt(owed - owe))]),
          SectionLabel(s.byAge),
          Panel(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(children: [
              for (final (label, lo, hi) in buckets)
                ListTile(
                  dense: true,
                  title: Text(label, style: T.tx(14, FontWeight.w600, T.text)),
                  trailing: Text(fmt(rows.where((r) => (r.$2 ?? 0) >= lo && (r.$2 ?? 0) < hi).fold(0, (a, r) => a + r.$1.net.abs())),
                      style: T.tx(14, FontWeight.w700, T.text)),
                ),
            ]),
          ),
          SectionLabel(s.byPerson),
          Panel(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(children: [
              for (final (d, days) in rows)
                ListTile(
                  title: Text(d.contact.name, style: T.tx(14, FontWeight.w700, T.text)),
                  subtitle: Text([
                    if (days != null) s.daysAgo(days),
                    if (d.dueDate != null) (d.overdue(dateKey(now)) ? s.overdueSince(s.shortDate(parseDateKey(d.dueDate!))) : s.dueOn(s.shortDate(parseDateKey(d.dueDate!)))),
                  ].join(' · '), style: T.tx(12, FontWeight.w500, d.overdue(dateKey(now)) ? T.warning : T.textDim)),
                  trailing: Text(Money.format(d.net, base, locale: locale, signed: true), style: T.tx(14, FontWeight.w800, d.net >= 0 ? T.income : T.expense)),
                ),
            ]),
          ),
        ]);

      case ReportType.transactions || ReportType.scheduled:
        final scheduled = widget.type == ReportType.scheduled;
        var list = await rr.txns(jarId, period, includePlanned: scheduled, accountIds: filtered);
        if (scheduled) list = list.where((v) => v.txn.status == 'planned').toList();
        list.sort((a, b) => scheduled ? a.txn.date.compareTo(b.txn.date) : b.txn.date.compareTo(a.txn.date));
        lastTxns = list;
        if (list.isEmpty) return empty();
        final groups = <String, List<TxnView>>{};
        for (final v in list) {
          groups.putIfAbsent(v.txn.kind, () => []).add(v);
        }
        String kindLabel(String k) => switch (k) {
              'expense' => s.expenseOne,
              'income' => s.incomeOne,
              'transfer' => s.transfer,
              'adjustment' => s.adjustment,
              'yield' => s.interestRate,
              _ => k,
            };
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final e in groups.entries) ...[
            Padding(padding: const EdgeInsets.fromLTRB(4, 12, 4, 6), child: Text(kindLabel(e.key), style: T.tx(14, FontWeight.w800, T.text))),
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Column(children: [
                for (var i = 0; i < e.value.length; i++)
                  Container(
                    color: i.isEven ? T.surf2 : T.surf1,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      SizedBox(width: 62, child: Text(s.shortDate(parseDateKey(e.value[i].txn.date)), style: T.tx(13, FontWeight.w600, T.textDim))),
                      Expanded(child: Text(_catLabel(s, e.value[i]), style: T.tx(13, FontWeight.w600, T.text))),
                      SizedBox(
                        width: 84,
                        child: Text(e.value[i].account?.name ?? '', maxLines: 2, overflow: TextOverflow.ellipsis, style: T.tx(12, FontWeight.w500, T.textDim)),
                      ),
                      SizedBox(
                        width: 84,
                        child: Text(Money.format(e.value[i].displayMinor.abs(), e.value[i].currency, locale: locale),
                            textAlign: TextAlign.end, style: T.tx(13, FontWeight.w700, T.text)),
                      ),
                    ]),
                  ),
                Container(
                  color: T.surf3,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  child: Row(children: [
                    const Spacer(),
                    Text('${s.total}  ', style: T.tx(13, FontWeight.w700, T.textDim)),
                    Text(fmt(e.value.fold(0, (a, v) => a + v.displayMinor.abs())), style: T.tx(14, FontWeight.w800, T.text)),
                  ]),
                ),
              ]),
            ),
          ],
        ]);
    }
  }
}

String _catLabel(S s, TxnView v) {
  final c = v.category;
  final name = switch (v.txn.kind) {
    'transfer' => '${v.account?.name ?? ''} → ${v.toAccount?.name ?? ''}',
    'adjustment' => s.adjustment,
    _ => c == null ? '' : (v.parentCategory != null ? '${v.parentCategory!.name} › ${c.name}' : c.name),
  };
  return v.txn.note.isEmpty ? name : '$name (${v.txn.note})';
}

/// Mes corto para el eje de las barras («ene», o «ene 26» con [year]).
/// Nombre de una barra mensual: con más de 12 meses, enero lleva el año («ene 25») para saber de qué año es cada uno.
String _barMonth(S s, DateTime m, int count) => _monthLabel(s, m, year: count > 12 && m.month == 1);

String _monthLabel(S s, DateTime m, {bool year = false}) {
  final l = barLabel(s, BudgetKind.month, Period.month(m));
  return year ? '$l ${m.year % 100}' : l;
}

/// Un informe de barras en el que se puede elegir una barra (un mes): lo de arriba y lo de debajo pasan a ser de ese
/// mes, con «Viendo nov 26 · Todo el periodo» para volver. Sin elegir, todo el periodo (y se marca la barra [initial]).
class _BarReport extends StatefulWidget {
  final List<(String, double)> items;
  final int initial;
  final Color? upColor;
  final String Function(double) valueLabel;

  /// Nombre de cada barra con su año («nov 26»), para el aviso de qué se está viendo.
  final List<String> names;
  final Widget Function(int? picked) above;
  final Widget Function(int? picked) below;
  const _BarReport(
      {required this.items, required this.initial, this.upColor, required this.valueLabel, required this.names, required this.above, required this.below});

  @override
  State<_BarReport> createState() => _BarReportState();
}

class _BarReportState extends State<_BarReport> {
  int? picked;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final p = picked != null && picked! < widget.items.length ? picked : null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      widget.above(p),
      Panel(
        padding: const EdgeInsets.fromLTRB(12, 14, 12, 8),
        child: BalanceBars(
          items: widget.items,
          selected: p ?? widget.initial,
          onTap: (i) => setState(() => picked = i),
          upColor: widget.upColor,
          valueLabel: widget.valueLabel,
        ),
      ),
      if (p != null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, children: [
            Text(s.viewing(widget.names[p]), style: T.tx(13, FontWeight.w700, T.text)),
            TextButton.icon(
              onPressed: () => setState(() => picked = null),
              icon: const Icon(Icons.close_rounded, size: 16),
              label: Text(s.wholePeriod),
            ),
          ]),
        ),
      widget.below(p),
    ]);
  }
}

/// Informe «Tu dinero frente a la inflación»: barras por año (lo metido y lo ganado, con la línea de lo que haría
/// falta para no perder poder de compra); al elegir un año, sus cifras.
class _InflationReport extends StatefulWidget {
  final List<InflationYear> years;
  final String Function(int) fmt;
  final Color accent;
  final String Function(double) valueLabel;
  const _InflationReport({required this.years, required this.fmt, required this.accent, required this.valueLabel});

  @override
  State<_InflationReport> createState() => _InflationReportState();
}

class _InflationReportState extends State<_InflationReport> {
  int? picked;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final ys = widget.years;
    final p = picked != null && picked! < ys.length ? picked! : ys.length - 1;
    final y = ys[p];
    final gain = y.realGain;
    String signed(int v) => '${v >= 0 ? '+' : '−'}${widget.fmt(v.abs())}';
    Widget legend(Color c, String t, {bool line = false}) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: line ? 14 : 10, height: line ? 2 : 10, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(line ? 1 : 3))),
          const SizedBox(width: 5),
          Text(t, style: T.tx(11, FontWeight.w600, T.textDim)),
        ]);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Panel(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(gain >= 0 ? s.inflBeat : s.inflLost, style: T.tx(13, FontWeight.w600, T.textDim)),
          FittedBox(fit: BoxFit.scaleDown, child: Text(signed(gain), style: T.tx(26, FontWeight.w800, gain >= 0 ? T.income : T.expense))),
          const SizedBox(height: 4),
          Text(s.inflExplain(widget.fmt(y.put), widget.fmt(y.value), widget.fmt(y.need)), style: T.tx(13, FontWeight.w500, T.textDim)),
        ]),
      ),
      const SizedBox(height: 12),
      Panel(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(spacing: 12, runSpacing: 6, children: [
            legend(T.textDim, s.inflPut),
            legend(widget.accent, s.inflNominal),
            legend(T.warning, s.inflNeed, line: true),
          ]),
          const SizedBox(height: 8),
          StackedBars(
            items: [
              for (final x in ys)
                ('${x.year}', [math.max(0, math.min(x.put, x.value)) / 100, math.max(0, x.value - x.put) / 100], x.need / 100),
            ],
            colors: [T.textDim, widget.accent],
            markerColor: T.warning,
            selected: p,
            onTap: (i) => setState(() => picked = i),
            valueLabel: widget.valueLabel,
          ),
        ]),
      ),
      const SizedBox(height: 8),
      Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, children: [
        Text(s.viewing('${y.year}'), style: T.tx(13, FontWeight.w700, T.text)),
        if (picked != null) TextButton(onPressed: () => setState(() => picked = null), child: Text(s.wholePeriod)),
      ]),
      Panel(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
        child: Column(children: [
          for (final (label, value, color) in [
            (s.inflPut, widget.fmt(y.put), T.text),
            (s.inflValue, widget.fmt(y.value), widget.accent),
            (s.inflNeed, widget.fmt(y.need), T.warning),
            (s.inflNominal, signed(y.value - y.put), T.text),
            (s.inflRealGain, signed(gain), gain >= 0 ? T.income : T.expense),
          ])
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(children: [
                Expanded(child: Text(label, style: T.tx(14, FontWeight.w500, T.textDim))),
                Text(value, style: T.tx(14, FontWeight.w800, color)),
              ]),
            ),
        ]),
      ),
      const SizedBox(height: 12),
      Text(s.inflHow, style: T.tx(12, FontWeight.w500, T.textDim)),
    ]);
  }
}

/// Fila de cifras clave (2 o 3) en un panel.
class _Stats extends StatelessWidget {
  final List<(String, String)> items;
  const _Stats(this.items);

  @override
  Widget build(BuildContext context) => Panel(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final (label, value) in items)
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: T.tx(12, FontWeight.w500, T.textDim)),
                const SizedBox(height: 2),
                FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(value, style: T.tx(15, FontWeight.w800, T.text))),
              ]),
            ),
        ]),
      );
}

/// Tabla por meses: etiqueta + columnas; la fila sale en verde o rojo suave según [good].
class _MonthTable extends StatelessWidget {
  final List<String> headers;
  final List<(String, List<String>, bool good)> rows;
  const _MonthTable({required this.headers, required this.rows});

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Column(children: [
          Container(
            color: T.surf3,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(children: [
              const Expanded(child: SizedBox()),
              for (final h in headers)
                SizedBox(width: 92, child: Text(h, textAlign: TextAlign.end, style: T.tx(12, FontWeight.w800, T.textDim))),
            ]),
          ),
          for (var i = 0; i < rows.length; i++)
            Container(
              color: i.isEven ? T.surf2 : T.surf1,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              child: Row(children: [
                // «dic 26» en una línea (con letra grande no se parte: se reduce lo justo).
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(rows[i].$1, maxLines: 1, softWrap: false, style: T.tx(13, FontWeight.w700, T.text)),
                  ),
                ),
                for (var j = 0; j < rows[i].$2.length; j++)
                  SizedBox(
                    width: 92,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(rows[i].$2[j],
                          style: T.tx(13, j == rows[i].$2.length - 1 ? FontWeight.w800 : FontWeight.w600,
                              j == rows[i].$2.length - 1 ? (rows[i].$3 ? T.income : T.expense) : T.text)),
                    ),
                  ),
              ]),
            ),
        ]),
      );
}

/// Ayuda de un informe: para qué sirve y en qué se basa; «Más información» con el detalle técnico.
Future<void> showReportHelp(BuildContext context, ReportType t) {
  final s = context.s;
  var more = false;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: T.surf1,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.85),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Icon(t.icon, color: ctx.accent.color),
                const SizedBox(width: 10),
                Expanded(child: Text(t.title(s), style: T.tx(18, FontWeight.w800, T.text))),
              ]),
              const SizedBox(height: 12),
              Text(s.reportHelp(t.name), style: T.tx(15, FontWeight.w500, T.text).copyWith(height: 1.45)),
              const SizedBox(height: 12),
              if (!more)
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: () => set(() => more = true),
                    icon: const Icon(Icons.info_outline_rounded, size: 18),
                    label: Text(s.moreInfo),
                  ),
                )
              else ...[
                Text(s.moreInfo.toUpperCase(), style: T.tx(12, FontWeight.w800, T.textDim).copyWith(letterSpacing: 0.8)),
                const SizedBox(height: 6),
                Text(s.reportHelpMore(t.name), style: T.tx(14, FontWeight.w500, T.textDim).copyWith(height: 1.5)),
              ],
            ]),
          ),
        ),
      ),
    ),
  );
}

class _PeriodBar extends StatelessWidget {
  final Period period;
  final VoidCallback onStart, onEnd, onMore, onPrev, onNext;
  const _PeriodBar({required this.period, required this.onStart, required this.onEnd, required this.onMore, required this.onPrev, required this.onNext});

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    Widget box(String label, DateTime d, VoidCallback onTap) => Expanded(
          child: Material(
            color: T.surf1,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  // Sin partir «Comienzo» por la mitad con letra grande: una línea que se reduce si no cabe.
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(label, maxLines: 1, softWrap: false, style: T.tx(12, FontWeight.w600, T.textDim)),
                  ),
                  // Una sola línea en los dos recuadros (antes «31 dic 2026» se partía y quedaban de distinta altura).
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text('${s.shortDate(d)} ${d.year}', maxLines: 1, softWrap: false, style: T.tx(15, FontWeight.w700, T.text)),
                  ),
                ]),
              ),
            ),
          ),
        );
    return Row(children: [
      IconButton(tooltip: s.prevMonth, onPressed: onPrev, icon: const Icon(Icons.chevron_left_rounded)),
      box(s.start, period.from, onStart),
      Padding(padding: EdgeInsets.symmetric(horizontal: 4), child: Icon(Icons.arrow_forward_rounded, size: 16, color: T.textFaint)),
      box(s.end, period.to, onEnd),
      IconButton(tooltip: s.nextMonth, onPressed: onNext, icon: const Icon(Icons.chevron_right_rounded)),
      IconButton(tooltip: s.periodPresets, onPressed: onMore, icon: const Icon(Icons.more_horiz_rounded)),
    ]);
  }
}

class _TotalBar extends StatelessWidget {
  final String label;
  final String value;
  final double fraction;
  final Color color;
  const _TotalBar({required this.label, required this.value, required this.fraction, required this.color});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (ctx, c) => Align(
          alignment: Alignment.centerLeft,
          child: Container(
            width: (c.maxWidth * fraction).clamp(170, c.maxWidth),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(color: color.withValues(alpha: 0.9), borderRadius: BorderRadius.circular(14)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: T.tx(14, FontWeight.w700, const Color(0xFF0F1115))),
              Text(value, style: T.tx(20, FontWeight.w800, const Color(0xFF0F1115))),
            ]),
          ),
        ),
      );
}

/// Lista de categorías con % y barra; tocar → subcategorías → movimientos.
class _CategoryList extends StatelessWidget {
  final String title;
  final int total;
  final List<CategoryAmount> rows;
  final String Function(int) fmt;
  final Period period;
  final Set<String>? accountIds;
  const _CategoryList({required this.title, required this.total, required this.rows, required this.fmt, required this.period, this.accountIds});

  @override
  Widget build(BuildContext context) {
    final max = rows.isEmpty ? 1 : rows.first.amount;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionLabel(title),
      Panel(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(children: [
          for (final r in rows)
            InkWell(
              onTap: () => Navigator.push(context, appPageRoute(name: 'CategoryDetailPage', builder: (_) => CategoryDetailPage(row: r, period: period, accountIds: accountIds))),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(children: [
                  TonalIcon(r.category.icon, T.categoryColor(r.category.color), size: 36, radius: 12),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Expanded(child: Text(r.category.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tx(14, FontWeight.w700, T.text))),
                        Text(fmt(r.amount), style: T.tx(14, FontWeight.w800, T.text)),
                      ]),
                      const SizedBox(height: 6),
                      Row(children: [
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(999),
                            child: LinearProgressIndicator(value: r.amount / max, minHeight: 6, backgroundColor: T.surf3, color: T.categoryColor(r.category.color)),
                          ),
                        ),
                        SizedBox(
                          width: 48,
                          child: Text('${total == 0 ? 0 : (r.amount * 100 / total).round()} %', textAlign: TextAlign.end, style: T.tx(12, FontWeight.w600, T.textDim)),
                        ),
                      ]),
                    ]),
                  ),
                ]),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 8),
    ]);
  }
}

/// Detalle de una categoría: donut de subcategorías y movimientos.
class CategoryDetailPage extends ConsumerWidget {
  final CategoryAmount row;
  final Period period;
  final Set<String>? accountIds;
  const CategoryDetailPage({super.key, required this.row, required this.period, this.accountIds});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final locale = Localizations.localeOf(context).languageCode;
    final jar = ref.watch(currentJarProvider);
    String fmt(int v) => Money.format(v, jar?.baseCurrency ?? 'EUR', locale: locale);
    final ids = {row.category.id, ...row.children.map((c) => c.category.id)};
    final children = row.children;
    return Scaffold(
      appBar: AppBar(title: Text(row.category.name, style: T.tx(20, FontWeight.w800, T.text)), backgroundColor: T.bg),
      body: FutureBuilder<List<TxnView>>(
        future: ReportsRepo(ref.read(repositoryProvider)).txns(ref.read(currentJarIdProvider), period, accountIds: accountIds),
        builder: (ctx, snap) {
          final list = (snap.data ?? const <TxnView>[]).where((v) => v.lines.any((l) => ids.contains(l.categoryId))).toList();
          return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
            if (children.isNotEmpty) ...[
              Center(
                child: DonutChart(
                  semanticLabel: row.category.name,
                  segments: [
                    for (var i = 0; i < children.length; i++) (children[i].amount.toDouble(), T.categoryColors[i % T.categoryColors.length]),
                  ],
                  center: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(fmt(row.amount), style: T.tx(18, FontWeight.w800, T.text)),
                    Text('${s.shortDate(period.from)} – ${s.shortDate(period.to)}', style: T.tx(11, FontWeight.w600, T.textDim)),
                  ]),
                ),
              ),
              const SizedBox(height: 12),
              Panel(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(children: [
                  for (var i = 0; i < children.length; i++)
                    ListTile(
                      leading: Container(width: 12, height: 12, decoration: BoxDecoration(color: T.categoryColors[i % T.categoryColors.length], borderRadius: BorderRadius.circular(4))),
                      title: Text(children[i].category.name, style: T.tx(14, FontWeight.w600, T.text)),
                      trailing: Text('${fmt(children[i].amount)} · ${(children[i].amount * 100 / row.amount).round()} %', style: T.tx(13, FontWeight.w700, T.text)),
                    ),
                ]),
              ),
              const SizedBox(height: 12),
            ] else
              Padding(padding: const EdgeInsets.all(8), child: Text(fmt(row.amount), style: T.tx(28, FontWeight.w800, T.text))),
            SectionLabel(s.rTransactions),
            Panel(
              padding: const EdgeInsets.symmetric(vertical: 4),
              radius: 24,
              child: Column(children: [for (final v in list) TxnTile(v)]),
            ),
          ]);
        },
      ),
    );
  }
}
