import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tupucash_core/tupucash_core.dart';

import '../data/inflation.dart';
import '../l10n/strings.dart';
import 'kit.dart';
import 'theme.dart';

/// Ajustes → Inflación (SPEC §11.5): de dónde salen los datos, cómo se estima la futura y los últimos meses.
class InflationPage extends ConsumerWidget {
  const InflationPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final st = ref.watch(inflationProvider);
    final n = ref.read(inflationProvider.notifier);
    final a = context.accent;
    final locale = Localizations.localeOf(context).languageCode;
    String pct(double? v) => v == null ? '—' : '${v.toStringAsFixed(1).replaceAll('.', locale == 'en' ? '.' : ',')} %';
    Widget option<V>(V value, String title, String sub, {String? trailing}) => RadioListTile<V>(
          value: value,
          title: Row(children: [
            Expanded(child: Text(title, style: T.tx(15, FontWeight.w700, T.text))),
            if (trailing != null) Text(trailing, style: T.tx(15, FontWeight.w800, a.color)),
          ]),
          subtitle: sub.isEmpty ? null : Text(sub, style: T.tx(12, FontWeight.w500, T.textDim)),
        );
    final series = st.series;
    final last = series.latest == null ? '—' : s.monthYear(InflationSeries.parseYm(series.latest!)).toLowerCase();
    final status = !st.enabled
        ? s.inflOff
        : series.fetchedAt == null
            ? s.inflBundled(last)
            : s.inflUpdated(series.source == 'server' ? s.inflSrcServer : s.inflSrcDevice, s.shortDate(series.fetchedAt!), last);
    final rates = series.lastAnnualRates(12);
    final maxRate = rates.fold(0.5, (m, r) => r.$2.abs() > m ? r.$2.abs() : m);
    return Scaffold(
      appBar: AppBar(title: Text(s.inflTitle, style: T.tx(20, FontWeight.w800, T.text)), backgroundColor: T.bg),
      body: MaxWidth(
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
          Text(s.inflIntro, style: T.tx(13, FontWeight.w500, T.textDim)),
          SectionLabel(s.inflSourceTitle),
          Panel(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: RadioGroup<InflationSource?>(
              groupValue: st.chosen,
              onChanged: n.setSource,
              child: Column(children: [
                option<InflationSource?>(null, s.inflAuto, s.inflAutoSub),
                option<InflationSource?>(InflationSource.server, s.inflServer, st.connected ? s.inflServerSub : '${s.inflServerSub}\n${s.inflNoServer}'),
                if (!kIsWeb) option<InflationSource?>(InflationSource.device, s.inflDevice, s.inflDeviceSub),
                option<InflationSource?>(InflationSource.off, s.inflOff, s.inflOffSub),
              ]),
            ),
          ),
          if (kIsWeb) Padding(padding: const EdgeInsets.only(top: 6), child: Text(s.inflWebNote, style: T.tx(12, FontWeight.w500, T.textDim))),
          const SizedBox(height: 10),
          Panel(
            padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
            child: Row(children: [
              Icon(Icons.circle, size: 10, color: !st.enabled ? T.textFaint : (st.error != null ? T.warning : T.income)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(status, style: T.tx(13, FontWeight.w600, T.text)),
                  if (st.serverOld && st.enabled)
                    Text(st.chosen == null && !kIsWeb ? s.inflServerOldAuto : s.inflServerOld, style: T.tx(12, FontWeight.w500, T.warning))
                  else if (st.error != null && st.enabled)
                    Text(s.inflError, style: T.tx(12, FontWeight.w500, T.warning)),
                ]),
              ),
              if (st.enabled)
                st.loading
                    ? const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)))
                    : TextButton(onPressed: () => n.refresh(force: true), child: Text(s.inflUpdateNow)),
            ]),
          ),
          SectionLabel(s.inflFutureTitle),
          Text(s.inflFutureIntro, style: T.tx(12, FontWeight.w500, T.textDim)),
          const SizedBox(height: 8),
          Panel(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: RadioGroup<FutureInflation>(
              groupValue: st.future,
              onChanged: (v) async {
                if (v == null) return;
                if (v != FutureInflation.fixed) return n.setFuture(v);
                final t = await askText(context, title: s.inflFixed, initial: st.fixedPct.toString().replaceAll('.', ','), label: '%');
                final x = double.tryParse((t ?? '').replaceAll(',', '.'));
                if (x != null && x.isFinite) await n.setFuture(FutureInflation.fixed, fixedPct: x);
              },
              child: Column(children: [
                option(FutureInflation.last12, s.inflLast12, '', trailing: pct(series.averageAnnual(12))),
                option(FutureInflation.last60, s.inflLast60, '', trailing: pct(series.averageAnnual(60))),
                option(FutureInflation.fixed, s.inflFixed, '', trailing: pct(st.fixedPct)),
              ]),
            ),
          ),
          if (rates.isNotEmpty) ...[
            SectionLabel(s.inflLastMonths),
            Panel(
              padding: const EdgeInsets.fromLTRB(10, 14, 10, 10),
              child: SizedBox(
                height: 150,
                child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  for (final (ym, r) in rates)
                    Expanded(
                      child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                        FittedBox(fit: BoxFit.scaleDown, child: Text(pct(r).replaceAll(' %', ''), style: T.tx(10, FontWeight.w700, T.textDim))),
                        const SizedBox(height: 3),
                        Container(
                          width: 14,
                          height: (r.abs() / maxRate * 96).clamp(2, 96).toDouble(),
                          decoration: BoxDecoration(color: r < 0 ? T.income : a.color, borderRadius: const BorderRadius.vertical(top: Radius.circular(4))),
                        ),
                        const SizedBox(height: 6),
                        FittedBox(fit: BoxFit.scaleDown, child: Text(s.monthAbbr(InflationSeries.parseYm(ym)), style: T.tx(11, FontWeight.w600, T.textDim))),
                      ]),
                    ),
                ]),
              ),
            ),
          ],
          Padding(padding: const EdgeInsets.only(top: 10), child: Text(s.inflSourceNote, style: T.tx(12, FontWeight.w500, T.textDim))),
        ]),
      ),
    );
  }
}

/// Lo que dice la fila de Ajustes: de dónde y hasta qué mes, o «Desactivada».
String inflationRowSub(S s, InflationState st) {
  if (!st.enabled) return s.inflOff;
  final l = st.series.latest;
  final src = st.source == InflationSource.server ? s.inflServer : s.inflDevice;
  return l == null ? src : '$src · ${s.monthYear(InflationSeries.parseYm(l)).toLowerCase()}';
}
