import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../ui/kit.dart';
import '../ui/theme.dart';
import 'admin_strings.dart';
import 'client.dart';
import 'pages.dart' show Loaded, Row2, emptyPage, iconBox, listOf, pageList, run;
import 'perf_summary.dart';

/// Rendimiento de las apps («Medir el rendimiento», que se activa en cada app durante 24 h): un dispositivo por fila;
/// al tocarlo, lo medido resumido, con la descarga en JSON para estudiarlo.
class PerfPage extends StatefulWidget {
  final AdminClient client;
  const PerfPage({super.key, required this.client});

  @override
  State<PerfPage> createState() => _PerfPageState();
}

class _PerfPageState extends State<PerfPage> {
  Key key = UniqueKey();

  @override
  Widget build(BuildContext context) {
    final s = context.a;
    return Loaded(
      key: key,
      load: () => widget.client.get('perf'),
      builder: (context, d, reload) {
        final list = listOf(d, 'devices');
        if (list.isEmpty) return emptyPage(s.perfEmpty);
        return pageList([
          Panel(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(children: [
              for (final x in list)
                Row2(
                  leading: iconBox(context, (x['platform'] as String) == 'web' ? Icons.language_rounded : Icons.smartphone_rounded),
                  title: '${x['user']} · ${(x['device'] as String).isEmpty ? x['platform'] : x['device']}',
                  lines: ['App ${x['app']} · ${s.perfReports(x['reports'] as int)}', s.when(x['last'] as int)],
                  trailing: Icon(Icons.chevron_right_rounded, color: T.textFaint),
                  onTap: () async {
                    await showDialog<void>(context: context, builder: (_) => PerfDialog(client: widget.client, device: x));
                    setState(() => key = UniqueKey());
                  },
                ),
            ]),
          ),
        ]);
      },
    );
  }
}

class PerfDialog extends StatelessWidget {
  final AdminClient client;
  final Map<String, dynamic> device;
  const PerfDialog({super.key, required this.client, required this.device});

  @override
  Widget build(BuildContext context) {
    final s = context.a;
    final id = device['deviceId'] as String;
    final h = MediaQuery.sizeOf(context).height;
    return AlertDialog(
      backgroundColor: T.surf1,
      title: Text('${device['user']} · ${device['device']}', style: T.tx(18, FontWeight.w800, T.text)),
      content: SizedBox(
        width: 900,
        height: math.min(h * .7, 680),
        child: Loaded(
          load: () => client.get('perf/$id?limit=600'),
          builder: (context, d, reload) => _PerfView(PerfSummary.of(listOf(d, 'reports'))),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () async {
            final ok = await run(context, () => client.delete('perf/$id'), ok: s.done);
            if (ok != null && context.mounted) Navigator.pop(context);
          },
          child: Text(s.perfDelete, style: TextStyle(color: T.expense)),
        ),
        TextButton(onPressed: () => run(context, () => client.download('perf/$id/download')), child: Text(s.perfDownload)),
        FilledButton(onPressed: () => Navigator.pop(context), child: Text(s.close)),
      ],
    );
  }
}

class _PerfView extends StatelessWidget {
  final PerfSummary p;
  const _PerfView(this.p);

  @override
  Widget build(BuildContext context) {
    final s = context.a;
    final es = s.lang != 'en';
    String n(num v) {
      final t = v >= 100 ? '${v.round()}' : v.toStringAsFixed(1);
      return es ? t.replaceAll('.', ',') : t;
    }

    String mb(int bytes) => n(bytes / (1024 * 1024));
    String day(DateTime d) => '${d.day}/${d.month} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    Widget title(String t) => Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 6),
          child: Text(t, style: T.tx(14, FontWeight.w800, T.text)),
        );
    Widget line(String t, {Color? color}) => Padding(
          padding: const EdgeInsets.only(bottom: 3),
          child: SelectableText(t, style: T.tx(13, FontWeight.w500, color ?? T.textDim)),
        );
    String label(String key) => key.contains(':') ? key.substring(key.indexOf(':') + 1) : key;
    Widget stats(List<PerfStat> list, {int max = 30}) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final t in list.take(max))
              line('${label(t.key)}: ${t.n} · ${n(t.p50)} · ${n(t.p90)} · ${n(t.max)}',
                  color: t.p90 >= 1000 ? T.expense : (t.p90 >= 300 ? T.text : null)),
          ],
        );
    final ctx = p.context;
    final slowPct = p.frames == 0 ? 0 : p.slowFrames * 100 ~/ p.frames;
    final verySlowPct = p.frames == 0 ? 0 : p.verySlowFrames * 100 ~/ p.frames;
    return ListView(children: [
      line('${s.perfReports(p.reports)}${p.from == null || p.to == null ? '' : ' · ${s.perfSpan(day(p.from!), day(p.to!))}'}', color: T.text),
      title(s.perfDevice),
      line([
        'App ${ctx['app'] ?? '?'}',
        if (ctx['os'] != null) '${ctx['os']}${ctx['osVersion'] == null ? '' : ' ${ctx['osVersion']}'}',
        if (ctx['pwa'] == true) 'PWA',
        if (ctx['renderer'] != null) '${ctx['renderer']}',
        if (ctx['screen'] != null) '${ctx['screen']} @${ctx['dpr']}x',
        if (ctx['cores'] != null) s.perfCores(ctx['cores']!),
        if (ctx['deviceMemoryGb'] != null) '${ctx['deviceMemoryGb']} GB',
        if (ctx['textScale'] != null && ctx['textScale'] != 1 && ctx['textScale'] != 1.0) s.perfTextScale(ctx['textScale']!),
      ].join(' · ')),
      if (ctx['userAgent'] != null) line('${ctx['userAgent']}'),
      title(s.perfFrames),
      line(s.perfFramesLine(p.frames, slowPct, verySlowPct), color: slowPct >= 10 ? T.expense : null),
      if (p.frameP90 != null) line(s.perfFramesP90(n(p.frameP90!), n(p.buildP90!), n(p.rasterP90!), n(p.frameMax!))),
      for (final (t, g) in [(s.perfTimes, ''), (s.perfScreens, 'pantalla:'), (s.perfDb, 'db:')])
        if (p.group(g).isNotEmpty) ...[
          title(t),
          if (g.isEmpty || p.group('').isEmpty && g == 'pantalla:') line(s.perfHow),
          stats(p.group(g)),
        ],
      title(s.perfMemory),
      if (p.memoryMax != null)
        line(s.perfMemoryMax(mb(p.memoryMax!), p.memoryKind == 'rss' ? s.perfMemoryRss : s.perfMemoryJs))
      else
        line(s.perfNoMemory),
      if (p.storage != null) line(s.perfStorage(mb(p.storage!))),
      if (p.counters.isNotEmpty) ...[
        title(s.perfCounters),
        for (final e in p.counters.entries) line('${e.key}: ${e.value}', color: T.text),
      ],
      if (p.events.isNotEmpty) ...[
        title(s.perfEvents),
        for (final e in p.events.take(40)) line('${e.$1.day}/${e.$1.month} ${e.$2}'),
      ],
    ]);
  }
}
