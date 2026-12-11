import 'dart:math' as math;

/// Métricas de rendimiento (Ajustes → Ayuda → Registro de depuración → «Medir el rendimiento»): tiempos, fotogramas y
/// memoria de este dispositivo durante un rato (24 h), en resúmenes que se envían al servidor para verlos en el panel.
///
/// Como el registro de depuración, **anónimo**: solo números y nombres de pantallas, tablas y tareas. Nunca importes,
/// notas, nombres de cuentas, la dirección del servidor ni el usuario.
///
/// Mientras no está activo, cada medida es un `if` que no hace nada (las pantallas y la base la llaman siempre).
abstract final class Perf {
  /// Cuánto dura una medición y cada cuánto se cierra un resumen.
  static const duration = Duration(hours: 24);
  static const reportEvery = Duration(minutes: 5);

  /// Medidas guardadas por clave (las demás se muestrean) y avisos de cosas lentas por resumen.
  static const keepSamples = 400, maxEvents = 100, maxMemorySamples = 60;

  /// Lo que se considera lento: un fotograma (algo más de lo que dura uno a 60 Hz), una consulta o una pantalla.
  static const slowFrameUs = 17000, verySlowFrameUs = 34000, slowDbMs = 50, slowScreenMs = 300;

  static DateTime? _until;
  static DateTime _from = DateTime.now();
  static final _timings = <String, _Stat>{};
  static final _frameBuild = _Stat(), _frameRaster = _Stat(), _frameTotal = _Stat();
  static int _frames = 0, _slowFrames = 0, _verySlowFrames = 0;
  static final _events = <String>[];
  static final _memory = <List<int>>[];
  static final _counters = <String, int>{};

  /// Midiendo ahora (y hasta cuándo).
  static bool get active => _until != null && DateTime.now().isBefore(_until!);
  static DateTime? get until => active ? _until : null;

  /// Empezar (o seguir, al abrir la app) hasta [until]; null para parar. Al empezar se descarta lo que hubiera.
  static void setUntil(DateTime? until) {
    final starting = !active && until != null;
    _until = until;
    if (starting) _reset();
  }

  /// Una duración en milisegundos ([key]: `pantalla:Saldo`, `sync`, `db:select`…).
  static void time(String key, num ms) {
    if (!active) return;
    _timings.putIfAbsent(key, _Stat.new).add(ms.toDouble());
  }

  /// Cuenta algo (reinicios, envíos…).
  static void count(String key, [int n = 1]) {
    if (!active) return;
    _counters[key] = (_counters[key] ?? 0) + n;
  }

  /// Algo lento que conviene ver suelto (con la hora): «db select transactions 230 ms».
  static void event(String text) {
    if (!active || _events.length >= maxEvents) return;
    _events.add('${DateTime.now().toIso8601String().substring(11, 19)} $text');
  }

  /// Un fotograma: lo que tardó en construirse (build), en pintarse (raster) y en total, en microsegundos.
  static void frame(int buildUs, int rasterUs, int totalUs) {
    if (!active) return;
    _frames++;
    if (totalUs > slowFrameUs) _slowFrames++;
    if (totalUs > verySlowFrameUs) _verySlowFrames++;
    _frameBuild.add(buildUs / 1000);
    _frameRaster.add(rasterUs / 1000);
    _frameTotal.add(totalUs / 1000);
  }

  /// Memoria usada ahora (bytes), si el sistema la da.
  static void memory(int? bytes) {
    if (!active || bytes == null || bytes <= 0) return;
    _memory.add([DateTime.now().millisecondsSinceEpoch, bytes]);
    // Sin pasarse: se queda una de cada dos de las viejas.
    if (_memory.length > maxMemorySamples) {
      final kept = [for (var i = 0; i < _memory.length; i++) if (i.isEven || i >= _memory.length - 10) _memory[i]];
      _memory
        ..clear()
        ..addAll(kept);
    }
  }

  /// ¿Hay algo que resumir?
  static bool get hasData => _timings.isNotEmpty || _frames > 0 || _memory.isNotEmpty || _events.isNotEmpty || _counters.isNotEmpty;

  /// Cierra el resumen de lo medido desde el anterior (y empieza otro). [context]: el dispositivo y la app (sin datos
  /// de la persona); [memoryKind]: qué es la memoria (`rss`, `jsHeap`).
  static Map<String, Object?> takeReport(Map<String, Object?> context, {String? memoryKind, int? storageBytes}) {
    final now = DateTime.now();
    final r = <String, Object?>{
      'v': 1,
      'from': _from.millisecondsSinceEpoch,
      'to': now.millisecondsSinceEpoch,
      'context': context,
      'timings': {for (final e in _timings.entries) e.key: e.value.summary()},
      'frames': {
        'n': _frames,
        'slow': _slowFrames,
        'verySlow': _verySlowFrames,
        if (_frames > 0) ...{
          'build': _frameBuild.summary(),
          'raster': _frameRaster.summary(),
          'total': _frameTotal.summary(),
        },
      },
      'memory': {
        'kind': memoryKind,
        if (_memory.isNotEmpty) 'max': _memory.map((m) => m[1]).reduce(math.max),
        if (_memory.isNotEmpty) 'last': _memory.last[1],
        'samples': List.of(_memory),
      },
      'storage': ?storageBytes,
      'counters': Map.of(_counters),
      'events': List.of(_events),
    };
    _reset(keepFrom: now);
    return r;
  }

  /// Una línea para el registro de depuración (para quien no tiene servidor y lo exporta).
  static String line(Map<String, Object?> report) {
    final f = report['frames'] as Map;
    final n = f['n'] as int;
    final mem = (report['memory'] as Map)['max'] as int?;
    final timings = report['timings'] as Map;
    String t(String k) {
      final x = timings[k] as Map?;
      return x == null ? '' : ' · $k ${x['p50']}/${x['max']} ms';
    }

    final slowScreens = [
      for (final e in timings.entries)
        if ((e.key as String).startsWith('pantalla:') && ((e.value as Map)['p90'] as num) >= slowScreenMs) '${(e.key as String).substring(9)} ${(e.value as Map)['p90']}',
    ];
    return 'fotogramas $n${n > 0 ? ' (lentos ${(f['slow'] as int) * 100 ~/ n} %, p90 ${(f['total'] as Map)['p90']} ms)' : ''}'
        '${mem == null ? '' : ' · memoria máx ${mem ~/ (1024 * 1024)} MB'}${t('arranque')}${t('sync')}'
        '${slowScreens.isEmpty ? '' : ' · pantallas lentas (p90 ms): ${slowScreens.take(5).join(', ')}'}';
  }

  static void _reset({DateTime? keepFrom}) {
    _from = keepFrom ?? DateTime.now();
    _timings.clear();
    _frameBuild.clear();
    _frameRaster.clear();
    _frameTotal.clear();
    _frames = _slowFrames = _verySlowFrames = 0;
    _events.clear();
    _memory.clear();
    _counters.clear();
  }

  /// Para las pruebas.
  static void resetForTests() {
    _until = null;
    _reset();
  }
}

/// Medidas de una clave: cuántas, suma, máximo y una muestra (para la mediana y los percentiles).
class _Stat {
  int n = 0;
  double sum = 0, max = 0;
  final List<double> sample = [];
  final _rnd = math.Random(7);

  void add(double v) {
    n++;
    sum += v;
    if (v > max) max = v;
    if (sample.length < Perf.keepSamples) {
      sample.add(v);
    } else {
      // Muestreo al azar: cada medida tiene la misma probabilidad de quedarse.
      final i = _rnd.nextInt(n);
      if (i < Perf.keepSamples) sample[i] = v;
    }
  }

  void clear() {
    n = 0;
    sum = 0;
    max = 0;
    sample.clear();
  }

  num _r(double v) => v >= 100 ? v.round() : (v * 10).round() / 10;

  Map<String, num> summary() {
    final s = List.of(sample)..sort();
    double p(double q) => s.isEmpty ? 0 : s[math.min(s.length - 1, (q * s.length).floor())];
    return {'n': n, 'avg': _r(n == 0 ? 0 : sum / n), 'p50': _r(p(.5)), 'p90': _r(p(.9)), 'p99': _r(p(.99)), 'max': _r(max)};
  }
}
