/// Lo que mide «Medir el rendimiento» y depende de la plataforma: memoria, espacio usado, el dispositivo y dónde se
/// guarda el estado de la medición (fuera de la base: es de este dispositivo y no se sincroniza).
library;

export 'perf_probe_io.dart' if (dart.library.js_interop) 'perf_probe_web.dart';
