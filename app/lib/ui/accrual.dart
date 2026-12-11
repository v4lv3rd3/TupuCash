import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/ids.dart';
import '../core/money.dart';
import '../data/recurring.dart' show InterestAccrual;
import '../l10n/strings.dart';
import '../state/providers.dart';
import 'remuneration_calc.dart';
import 'theme.dart';
import 'widgets.dart';

/// Lo que se enseña de una cuenta remunerada: lo acumulado hasta hoy o, si el periodo acaba de empezar (p. ej. abono
/// diario), la estimación del próximo abono.
({int minor, bool projected}) accrualShown(InterestAccrual a) =>
    a.elapsedDays == 0 ? (minor: a.projectedNetMinor, projected: true) : (minor: a.netMinor, projected: false);

/// Tarjeta de la ficha de cuenta: interés acumulado (neto) y cuándo se abona. Si la cuenta comparte la remuneración,
/// la de su grupo. Al tocarla, el desglose.
class AccrualCard extends ConsumerWidget {
  final String accountId;
  const AccrualCard({super.key, required this.accountId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final locale = Localizations.localeOf(context).languageCode;
    final list = ref.watch(accrualsProvider).value ?? const <InterestAccrual>[];
    final a = list.where((x) => x.account.id == accountId || x.pooled.any((p) => p.id == accountId)).firstOrNull;
    if (a == null) return const SizedBox.shrink();
    final shown = accrualShown(a);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Panel(
        padding: EdgeInsets.zero,
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: () => showAccrualSheet(context, a),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Row(children: [
              TonalIcon('savings', context.accent.color),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(shown.projected ? s.nextInterest : s.accruedInterest, style: T.tx(13, FontWeight.w600, T.textDim)),
                  Text(s.payIn(a.daysToPay), style: T.tx(15, FontWeight.w700, T.text)),
                  if (a.account.id != accountId)
                    Text(s.accrualVia(a.account.name), style: T.tx(12, FontWeight.w500, T.textDim)),
                ]),
              ),
              const SizedBox(width: 8),
              Text(Money.format(shown.minor, a.currency, locale: locale, signed: true),
                  style: T.tx(18, FontWeight.w800, context.accent.color)),
            ]),
          ),
        ),
      ),
    );
  }
}

String _pct(double v) => (v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2)).replaceAll('.', ',');

/// «2,25 % TAE» o «0,15 % semanal».
String rateLabel(S s, InterestAccrual a) =>
    '${a.rule.rate.replaceAll('.', ',')} % ${a.rule.rateType == 'apy' ? 'TAE' : s.ratePer(a.rule.frequency)}';

/// Totales de todas las remuneraciones de la hucha, en su moneda: acumulado, al mes y al año.
({int accrued, int month, int year}) _totals(List<InterestAccrual> list, String base, Map<String, double> rates) {
  var acc = 0, m = 0, y = 0;
  for (final a in list) {
    acc += Money.convert(accrualShown(a).minor, a.currency, base, rates);
    m += Money.convert(a.monthlyNetMinor, a.currency, base, rates);
    y += Money.convert(a.yearlyNetMinor, a.currency, base, rates);
  }
  return (accrued: acc, month: m, year: y);
}

/// En Saldo, la primera fila (antes de las secciones), como una cuenta más: lo acumulado y cuánto da al mes. Al
/// tocarla, la pantalla de Remuneración.
class RemunerationRow extends ConsumerWidget {
  const RemunerationRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final locale = Localizations.localeOf(context).languageCode;
    final jar = ref.watch(currentJarProvider);
    final rates = ref.watch(ratesProvider);
    final list = ref.watch(accrualsProvider).value ?? const <InterestAccrual>[];
    if (jar == null || list.isEmpty) return const SizedBox.shrink();
    final base = jar.baseCurrency;
    final tot = _totals(list, base, rates);
    final a = context.accent;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Material(
        color: T.surf1,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24), side: BorderSide(color: a.color.withValues(alpha: 0.25))),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => Navigator.push(context, appPageRoute(name: 'RemunerationPage', builder: (_) => const RemunerationPage())),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
            child: Row(children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: a.container, borderRadius: BorderRadius.circular(14)),
                child: Icon(Icons.percent_rounded, color: a.color, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(s.remunerationSection, style: T.tx(15, FontWeight.w700, T.text)),
                  Text(s.remunerationRowSub(list.length, Money.format(tot.month, base, locale: locale)),
                      style: T.tx(12, FontWeight.w500, T.textDim)),
                ]),
              ),
              const SizedBox(width: 8),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(Money.format(tot.accrued, base, locale: locale, signed: true), style: T.tx(15, FontWeight.w800, a.color)),
                Text(s.accruedShort, style: T.tx(12, FontWeight.w500, T.textDim)),
              ]),
              const SizedBox(width: 4),
              Icon(Icons.chevron_right_rounded, color: T.textFaint),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Remuneración: lo acumulado entre todas, la estimación al mes y al año, y cada una con su tipo, cuándo se paga, lo
/// acumulado y lo que da al mes. Al tocar una, su desglose.
class RemunerationPage extends ConsumerWidget {
  const RemunerationPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final locale = Localizations.localeOf(context).languageCode;
    final jar = ref.watch(currentJarProvider);
    final rates = ref.watch(ratesProvider);
    final list = ref.watch(accrualsProvider).value ?? const <InterestAccrual>[];
    final a = context.accent;
    final base = jar?.baseCurrency ?? 'EUR';
    final tot = _totals(list, base, rates);
    String money(int m, String cur, {bool signed = false}) => Money.format(m, cur, locale: locale, signed: signed);
    Widget stat(String label, String value) => Expanded(
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(color: T.surf2, borderRadius: BorderRadius.circular(16)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: T.tx(12, FontWeight.w600, T.textDim)),
              FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(value, style: T.tx(18, FontWeight.w800, T.text))),
            ]),
          ),
        );
    Widget chip(String text, {bool accent = false}) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(color: accent ? a.container : T.surf2, borderRadius: BorderRadius.circular(99)),
          child: Text(text, style: T.tx(12, FontWeight.w700, accent ? a.light : T.text)),
        );
    return Scaffold(
      appBar: AppBar(title: Text(s.remunerationSection, style: T.tx(20, FontWeight.w800, T.text)), backgroundColor: T.bg),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
        Panel(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.accruedToday, style: T.tx(13, FontWeight.w500, T.textDim)),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(money(tot.accrued, base, signed: true), style: T.tx(34, FontWeight.w800, a.color).copyWith(letterSpacing: -1)),
            ),
            const SizedBox(height: 14),
            Row(children: [
              stat(s.monthLabel, '≈ ${money(tot.month, base)}'),
              const SizedBox(width: 10),
              stat(s.yearLabel, '≈ ${money(tot.year, base)}'),
            ]),
            const SizedBox(height: 12),
            Text(s.remunerationNote, style: T.tx(12, FontWeight.w500, T.textDim)),
          ]),
        ),
        const SizedBox(height: 12),
        // La calculadora: cómo crecerá el dinero y cuánto hace falta para cobrar lo que quieras (solo simulación).
        Material(
          color: a.container,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: a.color.withValues(alpha: 0.5))),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => Navigator.push(context, appPageRoute(name: 'RemunerationCalcPage', builder: (_) => const RemunerationCalcPage())),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
              child: Row(children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: a.color, borderRadius: BorderRadius.circular(14)),
                  child: Icon(Icons.calculate_rounded, color: a.ink, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(s.calcTitle, style: T.tx(15, FontWeight.w800, T.text)),
                    Text(s.calcRowSub, style: T.tx(12, FontWeight.w500, T.textDim)),
                  ]),
                ),
                Icon(Icons.chevron_right_rounded, color: T.textDim),
              ]),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 20, 6, 8),
          child: Text(s.byAccount.toUpperCase(), style: T.tx(12, FontWeight.w800, T.textDim).copyWith(letterSpacing: 0.8)),
        ),
        for (final x in list)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Material(
              color: T.surf1,
              borderRadius: BorderRadius.circular(20),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => showAccrualSheet(context, x),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(x.account.name, style: T.tx(15, FontWeight.w700, T.text)),
                          Text(
                            x.pooled.isNotEmpty
                                ? s.accrualWith(x.pooled.map((p) => p.name).join(', '))
                                : x.withholdingPct > 0
                                    ? s.withholdingPct(_pct(x.withholdingPct))
                                    : s.noWithholding,
                            style: T.tx(12, FontWeight.w500, T.textDim),
                          ),
                        ]),
                      ),
                      const SizedBox(width: 8),
                      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Text(money(accrualShown(x).minor, x.currency, signed: true), style: T.tx(15, FontWeight.w800, a.color)),
                        Text(s.accruedShort, style: T.tx(12, FontWeight.w500, T.textDim)),
                      ]),
                    ]),
                    const SizedBox(height: 8),
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      chip(rateLabel(s, x)),
                      chip(s.paysOn(s.shortDate(parseDateKey(x.nextPay)), s.inDays(x.daysToPay))),
                      chip('≈ ${money(x.monthlyNetMinor, x.currency)} ${s.perMonth}', accent: true),
                    ]),
                  ]),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

/// Desglose: neto, bruto, retención, sobre qué saldo, días del periodo, próximo abono y estimación del completo.
Future<void> showAccrualSheet(BuildContext context, InterestAccrual a) {
  final s = context.s;
  final locale = Localizations.localeOf(context).languageCode;
  String money(int m) => Money.format(m, a.currency, locale: locale);
  String pct(double v) => (v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2)).replaceAll('.', ',');
  Widget row(String label, String value, {bool strong = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(flex: 3, child: Text(label, style: T.tx(14, FontWeight.w500, T.textDim))),
          const SizedBox(width: 12),
          Expanded(
            flex: 2,
            child: Text(value,
                textAlign: TextAlign.end, style: T.tx(strong ? 16 : 14, strong ? FontWeight.w800 : FontWeight.w600, T.text)),
          ),
        ]),
      );
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${s.accruedInterest} · ${a.account.name}', style: T.tx(18, FontWeight.w800, T.text)),
          Text(rateLabel(s, a), style: T.tx(13, FontWeight.w600, T.textDim)),
          if (a.pooled.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(s.accrualWith(a.pooled.map((p) => '«${p.name}»').join(', ')),
                  style: T.tx(13, FontWeight.w500, T.textDim)),
            ),
          const SizedBox(height: 12),
          row(s.accrualGross, money(a.grossMinor)),
          row(s.accrualWithholding(pct(a.withholdingPct)), '−${money(a.withholdingMinor)}'),
          const Divider(height: 16),
          row(s.accrualNet, money(a.netMinor), strong: true),
          const SizedBox(height: 8),
          row(s.accrualBase, money(a.baseMinor)),
          row(s.accrualProgress(a.elapsedDays, a.periodDays), ''),
          row(s.accrualNextPay, s.shortDate(parseDateKey(a.nextPay))),
          row(s.accrualProjected, money(a.projectedNetMinor)),
          row(s.monthlyNetLabel, '≈ ${money(a.monthlyNetMinor)}'),
          row(s.yearlyNetLabel, '≈ ${money(a.yearlyNetMinor)}'),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () {
              Navigator.pop(ctx);
              Navigator.push(context, appPageRoute(name: 'RemunerationCalcPage', builder: (_) => RemunerationCalcPage(focusAccountId: a.account.id)));
            },
            icon: const Icon(Icons.calculate_rounded),
            label: Text(s.calcSimulate),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
          ),
        ]),
      ),
    ),
  );
}
