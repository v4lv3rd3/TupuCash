import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

const _key = 'tupucash.perf', _hiddenKey = 'tupucash.perf.hidden';

Future<String?> perfStoreRead() async {
  try {
    return web.window.localStorage.getItem(_key);
  } catch (_) {
    return null;
  }
}

Future<void> perfStoreWrite(String? value) async {
  try {
    value == null ? web.window.localStorage.removeItem(_key) : web.window.localStorage.setItem(_key, value);
  } catch (_) {}
}

/// Memoria de JavaScript usada (solo Chrome y derivados tienen `performance.memory`; Safari y Firefox no la dan).
int? memoryNow() {
  try {
    final m = web.window.performance.getProperty<JSObject?>('memory'.toJS);
    final used = m?.getProperty<JSNumber?>('usedJSHeapSize'.toJS);
    return used?.toDartInt;
  } catch (_) {
    return null;
  }
}

String? get memoryKind => memoryNow() == null ? null : 'jsHeap';

/// Lo que ocupa la web en el navegador (la base, la caché de la app…), en bytes. Safari también lo da.
Future<int?> storageUsed() async {
  try {
    final e = await web.window.navigator.storage.estimate().toDart;
    return e.usage;
  } catch (_) {
    return null;
  }
}

/// Milisegundos desde que se empezó a cargar la página (incluye bajar y arrancar la app).
double? msSinceLoad() {
  try {
    return web.window.performance.now();
  } catch (_) {
    return null;
  }
}

Map<String, Object?> perfDeviceContext() {
  final nav = web.window.navigator;
  String? navType;
  try {
    final entries = web.window.performance.getEntriesByType('navigation').toDart;
    if (entries.isNotEmpty) navType = (entries.first as web.PerformanceNavigationTiming).type;
  } catch (_) {}
  bool standalone = false;
  try {
    standalone = web.window.matchMedia('(display-mode: standalone)').matches ||
        (nav.getProperty<JSBoolean?>('standalone'.toJS)?.toDart ?? false);
  } catch (_) {}
  return {
    'os': 'web',
    'userAgent': nav.userAgent,
    'pwa': standalone,
    'cores': nav.hardwareConcurrency,
    'deviceMemoryGb': nav.getProperty<JSNumber?>('deviceMemory'.toJS)?.toDartDouble,
    'navigation': navType,
    'renderer': const bool.fromEnvironment('dart.tool.dart2wasm') ? 'skwasm (wasm)' : 'canvaskit (js)',
  };
}

/// Al abrir: si la última vez la app pasó a segundo plano y no volvió (el sistema la cerró, p. ej. por memoria en
/// iPhone), es un reinicio. Se borra la marca.
bool takeRelaunchedAfterBackground() {
  try {
    final t = web.window.localStorage.getItem(_hiddenKey);
    web.window.localStorage.removeItem(_hiddenKey);
    return t != null;
  } catch (_) {
    return false;
  }
}

/// Se apunta al ir a segundo plano y se quita al volver.
void markHidden(bool hidden) {
  try {
    hidden
        ? web.window.localStorage.setItem(_hiddenKey, '${DateTime.now().millisecondsSinceEpoch}')
        : web.window.localStorage.removeItem(_hiddenKey);
  } catch (_) {}
}
