import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/ids.dart';
import '../core/money.dart';
import '../data/recurring.dart' show InterestAccrual;
import '../l10n/strings.dart';
import '../state/providers.dart';
import 'balance.dart' show accountColor;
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

/// Bloque de Saldo: todas las remuneraciones (cuentas y cripto) con lo acumulado y el total.
class RemunerationSection extends ConsumerWidget {
  const RemunerationSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final locale = Localizations.localeOf(context).languageCode;
    final jar = ref.watch(currentJarProvider);
    final rates = ref.watch(ratesProvider);
    final list = ref.watch(accrualsProvider).value ?? const <InterestAccrual>[];
    if (jar == null || list.isEmpty) return const SizedBox.shrink();
    final base = jar.baseCurrency;
    final total = list.fold(0, (x, a) => x + Money.convert(accrualShown(a).minor, a.currency, base, rates));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(6, 20, 6, 8),
        child: Row(children: [
          Expanded(
            child: Text(s.remunerationSection.toUpperCase(),
                style: T.tx(12, FontWeight.w800, T.textDim).copyWith(letterSpacing: 0.8)),
          ),
          Text(Money.format(total, base, locale: locale, signed: true), style: T.tx(13, FontWeight.w700, T.textDim)),
        ]),
      ),
      Panel(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(children: [
          for (final a in list)
            InkWell(
              onTap: () => showAccrualSheet(context, a),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(children: [
                  TonalIcon(a.account.icon, accountColor(a.account)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(
                        a.pooled.isEmpty ? a.account.name : '${a.account.name} +${a.pooled.length}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: T.tx(15, FontWeight.w600, T.text),
                      ),
                      Text(s.payIn(a.daysToPay), style: T.tx(12, FontWeight.w500, T.textDim)),
                    ]),
                  ),
                  const SizedBox(width: 8),
                  Text(Money.format(accrualShown(a).minor, a.currency, locale: locale, signed: true),
                      style: T.tx(15, FontWeight.w700, context.accent.color)),
                ]),
              ),
            ),
        ]),
      ),
    ]);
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
        ]),
      ),
    ),
  );
}
