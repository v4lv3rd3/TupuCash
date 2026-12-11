import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/money.dart';
import '../core/remuneration_sim.dart';
import '../data/inflation.dart';
import '../data/remuneration_inputs.dart';
import '../data/repository.dart' show AccountBalance;
import '../l10n/strings.dart';
import '../platform/deliver_file.dart';
import '../state/providers.dart';
import 'charts.dart';
import 'inflation_page.dart';
import 'theme.dart';
import 'wide.dart';
import 'widgets.dart';

/// Calculadora de remuneración (SPEC §11.4): cómo crece el dinero de las cuentas remuneradas y cuánto hace falta para
/// cobrar una cantidad. Todo es simulación: nada cambia las cuentas ni crea movimientos. [focusAccountId]: abrir con
/// solo esa cuenta («Simular» desde una cuenta).
class RemunerationCalcPage extends ConsumerStatefulWidget {
  final String? focusAccountId;
  const RemunerationCalcPage({super.key, this.focusAccountId});

  @override
  ConsumerState<RemunerationCalcPage> createState() => _RemunerationCalcPageState();
}

const _horizons = [12, 24, 60, 120];

class _RemunerationCalcPageState extends ConsumerState<RemunerationCalcPage> {
  RemunerationInputs inp = RemunerationInputs.empty;
  bool loading = true;
  final edits = <String, SimAccount>{};
  final off = <String>{};
  final imaginary = <SimAccount>[];
  final flows = <SimFlow>[];
  int tab = 0;
  int horizon = 60;
  bool scheduled = false;
  bool todayMoney = false;
  int? picked;
  double target = 200;
  bool perYear = false;
  bool net = true;
  double saving = 300;
  late final DateTime start;
  int _imaginaryCount = 0;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    start = DateTime(now.year, now.month + 1, 1);
    _load();
  }

  String get base => ref.read(currentJarProvider)?.baseCurrency ?? 'EUR';

  Future<void> _load() async {
    final jarId = ref.read(currentJarIdProvider);
    final balances = await ref.read(accountsProvider.future).catchError((_) => const <AccountBalance>[]);
    final r = await loadRemunerationInputs(ref.read(repositoryProvider).db, jarId,
        balances: {for (final b in balances) b.account.id: b.balanceMinor}, base: base, rates: ref.read(ratesProvider), start: start);
    if (!mounted) return;
    setState(() {
      inp = r;
      loading = false;
      final focus = widget.focusAccountId == null ? null : r.simIdOf[widget.focusAccountId];
      if (focus != null) off.addAll(r.accounts.map((a) => a.id).where((id) => id != focus));
    });
  }

  List<SimAccount> get all => [for (final a in inp.accounts) edits[a.id] ?? a, ...imaginary];
  List<SimAccount> get included => [for (final a in all) if (!off.contains(a.id)) a];
  SimAccount? byId(String? id) => all.where((a) => a.id == id).firstOrNull;

  // ───────────────────────── Formatos ─────────────────────────

  String get locale => Localizations.localeOf(context).languageCode;
  String eur(double v, {bool signed = false}) {
    final minor = (v * 100).round();
    return v.abs() >= 1000 ? Money.formatShort(minor, base, locale: locale) : Money.format(minor, base, locale: locale, signed: signed);
  }

  String pct(double v, {bool signed = false}) {
    final t = (v.abs() < 10 && v != v.roundToDouble() ? v.toStringAsFixed(2) : v.toStringAsFixed(1)).replaceFirst(RegExp(r'\.?0+$'), '');
    final txt = locale == 'en' ? t : t.replaceAll('.', ',');
    return signed && v > 0 ? '+$txt' : txt;
  }

  double? parse(String t) {
    final v = double.tryParse(t.trim().replaceAll(' ', '').replaceAll('€', '').replaceAll(',', '.'));
    return v == null || !v.isFinite ? null : v;
  }

  String monthName(int m) => context.s.monthShortYear(simDate(start, m));

  // ───────────────────────── Hojas ─────────────────────────

  /// Cambiar una cuenta solo para la simulación (o crear una imaginaria si [a] es null).
  Future<void> _editAccount(SimAccount? a) async {
    final s = context.s;
    final real = a == null || a.imaginary ? null : inp.accounts.firstWhere((x) => x.id == a.id);
    final name = TextEditingController(text: a?.name ?? '${s.calcImaginary} ${_imaginaryCount + 1}');
    String num(double? v) => v == null ? '' : (v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2)).replaceAll('.', locale == 'en' ? '.' : ',');
    final balance = TextEditingController(text: num(a?.balance ?? 0));
    final rate = TextEditingController(text: num(a?.ratePct ?? 3));
    final cap = TextEditingController(text: num(a?.cap));
    final wh = TextEditingController(text: num(a?.withholdingPct ?? 19));
    int? changeMonth = a?.changeMonth;
    final newRate = TextEditingController(text: num(a?.changeRatePct));
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setSt) {
        Widget field(TextEditingController c, String label, {bool number = true}) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: TextField(
                controller: c,
                keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
                inputFormatters: [LengthLimitingTextInputFormatter(number ? 16 : 40)],
                decoration: InputDecoration(labelText: label),
              ),
            );
        return Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(ctx).bottom),
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(a == null ? s.calcAddImaginary : s.calcEditTitle(a.name), style: T.tx(18, FontWeight.w800, T.text)),
              const SizedBox(height: 12),
              if (a == null || a.imaginary) field(name, s.calcName, number: false),
              field(balance, '${s.calcBalance} (${Currencies.symbolOf(base)})'),
              field(rate, s.calcRate),
              field(cap, s.calcCapLabel),
              field(wh, s.calcWithholding),
              Text(s.calcRateChange, style: T.tx(13, FontWeight.w700, T.textDim)),
              Text(s.calcRateChangeSub, style: T.tx(12, FontWeight.w500, T.textDim)),
              const SizedBox(height: 6),
              DropdownButtonFormField<int?>(
                initialValue: changeMonth,
                isExpanded: true,
                items: [
                  DropdownMenuItem(value: null, child: Text(s.calcNoChange)),
                  for (var m = 1; m <= math.max(120, changeMonth ?? 0); m++) DropdownMenuItem(value: m, child: Text(monthName(m))),
                ],
                onChanged: (v) => setSt(() => changeMonth = v),
              ),
              if (changeMonth != null) Padding(padding: const EdgeInsets.only(top: 10), child: field(newRate, s.calcNewRate)),
              const SizedBox(height: 8),
              Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 8, children: [
                if (real != null && a!.edited) TextButton(onPressed: () => Navigator.pop(ctx, 'reset'), child: Text(s.calcBackToReal)),
                if (a != null && a.imaginary) TextButton(onPressed: () => Navigator.pop(ctx, 'remove'), child: Text(s.calcRemove)),
                FilledButton(onPressed: () => Navigator.pop(ctx, 'save'), child: Text(s.save)),
              ]),
            ]),
          ),
        );
      }),
    );
    if (!mounted || result == null) return;
    setState(() {
      picked = null;
      if (result == 'reset' && a != null) {
        edits.remove(a.id);
        return;
      }
      if (result == 'remove' && a != null) {
        imaginary.removeWhere((x) => x.id == a.id);
        off.remove(a.id);
        flows.removeWhere((f) => f.fromId == a.id || f.toId == a.id);
        return;
      }
      final b = (parse(balance.text) ?? a?.balance ?? 0).clamp(0, 1e11).toDouble();
      final r = (parse(rate.text) ?? a?.ratePct ?? 0).clamp(-10, 100).toDouble();
      final c = parse(cap.text);
      final w = (parse(wh.text) ?? a?.withholdingPct ?? 0).clamp(0, 100).toDouble();
      final nr = parse(newRate.text);
      final change = changeMonth != null && nr != null;
      if (a == null || a.imaginary) {
        final acc = SimAccount(
          id: a?.id ?? 'imaginary-${++_imaginaryCount}',
          name: name.text.trim().isEmpty ? s.calcImaginary : name.text.trim(),
          balance: b,
          ratePct: r,
          cap: c == null || c <= 0 ? null : c,
          withholdingPct: w,
          changeMonth: change ? changeMonth : null,
          changeRatePct: change ? nr.clamp(-10, 100).toDouble() : null,
          imaginary: true,
        );
        final i = imaginary.indexWhere((x) => x.id == acc.id);
        i >= 0 ? imaginary[i] = acc : imaginary.add(acc);
      } else {
        edits[a.id] = real!.copyWith(
          balance: b,
          ratePct: r,
          cap: () => c == null || c <= 0 ? null : c,
          withholdingPct: w,
          changeMonth: () => change ? changeMonth : null,
          changeRatePct: () => change ? nr.clamp(-10, 100).toDouble() : null,
          edited: true,
        );
      }
    });
  }

  Future<void> _editFlow(int? index) async {
    final s = context.s;
    final f = index == null ? null : flows[index];
    final amount = TextEditingController(text: f == null ? '100' : f.amount.toStringAsFixed(f.amount == f.amount.roundToDouble() ? 0 : 2));
    var every = f?.everyMonths ?? 1;
    String? from = f?.fromId;
    String? to = f == null ? included.firstOrNull?.id : f.toId;
    var startM = f?.startMonth ?? 1;
    final accounts = all;
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setSt) {
        Widget label(String t) => Padding(padding: const EdgeInsets.only(top: 12, bottom: 6), child: Text(t, style: T.tx(13, FontWeight.w700, T.textDim)));
        DropdownButtonFormField<String?> pick(String? value, String outside, ValueChanged<String?> on) => DropdownButtonFormField<String?>(
              initialValue: value,
              isExpanded: true,
              items: [
                DropdownMenuItem(value: null, child: Text(outside)),
                for (final a in accounts) DropdownMenuItem(value: a.id, child: Text(a.name, overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) => setSt(() => on(v)),
            );
        return Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(ctx).bottom),
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(s.calcMovementTitle, style: T.tx(18, FontWeight.w800, T.text)),
              const SizedBox(height: 12),
              TextField(
                controller: amount,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [LengthLimitingTextInputFormatter(16)],
                decoration: InputDecoration(labelText: s.calcAmount, suffixText: Currencies.symbolOf(base)),
              ),
              label(s.calcEvery),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final (v, l) in [(0, s.calcOnce), (1, s.calcMonthly), (3, s.calcQuarterly), (12, s.calcYearly)])
                  ChoiceChip(label: Text(l), selected: every == v, onSelected: (_) => setSt(() => every = v)),
              ]),
              label(s.calcFromWhere),
              pick(from, s.calcOutside, (v) => from = v),
              label(s.calcToWhere),
              pick(to, s.calcOutsideTo, (v) => to = v),
              label(s.calcStarting),
              DropdownButtonFormField<int>(
                initialValue: startM,
                isExpanded: true,
                items: [for (var m = 1; m <= 120; m++) DropdownMenuItem(value: m, child: Text(monthName(m)))],
                onChanged: (v) => setSt(() => startM = v ?? 1),
              ),
              const SizedBox(height: 16),
              Wrap(alignment: WrapAlignment.end, spacing: 8, children: [
                if (index != null) TextButton(onPressed: () => Navigator.pop(ctx, 'remove'), child: Text(s.calcRemove)),
                FilledButton(onPressed: () => Navigator.pop(ctx, 'save'), child: Text(s.save)),
              ]),
            ]),
          ),
        );
      }),
    );
    if (!mounted || result == null) return;
    setState(() {
      picked = null;
      if (result == 'remove') {
        flows.removeAt(index!);
        return;
      }
      final v = parse(amount.text);
      if (v == null || v <= 0 || from == to) return;
      final flow = SimFlow(amount: math.min(v, 1e10), everyMonths: every, startMonth: startM, fromId: from, toId: to);
      index == null ? flows.add(flow) : flows[index] = flow;
    });
  }

  // ───────────────────────── Pantalla ─────────────────────────

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final wide = isWideLayout(context);
    final infl = ref.watch(inflationProvider);
    final body = loading
        ? const Center(child: CircularProgressIndicator())
        : wide
            ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(flex: 5, child: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 12, 24), children: _config(infl))),
                Expanded(flex: 6, child: ListView(padding: const EdgeInsets.fromLTRB(12, 8, 20, 24), children: _results(infl))),
              ])
            : ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [..._config(infl), ..._results(infl)]);
    return Scaffold(
      appBar: AppBar(
        title: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(s.calcTitle, style: T.tx(20, FontWeight.w800, T.text))),
        backgroundColor: T.bg,
      ),
      body: MaxWidth(child: body),
    );
  }

  List<Widget> _config(InflationState infl) {
    final s = context.s;
    final a = context.accent;
    return [
      SegmentedButton<int>(
        segments: [ButtonSegment(value: 0, label: Text(s.calcEvolution)), ButtonSegment(value: 1, label: Text(s.calcGoal))],
        selected: {tab},
        showSelectedIcon: false,
        onSelectionChanged: (v) => setState(() => tab = v.first),
      ),
      SectionLabel(s.calcAccounts),
      if (all.isEmpty) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(s.calcNoAccounts, style: T.tx(13, FontWeight.w500, T.textDim))),
      for (final acc in all) _accountTile(acc, infl),
      OutlinedButton.icon(
        onPressed: () => _editAccount(null),
        icon: const Icon(Icons.add_rounded),
        label: Text(s.calcAddImaginary),
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
      ),
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(s.calcAccountsHint, style: T.tx(12, FontWeight.w500, T.textDim)),
      ),
      if (tab == 0) ...[
        SectionLabel(s.calcHorizon),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final h in _horizons)
            ChoiceChip(label: Text(s.calcYears(h ~/ 12)), selected: horizon == h, onSelected: (_) => setState(() => (horizon = h, picked = null))),
        ]),
        SectionLabel(s.calcMovements),
        Panel(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(children: [
            for (var i = 0; i < flows.length; i++)
              ListTile(
                title: Text(_flowTitle(flows[i]), style: T.tx(14, FontWeight.w700, T.text)),
                subtitle: Text(_flowSub(flows[i]), style: T.tx(12, FontWeight.w500, T.textDim)),
                trailing: const Icon(Icons.edit_rounded, size: 18),
                onTap: () => _editFlow(i),
              ),
            ListTile(
              leading: Icon(Icons.add_rounded, color: a.color),
              title: Text(s.calcAddMovement, style: T.tx(14, FontWeight.w700, a.color)),
              onTap: () => _editFlow(null),
            ),
            SwitchListTile(
              value: scheduled,
              onChanged: (v) => setState(() => (scheduled = v, picked = null)),
              title: Text(s.calcIncludeScheduled, style: T.tx(14, FontWeight.w600, T.text)),
              subtitle: Text(s.calcIncludeScheduledSub(_scheduledCount), style: T.tx(12, FontWeight.w500, T.textDim)),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        Panel(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: infl.enabled
              ? SwitchListTile(
                  value: todayMoney,
                  onChanged: (v) => setState(() => todayMoney = v),
                  title: Text(s.calcTodayMoney, style: T.tx(14, FontWeight.w600, T.text)),
                  subtitle: Text(s.calcTodayMoneySub('${pct(double.parse(infl.futurePct.toStringAsFixed(1)))} %'), style: T.tx(12, FontWeight.w500, T.textDim)),
                )
              : ListTile(
                  title: Text(s.calcInflationOff, style: T.tx(13, FontWeight.w500, T.textDim)),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.push(context, appPageRoute(builder: (_) => const InflationPage())),
                ),
        ),
      ],
    ];
  }

  int get _scheduledCount => inp.schedules.length;

  String _accName(String? id, {required bool from}) => id == null ? (from ? context.s.calcOutside : context.s.calcOutsideTo) : (byId(id)?.name ?? '—');

  String _flowTitle(SimFlow f) {
    final s = context.s;
    final every = switch (f.everyMonths) { 0 => s.calcOnce, 3 => s.calcQuarterly, 12 => s.calcYearly, _ => s.calcMonthly };
    return '${eur(f.amount)} · $every';
  }

  String _flowSub(SimFlow f) =>
      '${_accName(f.fromId, from: true)} → ${_accName(f.toId, from: false)} · ${context.s.calcStarting.toLowerCase()} ${monthName(f.startMonth)}';

  Widget _accountTile(SimAccount acc, InflationState infl) {
    final s = context.s;
    final a = context.accent;
    final on = !off.contains(acc.id);
    final real = realReturnPct(acc, infl.futurePct);
    final rate = acc.ratePerPeriod ? s.calcRatePer(pct(acc.ratePct)) : s.calcTae(pct(acc.ratePct));
    final sub = [
      rate,
      eur(acc.balance),
      if (acc.cap != null) s.calcCapOf(eur(acc.cap!)),
      s.calcWhOf(pct(acc.withholdingPct)),
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: T.surf1,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _editAccount(acc),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text.rich(TextSpan(children: [
                    TextSpan(text: acc.name),
                    if (acc.edited || acc.imaginary) TextSpan(text: '  •', style: TextStyle(color: a.color)),
                  ]), style: T.tx(15, FontWeight.w700, on ? T.text : T.textDim)),
                  Text(sub, style: T.tx(12, FontWeight.w500, T.textDim)),
                  if (infl.enabled)
                    Text(s.calcReal('${pct(real, signed: true)} %') + (real < 0 ? s.calcRealLoses : ''),
                        style: T.tx(12, FontWeight.w600, real < 0 ? T.expense : T.income)),
                  if (acc.changeMonth != null && acc.changeRatePct != null)
                    Text(s.calcChangeOn(monthName(acc.changeMonth!), pct(acc.changeRatePct!)), style: T.tx(12, FontWeight.w600, T.warning)),
                  if (acc.imaginary) Text(s.calcImaginaryNote, style: T.tx(12, FontWeight.w500, T.textDim)),
                ]),
              ),
              Switch(value: on, onChanged: (v) => setState(() => (v ? off.remove(acc.id) : off.add(acc.id), picked = null))),
            ]),
          ),
        ),
      ),
    );
  }

  List<Widget> _results(InflationState infl) => tab == 0 ? _evolution(infl) : _goal();

  // ───────────────────────── Evolución ─────────────────────────

  List<Widget> _evolution(InflationState infl) {
    final s = context.s;
    final a = context.accent;
    final acc = included;
    if (acc.isEmpty) return const [];
    final rates = ref.read(ratesProvider);
    final events = [
      for (final f in flows) ...f.events(horizon),
      if (scheduled) ...scheduledEvents(inp, start: start, months: horizon, base: base, rates: rates),
    ];
    final r = simulate(acc, events, start: start, months: horizon);
    final ghost = simulate(acc, const [], start: start, months: horizon);
    final startTotal = acc.fold(0.0, (t, x) => t + x.balance);
    final inflPct = infl.futurePct;
    final real = todayMoney && infl.enabled;
    double adj(double v, int month) => real ? inTodayMoney(v, month, inflPct) : v;
    // Barras: por meses hasta 2 años; por años si es más largo.
    final yearly = horizon > 24;
    final periods = <(int from, int to, String label, String name)>[
      if (!yearly)
        for (var i = 0; i < horizon; i++)
          (i, i, r.months[i].date.month == 1 || i == 0 ? s.monthShortYear(r.months[i].date) : s.monthAbbr(r.months[i].date), s.monthShortYear(r.months[i].date))
      else
        for (var y = 0; y < horizon ~/ 12; y++)
          (y * 12, y * 12 + 11, '${r.months[y * 12 + 11].date.year}', '${r.months[y * 12 + 11].date.year}'),
    ];
    var contribCum = 0.0;
    final contribAt = <double>[];
    for (final m in r.months) {
      contribCum += m.contributed;
      contribAt.add(contribCum);
    }
    final p = picked != null && picked! < periods.length ? picked! : periods.length - 1;
    // Lo que se suma a lo de hoy (aportado e intereses), para que se vea crecer; la línea, lo que sumaría sin aportar.
    final items = [
      for (final (_, to, label, _) in periods)
        (
          label,
          [
            adj(math.max(0.0, contribAt[to]), to + 1),
            adj(math.max(0.0, r.months[to].total - startTotal - math.max(0.0, contribAt[to])), to + 1),
          ],
          adj(math.max(0.0, ghost.months[to].total - startTotal), to + 1),
        ),
    ];
    final (pFrom, pTo, _, pName) = periods[p];
    final seg = r.months.sublist(pFrom, pTo + 1);
    final g = seg.fold(0.0, (t, m) => t + m.grossTotal), n = seg.fold(0.0, (t, m) => t + m.netTotal);
    final ap = seg.fold(0.0, (t, m) => t + m.contributed);
    final netCum = r.months.sublist(0, pTo + 1).fold(0.0, (t, m) => t + m.netTotal);
    final last = r.months.last;
    final totalNet = r.months.fold(0.0, (t, m) => t + m.netTotal);
    final warnings = <String>[
      for (final e in r.capReached.entries)
        if (byId(e.key) case final x?) s.calcWarnCap(x.name, eur(x.cap ?? 0), monthName(e.value)),
      for (final x in acc)
        if (x.changeMonth != null && x.changeRatePct != null && x.changeMonth! <= horizon) s.calcWarnChange(x.name, monthName(x.changeMonth!), pct(x.changeRatePct!)),
      if (r.shortfalls.isNotEmpty) s.calcWarnShort(byId(r.shortfalls.values.first)?.name ?? '—', monthName(r.shortfalls.keys.first)),
    ];
    Widget legend(Color c, String t, {bool line = false}) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: line ? 14 : 10, height: line ? 2 : 10, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(line ? 1 : 3))),
          const SizedBox(width: 5),
          Text(t, style: T.tx(11, FontWeight.w600, T.textDim)),
        ]);
    Widget row(String label, String value, {Color? color}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(children: [
            Expanded(child: Text(label, style: T.tx(14, FontWeight.w500, T.textDim))),
            Text(value, style: T.tx(14, FontWeight.w800, color ?? T.text)),
          ]),
        );
    final lab = real ? ' · ${s.calcTodayMoney.toLowerCase()}' : '';
    return [
      SectionLabel(s.calcEvolution),
      _Grid([
        ('${s.calcFinalBalance}$lab', eur(adj(last.total, horizon))),
        (s.calcContributed, eur(contribAt.last)),
        (s.calcNetInterest, eur(totalNet)),
        (s.calcMonthlyAtEnd, eur(last.netTotal)),
      ]),
      const SizedBox(height: 12),
      Panel(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(s.calcOnTopOf(eur(adj(startTotal, 0))), style: T.tx(12, FontWeight.w600, T.textDim)),
          const SizedBox(height: 6),
          Wrap(spacing: 12, runSpacing: 6, children: [
            legend(T.textDim, s.calcLegendContrib),
            legend(a.color, s.calcLegendInterest),
            legend(T.warning, s.calcLegendNoContrib, line: true),
          ]),
          const SizedBox(height: 8),
          StackedBars(
            items: items,
            colors: [T.textDim, a.color],
            markerColor: T.warning,
            selected: p,
            onTap: (i) => setState(() => picked = i),
            valueLabel: (v) => axisLabel(v, locale),
          ),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, children: [
          Text(s.viewing(pName), style: T.tx(13, FontWeight.w700, T.text)),
          if (picked != null) TextButton(onPressed: () => setState(() => picked = null), child: Text(s.calcEndOfTerm)),
        ]),
      ),
      Panel(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
        child: Column(children: [
          row('${s.calcBalanceAtEnd}$lab', eur(adj(r.months[pTo].total, pTo + 1))),
          row(s.calcLegendContrib, eur(ap)),
          row(s.calcGrossInterest, eur(g)),
          row(s.calcWithheld, '−${eur(g - n)}', color: T.expense),
          row(s.calcNetInterestPeriod, eur(n, signed: true), color: a.color),
          row(s.calcNetCum, eur(netCum)),
        ]),
      ),
      SectionLabel(s.byAccount),
      Panel(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
        child: Column(children: [
          for (final x in acc)
            row(x.name, '${eur(r.months[pTo].balance[x.id] ?? 0)} · ${eur(seg.fold(0.0, (t, m) => t + (m.net[x.id] ?? 0)), signed: true)}'),
        ]),
      ),
      for (final w in warnings)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(color: T.warning.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(14)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.warning_amber_rounded, size: 18, color: T.warning),
              const SizedBox(width: 8),
              Expanded(child: Text(w, style: T.tx(13, FontWeight.w600, T.warning))),
            ]),
          ),
        ),
      const SizedBox(height: 12),
      OutlinedButton.icon(
        onPressed: () => _export(r, acc),
        icon: const Icon(Icons.ios_share_rounded),
        label: Text(s.calcExport),
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
      ),
      _How(),
    ];
  }

  Future<void> _export(SimResult r, List<SimAccount> acc) async {
    final s = context.s;
    String n(double v) => v.toStringAsFixed(2).replaceAll('.', ',');
    String esc(String v) => v.contains(';') || v.contains('"') ? '"${v.replaceAll('"', '""')}"' : v;
    final b = StringBuffer([
      s.calcMonthCol, s.calcBalanceAtEnd, s.calcLegendContrib, s.calcGrossInterest, s.calcWithheld, s.calcNetInterestPeriod,
      for (final x in acc) esc(x.name),
    ].join(';'))
      ..writeln();
    for (final m in r.months) {
      b.writeln([
        '${m.date.year}-${m.date.month.toString().padLeft(2, '0')}',
        n(m.total), n(m.contributed), n(m.grossTotal), n(m.grossTotal - m.netTotal), n(m.netTotal),
        for (final x in acc) n(m.balance[x.id] ?? 0),
      ].join(';'));
    }
    await deliverFile('tupucash-calculadora.csv', Uint8List.fromList(utf8.encode('﻿$b')), mime: 'text/csv');
  }

  // ───────────────────────── Objetivo ─────────────────────────

  List<Widget> _goal() {
    final s = context.s;
    final a = context.accent;
    final acc = included;
    final monthly = perYear ? target / 12 : target;
    final k = perYear ? 12 : 1;
    final per = perYear ? s.calcPerYear : s.perMonth;
    final alloc = allocateForTarget(acc, monthly, net: net);
    final today = acc.fold(0.0, (t, x) => t + math.max(0.0, x.balance));
    final need = alloc.total;
    final sug = suggestMoves(acc);
    final months = monthsToTarget(acc, monthly, saving, net: net);
    final changing = [for (final x in acc) if (x.changeMonth != null && x.changeRatePct != null) x];
    Widget amountField(String label, double value, ValueChanged<double> on) => Row(children: [
          Expanded(child: Text(label, style: T.tx(15, FontWeight.w700, T.text))),
          SizedBox(
            width: 130,
            child: TextFormField(
              initialValue: value == value.roundToDouble() ? value.toStringAsFixed(0) : value.toString(),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [LengthLimitingTextInputFormatter(12)],
              textAlign: TextAlign.end,
              decoration: InputDecoration(suffixText: Currencies.symbolOf(base), isDense: true),
              onChanged: (t) {
                final v = parse(t);
                if (v != null && v >= 0) setState(() => on(math.min(v, 1e9)));
              },
            ),
          ),
        ]);
    Widget row(String label, String value, {Color? color, String? sub, Color? subColor}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Text(label, style: T.tx(14, FontWeight.w600, T.text))),
            const SizedBox(width: 8),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(value, style: T.tx(14, FontWeight.w800, color ?? T.text)),
              if (sub != null) Text(sub, style: T.tx(12, FontWeight.w600, subColor ?? T.textDim)),
            ]),
          ]),
        );
    if (acc.isEmpty) return const [];
    final order = [...acc]..sort((x, y) => (net ? y.netMonthly(1) : y.monthlyRate(1)).compareTo(net ? x.netMonthly(1) : x.monthlyRate(1)));
    return [
      SectionLabel(s.calcGoal),
      Panel(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          amountField(s.calcWant, target, (v) => target = v),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            ChoiceChip(label: Text(s.perMonth), selected: !perYear, onSelected: (_) => setState(() => perYear = false)),
            ChoiceChip(label: Text(s.calcPerYear), selected: perYear, onSelected: (_) => setState(() => perYear = true)),
            ChoiceChip(label: Text(s.calcNetOpt), selected: net, onSelected: (_) => setState(() => net = true)),
            ChoiceChip(label: Text(s.calcGrossOpt), selected: !net, onSelected: (_) => setState(() => net = false)),
          ]),
        ]),
      ),
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        decoration: BoxDecoration(color: a.container, borderRadius: BorderRadius.circular(20), border: Border.all(color: a.color.withValues(alpha: 0.6))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(alloc.reachable ? s.calcNeedTotal : s.calcMaxReach, style: T.tx(13, FontWeight.w600, T.textDim)),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(alloc.reachable ? eur(need) : '${eur((net ? alloc.net : alloc.gross) * k)} $per', style: T.tx(28, FontWeight.w800, T.text)),
          ),
          Text(
            !alloc.reachable ? s.calcLimitsNote : (need > today ? s.calcMissing(eur(need - today), eur(today)) : s.calcAlready(eur(today))),
            style: T.tx(13, FontWeight.w700, alloc.reachable && need <= today ? T.income : T.warning),
          ),
        ]),
      ),
      for (final x in changing)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            s.calcPromoWarn(x.name, monthName(x.changeMonth!), pct(x.changeRatePct!),
                eur(allocateForTarget(acc, monthly, net: net, month: x.changeMonth!).total)),
            style: T.tx(13, FontWeight.w600, T.warning),
          ),
        ),
      SectionLabel(s.calcAllocTitle),
      Panel(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
        child: Column(children: [
          for (final x in order)
            (() {
              final put = alloc.amounts[x.id] ?? 0;
              final d = put - x.balance;
              return row(
                x.name,
                eur(put),
                sub: d.abs() < 1 ? s.calcHaveIt : (d > 0 ? s.calcMissingShort(eur(d)) : s.calcSpare(eur(-d))),
                subColor: d > 1 ? T.warning : T.income,
              );
            })(),
        ]),
      ),
      const SizedBox(height: 12),
      Panel(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
        child: Column(children: [
          row(s.accrualGross, '${eur(alloc.gross * k)} $per'),
          row(s.calcWithheld, '−${eur((alloc.gross - alloc.net) * k)}', color: T.expense),
          row(s.accrualNet, '${eur(alloc.net * k)} $per', color: a.color),
        ]),
      ),
      SectionLabel(s.calcWithMoneyToday),
      Panel(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (sug.moves.isEmpty) Text(s.calcWellSpread, style: T.tx(14, FontWeight.w600, T.text)),
          for (final m in sug.moves) row(s.calcMove(byId(m.fromId)?.name ?? '—', byId(m.toId)?.name ?? '—'), eur(m.amount)),
          if (sug.gainMonthly > 0) Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 4),
            child: Text(s.calcGain(eur(sug.gainMonthly)), style: T.tx(13, FontWeight.w700, a.color)),
          ),
        ]),
      ),
      const SizedBox(height: 12),
      Panel(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          amountField(s.calcIfSave, saving, (v) => saving = v),
          const SizedBox(height: 8),
          Text(
            months == null
                ? (alloc.reachable ? s.calcReachNever : s.calcReachNoLimit)
                : months == 0
                    ? s.calcReachNow
                    : s.calcReachIn(months ~/ 12, months % 12, s.monthYear(simDate(start, months)).toLowerCase()),
            style: T.tx(14, FontWeight.w700, T.text),
          ),
          const SizedBox(height: 4),
          Text(s.calcReachNote, style: T.tx(12, FontWeight.w500, T.textDim)),
        ]),
      ),
      _How(),
    ];
  }
}

/// Cifras clave en una rejilla de 2 columnas.
class _Grid extends StatelessWidget {
  final List<(String, String)> items;
  const _Grid(this.items);

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final w = (c.maxWidth - 8) / 2;
        return Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (label, value) in items)
            Container(
              width: w,
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              decoration: BoxDecoration(color: T.surf2, borderRadius: BorderRadius.circular(16)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label, style: T.tx(12, FontWeight.w600, T.textDim)),
                FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(value, style: T.tx(17, FontWeight.w800, T.text))),
              ]),
            ),
        ]);
      });
}

/// «Cómo se calcula», plegado.
class _How extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final s = context.s;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Panel(
        padding: EdgeInsets.zero,
        child: ExpansionTile(
          shape: const Border(),
          leading: const Icon(Icons.info_outline_rounded),
          title: Text(s.calcHowTitle, style: T.tx(14, FontWeight.w700, T.text)),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          children: [Text(s.calcHowText, style: T.tx(13, FontWeight.w500, T.textDim))],
        ),
      ),
    );
  }
}
