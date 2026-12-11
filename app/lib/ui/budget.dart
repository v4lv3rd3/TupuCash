import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/money.dart';
import '../core/ids.dart';
import '../data/budget.dart';
import '../data/db.dart';
import '../data/reports.dart' show Period;
import '../data/repository.dart';
import '../l10n/strings.dart';
import '../state/providers.dart';
import 'account_page.dart' show parseSigned;
import 'charts.dart';
import 'icons.dart';
import 'theme.dart';
import 'today.dart' show daySum;
import 'txn_actions.dart';
import 'widgets.dart';
import 'guide.dart';

/// Pestaña Presupuesto: resumen, barras de los últimos periodos, círculos por categoría y total (como Money Pro).
/// El periodo puede ser semana, mes, trimestre, semestre o año; tocar una categoría o una sección abre sus movimientos.
class BudgetPage extends ConsumerStatefulWidget {
  const BudgetPage({super.key});

  @override
  ConsumerState<BudgetPage> createState() => _BudgetPageState();
}

class _BudgetPageState extends ConsumerState<BudgetPage> {
  BudgetKind kind = BudgetKind.month;
  late Period period = BudgetKind.month.periodOf(DateTime.now());

  /// Último periodo de las barras. No sigue al elegido: tocar una barra la resalta sin mover el gráfico.
  late Period windowEnd = period;

  /// Barras ya calculadas (por tipo, final de la ventana y cambios en los datos): elegir otra no las recalcula.
  final _history = <String, Future<List<(Period, int, int, int)>>>{};

  /// Lo último mostrado, para no dejar la pantalla en blanco mientras se calcula el periodo nuevo.
  (BudgetMonth, List<(Period, int, int, int)>)? _last;

  Future<(BudgetMonth, List<(Period, int, int, int)>)> _load(Repository repo, String jarId, String dataKey) async {
    final h = _history.putIfAbsent('${kind.name}-${windowEnd.fromKey}-$dataKey', () => budgetHistoryFor(repo, jarId, kind, windowEnd));
    return (await computeBudgetFor(repo, jarId, kind, period, investmentName: context.s.investment), await h);
  }

  void _setKind(BudgetKind k) => setState(() {
        kind = k;
        period = k.periodOf(DateTime.now());
        windowEnd = period;
        _last = null;
      });

  /// Elegir un periodo con las flechas: las barras solo se mueven si se sale de lo que se ve.
  void _select(Period p) => setState(() {
        period = p;
        final first = shiftBudgetPeriod(kind, windowEnd, -(kind.history - 1));
        if (p.from.isAfter(windowEnd.from)) windowEnd = p;
        if (p.from.isBefore(first.from)) windowEnd = shiftBudgetPeriod(kind, p, kind.history - 1);
      });

  /// Deslizar el gráfico: la ventana avanza o retrocede un tercio (sin pasar del periodo actual o el elegido).
  void _slide(int dir) => setState(() {
        final step = (kind.history / 3).ceil();
        var end = shiftBudgetPeriod(kind, windowEnd, dir * step);
        final now = kind.periodOf(DateTime.now());
        final limit = period.from.isAfter(now.from) ? period : now;
        if (end.from.isAfter(limit.from)) end = limit;
        windowEnd = end;
      });

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final locale = Localizations.localeOf(context).languageCode;
    final jar = ref.watch(currentJarProvider);
    final items = ref.watch(budgetProvider).value?.length;
    // Recalcula al apuntar o borrar algo del periodo.
    final txCount = ref.watch(rangeTxnsProvider((period.fromKey, period.toKey))).value?.length;
    if (jar == null) return const SizedBox.shrink();
    final repo = ref.read(repositoryProvider);
    String fmt(int v) => Money.format(v, jar.baseCurrency, locale: locale);
    final isMonth = kind == BudgetKind.month;

    void openList({Category? root, required String kindKey}) => Navigator.push(
          context,
          appPageRoute(name: 'PeriodTxnsPage', builder: (_) => PeriodTxnsPage(period: period, title: periodTitle(s, kind, period), kind: kindKey, root: root)),
        );

    return SafeArea(
      bottom: false,
      child: FutureBuilder<(BudgetMonth, List<(Period, int, int, int)>)>(
        key: ValueKey('${kind.name}-${period.fromKey}-${windowEnd.fromKey}-$items-$txCount'),
        future: _load(repo, jar.id, '$items-$txCount'),
        builder: (ctx, snap) {
          if (snap.data != null) _last = snap.data;
          final data = snap.data ?? _last;
          return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 24), children: [
            Row(children: [
              IconButton(
                tooltip: isMonth ? s.prevMonth : s.prevPeriod,
                onPressed: () => _select(shiftBudgetPeriod(kind, period, -1)),
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              Expanded(
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(periodTitle(s, kind, period), maxLines: 1, style: T.tx(20, FontWeight.w800, T.text)),
                  ),
                ),
              ),
              IconButton(
                tooltip: isMonth ? s.nextMonth : s.nextPeriod,
                onPressed: () => _select(shiftBudgetPeriod(kind, period, 1)),
                icon: const Icon(Icons.chevron_right_rounded),
              ),
              GuideTarget('bud.edit', child: TextButton(
                onPressed: () => Navigator.push(context, appPageRoute(name: 'EditBudgetPage', builder: (_) => const EditBudgetPage())),
                child: Text(s.edit, style: T.tx(15, FontWeight.w700, context.accent.color)),
              )),
            ]),
            // Los cinco periodos caben siempre: ancho repartido y todos con la misma letra (la que quepa en el más largo).
            GuideTarget('bud.periods', child: LayoutBuilder(builder: (ctx, c) {
              final labels = [for (final k in BudgetKind.values) budgetKindLabel(s, k)];
              final avail = c.maxWidth / labels.length - 4 - 12;
              double widthAt(String t) =>
                  (TextPainter(text: TextSpan(text: t, style: T.tx(13, FontWeight.w700)), textDirection: TextDirection.ltr, maxLines: 1, textScaler: MediaQuery.textScalerOf(ctx))
                        ..layout())
                      .width;
              final widest = labels.map(widthAt).fold(0.0, (a, b) => a > b ? a : b);
              final size = widest <= avail ? 13.0 : (13 * avail / widest).clamp(9.0, 13.0);
              return Row(children: [
                for (final k in BudgetKind.values)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: Semantics(
                        button: true,
                        selected: k == kind,
                        child: Material(
                          color: k == kind ? context.accent.container : T.surf1,
                          shape: const StadiumBorder(),
                          child: InkWell(
                            customBorder: const StadiumBorder(),
                            onTap: () => _setKind(k),
                            child: SizedBox(
                              height: 40,
                              child: Center(
                                child: Text(budgetKindLabel(s, k),
                                    maxLines: 1,
                                    softWrap: false,
                                    overflow: TextOverflow.clip,
                                    style: T.tx(size, FontWeight.w700, k == kind ? context.accent.light : T.textDim)),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ]);
            })),
            const SizedBox(height: 12),
            if (data == null)
              const Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator()))
            else ...[
              SummaryPanel(income: data.$1.received, expense: data.$1.spent, currency: jar.baseCurrency),
              const SizedBox(height: 12),
              Panel(
                padding: const EdgeInsets.fromLTRB(12, 14, 12, 8),
                // Deslizar a los lados mueve las barras hacia periodos anteriores o siguientes.
                child: GestureDetector(
                  onHorizontalDragEnd: (d) {
                    final v = d.primaryVelocity ?? 0;
                    if (v.abs() > 200) _slide(v > 0 ? -1 : 1);
                  },
                  child: BalanceBars(
                    items: [for (final (p, sp, _, rc) in data.$2) (barLabel(s, kind, p), (rc - sp) / 100)],
                    selected: () {
                      final i = data.$2.indexWhere((x) => x.$1.fromKey == period.fromKey);
                      return i < 0 ? null : i;
                    }(),
                    valueLabel: (v) => '${v >= 0 ? '+' : '−'}${axisLabel(v.abs(), locale)}',
                    onTap: (i) => setState(() => period = data.$2[i].$1),
                  ),
                ),
              ),
              if (data.$1.expenses.every((l) => !l.hasBudget) && data.$1.income.every((l) => !l.hasBudget))
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 16, 8, 0),
                  child: Text(s.budgetEmpty, textAlign: TextAlign.center, style: T.tx(13, FontWeight.w500, T.textDim)),
                ),
              _Section(
                title: s.expenses,
                lines: data.$1.expenses,
                total: data.$1.spent,
                budget: data.$1.budget,
                fmt: fmt,
                expense: true,
                onAll: () => openList(kindKey: 'expense'),
                onLine: (c) => c.id == Repository.investmentCategoryId ? null : openList(kindKey: 'expense', root: c),
              ),
              _Section(
                title: s.income,
                lines: data.$1.income,
                total: data.$1.received,
                budget: data.$1.incomeBudget,
                fmt: fmt,
                expense: false,
                onAll: () => openList(kindKey: 'income'),
                onLine: (c) => openList(kindKey: 'income', root: c),
              ),
              Divider(height: 32, color: T.surf3),
              Row(children: [
                Text(s.totalBudget, style: T.tx(16, FontWeight.w800, T.text)),
                const Spacer(),
                Text(fmt(data.$1.received - data.$1.spent), style: T.tx(16, FontWeight.w800, T.text)),
                Text('  /  ${fmt(data.$1.incomeBudget - data.$1.budget)}', style: T.tx(14, FontWeight.w600, T.textDim)),
              ]),
            ],
          ]);
        },
      ),
    );
  }
}

String budgetKindLabel(S s, BudgetKind k) => switch (k) {
      BudgetKind.week => s.bkWeek,
      BudgetKind.month => s.bkMonth,
      BudgetKind.quarter => s.bkQuarter,
      BudgetKind.half => s.bkHalf,
      BudgetKind.year => s.bkYear,
    };

/// Título del periodo, siempre corto para que quepa en una línea.
String periodTitle(S s, BudgetKind k, Period p) => switch (k) {
      BudgetKind.week => '${s.shortDate(p.from)} – ${s.shortDate(p.to)}',
      BudgetKind.month => s.monthYear(p.from),
      BudgetKind.quarter => s.quarterTitle((p.from.month - 1) ~/ 3 + 1, p.from.year),
      BudgetKind.half => s.halfTitle((p.from.month - 1) ~/ 6 + 1, p.from.year),
      BudgetKind.year => '${p.from.year}',
    };

String barLabel(S s, BudgetKind k, Period p) => switch (k) {
      // El día; y el mes solo en la primera semana de cada mes («5 oct», «12», «19», «26», «2 nov»).
      BudgetKind.week => p.from.day <= 7 ? s.shortDate(p.from) : '${p.from.day}',
      BudgetKind.month => s.shortDate(p.from).split(' ').firstWhere((w) => int.tryParse(w) == null),
      BudgetKind.quarter => s.quarterShort((p.from.month - 1) ~/ 3 + 1),
      BudgetKind.half => s.halfShort((p.from.month - 1) ~/ 6 + 1),
      BudgetKind.year => '${p.from.year}',
    };

/// Movimientos de un periodo: todos los gastos (o ingresos) o los de una categoría raíz y sus subcategorías.
class PeriodTxnsPage extends ConsumerWidget {
  final Period period;
  final String title;
  final String kind; // expense | income
  final Category? root;
  const PeriodTxnsPage({super.key, required this.period, required this.title, required this.kind, this.root});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final locale = Localizations.localeOf(context).languageCode;
    final jar = ref.watch(currentJarProvider);
    final all = ref.watch(rangeTxnsProvider((period.fromKey, period.toKey))).value;
    final cats = ref.watch(categoriesProvider).value ?? const <Category>[];
    final cur = jar?.baseCurrency ?? 'EUR';
    final ids = root == null ? null : {root!.id, for (final c in cats) if (c.parentId == root!.id) c.id};
    final list = (all ?? const <TxnView>[])
        .where((v) => v.txn.kind == kind && v.txn.status == 'paid')
        .where((v) => ids == null || v.lines.any((l) => ids.contains(l.categoryId)))
        .toList();
    final total = list.fold<int>(0, (a, v) => a + v.displayMinor.abs());
    final groups = <String, List<TxnView>>{};
    for (final v in list) {
      groups.putIfAbsent(v.txn.date, () => []).add(v);
    }
    final heading = root?.name ?? (kind == 'income' ? s.income : s.expenses);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: T.bg,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(heading, style: T.tx(19, FontWeight.w800, T.text)),
          Text(title, style: T.tx(12, FontWeight.w600, T.textDim)),
        ]),
      ),
      body: all == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
              Panel(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                child: Row(children: [
                  Expanded(child: Text(s.nMovements(list.length), style: T.tx(14, FontWeight.w600, T.textDim))),
                  Text(Money.format(total, cur, locale: locale), style: T.tx(20, FontWeight.w800, kind == 'income' ? T.income : T.expense)),
                ]),
              ),
              if (list.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 40),
                  child: Center(child: Text(s.noMovementsPeriod, style: T.tx(14, FontWeight.w500, T.textDim))),
                )
              else
                for (final e in groups.entries) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 14, 8, 6),
                    child: Row(children: [
                      Expanded(child: Text(s.dayLabel(parseDateKey(e.key), DateTime.now()), style: T.tx(13, FontWeight.w700, T.textDim))),
                      Text(Money.format(daySum(e.value), cur, locale: locale, signed: true), style: T.tx(13, FontWeight.w600, T.textDim)),
                    ]),
                  ),
                  Panel(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    radius: 24,
                    child: Column(children: [for (final v in e.value) SwipeableTxnTile(v)]),
                  ),
                ],
            ]),
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final List<BudgetLine> lines;
  final int total;
  final int budget;
  final String Function(int) fmt;
  final bool expense;
  final VoidCallback onAll;
  final void Function(Category) onLine;
  const _Section({required this.title, required this.lines, required this.total, required this.budget, required this.fmt, required this.expense,
      required this.onAll, required this.onLine});

  @override
  Widget build(BuildContext context) {
    if (lines.isEmpty) return const SizedBox.shrink();
    final main = expense ? T.warning : T.income;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onAll,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 10),
            child: Row(children: [
              Text(title.toUpperCase(), style: T.tx(14, FontWeight.w800, T.text)),
              Icon(Icons.chevron_right_rounded, size: 20, color: T.textFaint),
              const Spacer(),
              Text(fmt(total), style: T.tx(15, FontWeight.w800, main)),
              Text(' / ${fmt(budget)}', style: T.tx(14, FontWeight.w600, T.textDim)),
            ]),
          ),
        ),
      ),
      // Tantas columnas como quepan (3 en el móvil; más en tablet), con altura fija para el círculo y los textos.
      GridView(
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 160,
          mainAxisSpacing: 8,
          mainAxisExtent: 96 + 8 + MediaQuery.textScalerOf(context).scale(13) * 1.4 * 2 + MediaQuery.textScalerOf(context).scale(14) * 1.4 +
              MediaQuery.textScalerOf(context).scale(12) * 1.4 + 8,
        ),
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        children: [
          for (final l in lines)
            InkWell(borderRadius: BorderRadius.circular(20), onTap: () => onLine(l.category), child: _Ring(line: l, fmt: fmt, expense: expense)),
        ],
      ),
    ]);
  }
}

class _Ring extends StatelessWidget {
  final BudgetLine line;
  final String Function(int) fmt;
  final bool expense;
  const _Ring({required this.line, required this.fmt, required this.expense});

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final color = T.categoryColor(line.category.color);
    final over = expense && line.hasBudget && line.spent > line.available;
    final progress = !line.hasBudget ? (line.spent > 0 ? 1.0 : 0.0) : (line.spent / (line.available <= 0 ? 1 : line.available)).clamp(0.0, 1.0);
    final ringColor = over ? T.expense : (expense ? T.warning : T.income);
    return Semantics(
      label: '${line.category.name}: ${fmt(line.spent)} ${s.spentOf} ${fmt(line.available)}',
      excludeSemantics: true,
      child: Column(children: [
        SizedBox(
          width: 86,
          height: 86,
          child: Stack(alignment: Alignment.center, children: [
            SizedBox.expand(
              child: CircularProgressIndicator(
                value: progress,
                strokeWidth: 5,
                backgroundColor: T.surf3,
                color: line.hasBudget ? ringColor : T.textFaint,
              ),
            ),
            Container(
              width: 66,
              height: 66,
              decoration: BoxDecoration(color: color.withValues(alpha: 0.16), shape: BoxShape.circle),
              child: Icon(iconFor(line.category.icon), color: color, size: 30, fill: 1),
            ),
          ]),
        ),
        const SizedBox(height: 8),
        WordSafeText(line.category.name, style: T.tx(13, FontWeight.w600, T.text)),
        Text(fmt(line.spent), style: T.tx(14, FontWeight.w800, over ? T.expense : (expense ? T.warning : T.income))),
        Text(line.hasBudget ? fmt(line.available) : s.noLimit, style: T.tx(12, FontWeight.w600, T.textDim)),
      ]),
    );
  }
}

/// Editar límites mensuales por categoría (y arrastre).
class EditBudgetPage extends ConsumerStatefulWidget {
  const EditBudgetPage({super.key});

  @override
  ConsumerState<EditBudgetPage> createState() => _EditBudgetPageState();
}

class _EditBudgetPageState extends ConsumerState<EditBudgetPage> {
  String kind = 'expense';

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final a = context.accent;
    final locale = Localizations.localeOf(context).languageCode;
    final jar = ref.watch(currentJarProvider);
    final cats = (ref.watch(categoriesProvider).value ?? const <Category>[]).where((c) => c.kind == kind && c.parentId == null).toList();
    final items = {for (final b in ref.watch(budgetProvider).value ?? const <BudgetItem>[]) b.categoryId: b};
    final repo = ref.read(repositoryProvider);
    if (jar == null) return const Scaffold();
    return Scaffold(
      appBar: AppBar(title: Text(s.editBudget, style: T.tx(20, FontWeight.w800, T.text)), backgroundColor: T.bg),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
        SegmentedButton<String>(
          showSelectedIcon: false,
          style: SegmentedButton.styleFrom(
            selectedBackgroundColor: a.container,
            selectedForegroundColor: a.light,
            foregroundColor: T.textDim,
            side: BorderSide(color: T.outline),
            textStyle: T.tx(14, FontWeight.w700),
          ),
          segments: [ButtonSegment(value: 'expense', label: Text(s.expensesTab)), ButtonSegment(value: 'income', label: Text(s.incomeTab))],
          selected: {kind},
          onSelectionChanged: (v) => setState(() => kind = v.first),
        ),
        const SizedBox(height: 12),
        GuideTarget('bud.editList', child: Panel(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(children: [
            for (final c in cats)
              () {
                final b = items[c.id];
                return Column(children: [
                  ListTile(
                    leading: TonalIcon(c.icon, T.categoryColor(c.color), size: 36, radius: 12),
                    title: Text(c.name, style: T.tx(15, FontWeight.w600, T.text)),
                    trailing: Text(b == null ? s.noLimit : Money.format(b.amountMinor, jar.baseCurrency, locale: locale),
                        style: T.tx(14, FontWeight.w700, b == null ? T.textDim : T.text)),
                    onTap: () async {
                      final v = await askText(context, title: s.budgetOf(c.name),
                          initial: b == null ? '' : (b.amountMinor / 100).toStringAsFixed(2).replaceAll('.', ','));
                      if (v == null) return;
                      final amount = parseSigned(v);
                      await repo.setBudget(jarId: jar.id, categoryId: c.id, amountMinor: amount == null || amount <= 0 ? null : amount);
                    },
                  ),
                  if (b != null)
                    SwitchListTile(
                      contentPadding: const EdgeInsets.only(left: 72, right: 16),
                      dense: true,
                      title: Text(s.rolloverLabel, style: T.tx(13, FontWeight.w600, T.text)),
                      subtitle: Text(s.rolloverHint, style: T.tx(11, FontWeight.w500, T.textDim)),
                      value: b.rollover,
                      onChanged: (v) => repo.setBudget(jarId: jar.id, categoryId: c.id, rollover: v),
                    ),
                ]);
              }(),
          ]),
        )),
      ]),
    );
  }
}
