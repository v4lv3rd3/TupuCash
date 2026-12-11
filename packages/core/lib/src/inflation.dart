import 'dart:math' as math;

/// Inflación de España: el índice general del IPC del INE, mes a mes (SPEC §11.5). Lo comparten el servidor (que lo
/// baja y lo reparte) y la app (que lo usa o, sin servidor, lo baja ella).
///
/// Se usa la tabla 24077 del INE («Índice general nacional. Series desde enero de 1961»), que el INE mantiene enlazada
/// entre cambios de base (la de base 2021 se cortó en diciembre de 2025; esta sigue). Si un día cambia, se busca en la
/// respuesta la serie cuyo nombre dice «Índice general» e «Índice», no un código fijo.
const ineInflationUrl = 'https://servicios.ine.es/wstempus/js/ES/DATOS_TABLA/24077?date=20000101:21001231';

/// Lo más que se acepta de la respuesta del INE (unos 25 kB hoy).
const ineMaxBytes = 2 * 1024 * 1024;

/// Una serie mensual del índice: «aaaa-mm» → índice. Ordenada de más vieja a más nueva.
class InflationSeries {
  final List<(String, double)> points;

  /// Cuándo se bajó (null en la que viene con la app) y de dónde: `bundled` | `server` | `device`.
  final DateTime? fetchedAt;
  final String source;

  InflationSeries(List<(String, double)> points, {this.fetchedAt, this.source = 'bundled'})
      : points = (([...points]..sort((a, b) => a.$1.compareTo(b.$1))));

  static String ym(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}';
  static DateTime parseYm(String s) => DateTime(int.parse(s.substring(0, 4)), int.parse(s.substring(5, 7)), 1);

  /// Mes [n] meses antes (o después, con n negativo) de [ymKey].
  static String shift(String ymKey, int n) {
    final d = parseYm(ymKey);
    return ym(DateTime(d.year, d.month - n, 1));
  }

  String? get latest => points.isEmpty ? null : points.last.$1;
  String? get first => points.isEmpty ? null : points.first.$1;
  bool get isEmpty => points.isEmpty;

  late final Map<String, double> _byMonth = {for (final p in points) p.$1: p.$2};
  double? index(String ymKey) => _byMonth[ymKey];

  /// Variación anual (en %) del mes [ymKey]: el índice frente al del mismo mes del año anterior.
  double? annualRate(String ymKey) {
    final a = index(ymKey), b = index(shift(ymKey, 12));
    return a == null || b == null || b <= 0 ? null : (a / b - 1) * 100;
  }

  /// Las variaciones anuales de los últimos [n] meses con dato, de más vieja a más nueva.
  List<(String, double)> lastAnnualRates(int n) {
    final out = <(String, double)>[];
    for (var i = points.length - 1; i >= 0 && out.length < n; i--) {
      final r = annualRate(points[i].$1);
      if (r != null) out.add((points[i].$1, r));
    }
    return out.reversed.toList();
  }

  /// Inflación anual media (en %) de los últimos [months] meses: lo que sube el índice en ese tiempo, pasado a un año.
  /// Null si no hay datos bastantes.
  double? averageAnnual(int months) {
    final l = latest;
    if (l == null) return null;
    final a = index(l), b = index(shift(l, months));
    if (a == null || b == null || b <= 0) return null;
    return (math.pow(a / b, 12 / months) - 1) * 100;
  }

  /// El índice de [ymKey]. Antes del primer dato, null; después del último, el último crecido con la inflación
  /// futura estimada [futurePct]; un mes que falte en medio, el del mes anterior con dato.
  double? indexAt(String ymKey, double futurePct) {
    if (points.isEmpty || ymKey.compareTo(points.first.$1) < 0) return null;
    final l = points.last;
    if (ymKey.compareTo(l.$1) > 0) {
      final months = _monthsBetween(l.$1, ymKey);
      return l.$2 * math.pow(1 + futurePct / 100, months / 12);
    }
    for (var k = ymKey; k.compareTo(points.first.$1) >= 0; k = shift(k, 1)) {
      final v = index(k);
      if (v != null) return v;
    }
    return null;
  }

  static int _monthsBetween(String a, String b) {
    final x = parseYm(a), y = parseYm(b);
    return (y.year - x.year) * 12 + y.month - x.month;
  }

  /// ¿Toca pedir datos nuevos? El INE publica cada mes hacia mediados del siguiente (el índice definitivo, unas dos
  /// semanas después del avance). Se pide si falta el mes que ya debería estar y no se ha pedido en el último día, o
  /// si hace más de un mes de la última vez. Así son unas pocas peticiones al mes como mucho.
  bool due(DateTime now) {
    final at = fetchedAt;
    if (at == null) return true;
    final age = now.difference(at);
    if (age >= const Duration(days: 31)) return true;
    if (age < const Duration(days: 1)) return false;
    final expected = ym(DateTime(now.year, now.month - (now.day >= 20 ? 1 : 2), 1));
    final l = latest;
    return l == null || l.compareTo(expected) < 0;
  }

  Map<String, Object?> toJson() => {
        'source': source,
        if (fetchedAt != null) 'fetchedAt': fetchedAt!.millisecondsSinceEpoch,
        'points': [for (final p in points) [p.$1, p.$2]],
      };

  /// Lee el JSON de [toJson] (lo guardado o lo que da el servidor). Null si no cuadra.
  static InflationSeries? fromJson(Object? j, {String? source}) {
    if (j is! Map) return null;
    final raw = j['points'];
    if (raw is! List || raw.length > 5000) return null;
    final pts = <(String, double)>[];
    for (final p in raw) {
      if (p is! List || p.length != 2) return null;
      final k = p[0], v = p[1];
      if (k is! String || !_ymOk(k) || v is! num || !v.isFinite || v <= 0 || v > 1e6) return null;
      pts.add((k, v.toDouble()));
    }
    final at = j['fetchedAt'];
    return InflationSeries(pts,
        fetchedAt: at is int ? DateTime.fromMillisecondsSinceEpoch(at) : null, source: source ?? (j['source'] as String? ?? 'bundled'));
  }

  static bool _ymOk(String k) {
    final m = RegExp(r'^(\d{4})-(\d{2})$').firstMatch(k);
    if (m == null) return false;
    final y = int.parse(m.group(1)!), mo = int.parse(m.group(2)!);
    return y >= 1950 && y <= 2200 && mo >= 1 && mo <= 12;
  }

  /// Lee la respuesta de la API del INE (lista de series con `Nombre` y `Data`). Null si no trae la serie o no cuadra.
  static InflationSeries? parseIne(Object? json, {required DateTime fetchedAt, required String source}) {
    if (json is! List) return null;
    for (final s in json) {
      if (s is! Map) continue;
      final name = (s['Nombre'] as String? ?? '').toLowerCase();
      if (!name.contains('índice general') || name.contains('variación')) continue;
      final data = s['Data'];
      if (data is! List || data.isEmpty || data.length > 5000) return null;
      final pts = <(String, double)>[];
      for (final d in data) {
        if (d is! Map) continue;
        final y = d['Anyo'], p = d['FK_Periodo'] ?? _periodo(d['T3_Periodo']), v = d['Valor'];
        if (y is! int || p is! int || v is! num || !v.isFinite || v <= 0 || v > 1e6) continue;
        final k = '${y.toString().padLeft(4, '0')}-${p.toString().padLeft(2, '0')}';
        if (_ymOk(k)) pts.add((k, v.toDouble()));
      }
      if (pts.length < 13) return null; // sin un año entero no hay ni una variación anual
      return InflationSeries(pts, fetchedAt: fetchedAt, source: source);
    }
    return null;
  }

  static int? _periodo(Object? t) => t is String && t.startsWith('M') ? int.tryParse(t.substring(1)) : null;
}

/// Cómo se estima la inflación futura: media de los últimos 12 meses, de los últimos 5 años o un valor fijo.
enum FutureInflation { last12, last60, fixed }

/// La inflación anual futura estimada (en %). Sin datos, [fallback].
double futureInflationPct(InflationSeries? s, FutureInflation mode, {double fixedPct = 2, double fallback = 2}) => switch (mode) {
      FutureInflation.fixed => fixedPct,
      FutureInflation.last12 => s?.averageAnnual(12) ?? fallback,
      FutureInflation.last60 => s?.averageAnnual(60) ?? fallback,
    };
