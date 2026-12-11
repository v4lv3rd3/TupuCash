import 'dart:math' as math;

/// Una medida juntando varios resúmenes: cuántas, mediana y p90 aproximados (media de los de cada resumen, pesada por
/// cuántas había) y el máximo de verdad.
class PerfStat {
  final String key;
  final int n;
  final double p50, p90, max;
  const PerfStat(this.key, this.n, this.p50, this.p90, this.max);
}

/// Lo que enseña el panel de los resúmenes de «Medir el rendimiento» de un dispositivo (del más nuevo al más viejo,
/// como los da el servidor).
class PerfSummary {
  final int reports;
  final DateTime? from, to;
  final Map<String, Object?> context;
  final int frames, slowFrames, verySlowFrames;
  final double? frameP90, frameMax, buildP90, rasterP90;
  final List<PerfStat> timings;
  final String? memoryKind;
  final int? memoryMax, storage;
  final Map<String, int> counters;
  final List<(DateTime, String)> events;

  PerfSummary._({
    required this.reports,
    required this.from,
    required this.to,
    required this.context,
    required this.frames,
    required this.slowFrames,
    required this.verySlowFrames,
    required this.frameP90,
    required this.frameMax,
    required this.buildP90,
    required this.rasterP90,
    required this.timings,
    required this.memoryKind,
    required this.memoryMax,
    required this.storage,
    required this.counters,
    required this.events,
  });

  /// Las medidas de un grupo: `pantalla:` (pantallas y pestañas), `db:` (base de datos) o el resto.
  List<PerfStat> group(String prefix) => [
        for (final t in timings)
          if (prefix.isEmpty ? !t.key.contains(':') : t.key.startsWith(prefix)) t,
      ]..sort((a, b) => b.p90.compareTo(a.p90));

  static double _num(Object? v) => v is num ? v.toDouble() : 0;

  factory PerfSummary.of(List<Map<String, dynamic>> rows) {
    final reports = [for (final r in rows) if (r['report'] is Map) (r['report'] as Map).cast<String, Object?>()];
    DateTime? from, to;
    var frames = 0, slow = 0, verySlow = 0;
    double framesP90W = 0, buildP90W = 0, rasterP90W = 0, frameMax = 0;
    final acc = <String, ({int n, double p50, double p90, double max})>{};
    String? memoryKind;
    int? memoryMax, storage;
    final counters = <String, int>{};
    final events = <(DateTime, String)>[];
    for (final r in reports) {
      final f = r['from'] is int ? DateTime.fromMillisecondsSinceEpoch(r['from'] as int) : null;
      final t = r['to'] is int ? DateTime.fromMillisecondsSinceEpoch(r['to'] as int) : null;
      if (f != null && (from == null || f.isBefore(from))) from = f;
      if (t != null && (to == null || t.isAfter(to))) to = t;
      final fr = r['frames'] is Map ? (r['frames'] as Map) : const {};
      final n = (fr['n'] as num?)?.toInt() ?? 0;
      frames += n;
      slow += (fr['slow'] as num?)?.toInt() ?? 0;
      verySlow += (fr['verySlow'] as num?)?.toInt() ?? 0;
      double p90Of(String k) => fr[k] is Map ? _num((fr[k] as Map)['p90']) : 0;
      framesP90W += p90Of('total') * n;
      buildP90W += p90Of('build') * n;
      rasterP90W += p90Of('raster') * n;
      if (fr['total'] is Map) frameMax = math.max(frameMax, _num((fr['total'] as Map)['max']));
      final timings = r['timings'] is Map ? (r['timings'] as Map) : const {};
      for (final e in timings.entries) {
        if (e.value is! Map || e.key is! String) continue;
        final v = e.value as Map;
        final k = (v['n'] as num?)?.toInt() ?? 0;
        if (k <= 0) continue;
        final old = acc[e.key as String];
        acc[e.key as String] = old == null
            ? (n: k, p50: _num(v['p50']) * k, p90: _num(v['p90']) * k, max: _num(v['max']))
            : (n: old.n + k, p50: old.p50 + _num(v['p50']) * k, p90: old.p90 + _num(v['p90']) * k, max: math.max(old.max, _num(v['max'])));
      }
      final mem = r['memory'] is Map ? (r['memory'] as Map) : const {};
      memoryKind ??= mem['kind'] as String?;
      final mx = (mem['max'] as num?)?.toInt();
      if (mx != null) memoryMax = math.max(memoryMax ?? 0, mx);
      storage ??= (r['storage'] as num?)?.toInt(); // el del resumen más nuevo
      final c = r['counters'] is Map ? (r['counters'] as Map) : const {};
      for (final e in c.entries) {
        if (e.key is String && e.value is num) counters[e.key as String] = (counters[e.key as String] ?? 0) + (e.value as num).toInt();
      }
      final day = f ?? DateTime(2000);
      for (final ev in (r['events'] is List ? r['events'] as List : const [])) {
        if (ev is String) events.add((day, ev));
      }
    }
    return PerfSummary._(
      reports: reports.length,
      from: from,
      to: to,
      context: reports.isEmpty || reports.first['context'] is! Map ? const {} : (reports.first['context'] as Map).cast<String, Object?>(),
      frames: frames,
      slowFrames: slow,
      verySlowFrames: verySlow,
      frameP90: frames == 0 ? null : framesP90W / frames,
      frameMax: frames == 0 ? null : frameMax,
      buildP90: frames == 0 ? null : buildP90W / frames,
      rasterP90: frames == 0 ? null : rasterP90W / frames,
      timings: [for (final e in acc.entries) PerfStat(e.key, e.value.n, e.value.p50 / e.value.n, e.value.p90 / e.value.n, e.value.max)],
      memoryKind: memoryKind,
      memoryMax: memoryMax,
      storage: storage,
      counters: counters,
      events: events,
    );
  }
}
