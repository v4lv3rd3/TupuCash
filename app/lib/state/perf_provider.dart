import 'dart:async';
import 'dart:convert';
import 'dart:ui' show FrameTiming, PlatformDispatcher;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/debug_log.dart';
import '../core/perf.dart';
import '../data/updates.dart' show appVersion;
import '../platform/perf_probe.dart';
import '../sync/sync_api.dart';
import 'sync_provider.dart';

/// Lo que dura el arranque (desde `main` hasta el primer fotograma pintado y, en el navegador, desde que se empezó a
/// cargar la página). Se mide siempre (cuesta nada) y se apunta solo si se está midiendo.
abstract final class PerfStartup {
  static double? fromMain, fromLoad;
}

/// Estado de «Medir el rendimiento»: hasta cuándo, cuántos resúmenes esperan a enviarse y cuántos se han enviado.
typedef PerfStatus = ({DateTime? until, int pending, int sent});

/// Medir el rendimiento en este dispositivo: se activa desde el registro de depuración, dura [Perf.duration] y se apaga
/// solo. Cada [Perf.reportEvery] (y al pasar a segundo plano) cierra un resumen, lo apunta en el registro de depuración
/// y lo envía al servidor (si no hay conexión, espera; como mucho [maxPending]).
class PerfController extends Notifier<PerfStatus> {
  static const maxPending = 60;
  static const memoryEvery = Duration(seconds: 30);

  final List<Map<String, Object?>> _pending = [];
  Timer? _report, _memory;
  AppLifecycleListener? _life;
  bool _hooked = false, _loaded = false, _sending = false;

  @override
  PerfStatus build() {
    ref.onDispose(_unhook);
    unawaited(_load());
    return (until: null, pending: 0, sent: 0);
  }

  Future<void> _load() async {
    final raw = await perfStoreRead();
    Map<String, Object?> saved = const {};
    try {
      if (raw != null) saved = (jsonDecode(raw) as Map).cast<String, Object?>();
    } catch (_) {}
    final until = saved['until'] is int ? DateTime.fromMillisecondsSinceEpoch(saved['until'] as int) : null;
    for (final r in (saved['pending'] as List?) ?? const []) {
      if (r is Map) _pending.add(r.cast<String, Object?>());
    }
    _loaded = true;
    if (!ref.mounted) return;
    if (until != null && DateTime.now().isBefore(until)) {
      Perf.setUntil(until);
      _hook();
      _startupMeasures();
    }
    state = (until: Perf.until, pending: _pending.length, sent: (saved['sent'] as int?) ?? 0);
    // Lo que quedó sin enviar (también de una medición ya acabada).
    if (_pending.isNotEmpty) unawaited(send());
  }

  /// Empezar a medir (24 h desde ahora).
  Future<void> start() async {
    Perf.setUntil(DateTime.now().add(Perf.duration));
    DebugLog.add('perf', 'empieza la medición del rendimiento (hasta ${Perf.until!.toIso8601String().substring(0, 16)})');
    _hook();
    _startupMeasures();
    _sample();
    state = (until: Perf.until, pending: _pending.length, sent: 0);
    await _save();
  }

  /// Parar: se cierra y envía lo medido hasta ahora.
  Future<void> stop() async {
    await flush();
    Perf.setUntil(null);
    _unhook();
    DebugLog.add('perf', 'termina la medición del rendimiento');
    state = (until: null, pending: _pending.length, sent: state.sent);
    await _save();
  }

  /// Cierra el resumen de lo medido y lo envía.
  Future<void> flush() async {
    if (Perf.active) _sample();
    if (!Perf.hasData) return;
    final report = Perf.takeReport(_context(), memoryKind: memoryKind, storageBytes: await storageUsed());
    DebugLog.add('perf', Perf.line(report));
    _pending.add(report);
    if (_pending.length > maxPending) _pending.removeRange(0, _pending.length - maxPending);
    state = (until: Perf.until, pending: _pending.length, sent: state.sent);
    await _save();
    await send();
  }

  /// Envía al servidor los resúmenes pendientes (si hay conexión). Un servidor antiguo no lo admite: se descartan.
  Future<void> send() async {
    final session = ref.read(syncProvider).session;
    if (session == null || _pending.isEmpty || _sending) return;
    _sending = true;
    try {
      final (:api, url: _) = await session.reachableApi();
      while (_pending.isNotEmpty && ref.mounted) {
        // De 20 en 20 (el servidor admite hasta 60 por envío y un tope de tamaño).
        final batch = _pending.take(20).toList();
        try {
          await api.call('POST', '/api/perf', {'app': appVersion, 'platform': '${perfDeviceContext()['os']}', 'reports': batch});
        } on SyncError catch (e) {
          // 404: el servidor aún no sabe guardarlas (versión anterior). No se reintenta para siempre.
          if (e.status == 404) {
            _pending.clear();
            state = (until: Perf.until, pending: 0, sent: state.sent);
            await _save();
          }
          return;
        }
        _pending.removeRange(0, batch.length);
        state = (until: Perf.until, pending: _pending.length, sent: state.sent + batch.length);
        await _save();
      }
    } catch (_) {
      // Sin conexión: se queda para la próxima.
    } finally {
      _sending = false;
    }
  }

  Map<String, Object?> _context() {
    final view = PlatformDispatcher.instance.views.firstOrNull;
    return {
      'app': appVersion,
      ...perfDeviceContext(),
      if (view != null) ...{
        'screen': '${(view.physicalSize.width / view.devicePixelRatio).round()}×${(view.physicalSize.height / view.devicePixelRatio).round()}',
        'dpr': view.devicePixelRatio,
      },
      'textScale': PlatformDispatcher.instance.textScaleFactor,
    };
  }

  void _startupMeasures() {
    if (PerfStartup.fromMain != null) Perf.time('arranque', PerfStartup.fromMain!);
    if (PerfStartup.fromLoad != null) Perf.time('arranque desde la carga', PerfStartup.fromLoad!);
    PerfStartup.fromMain = PerfStartup.fromLoad = null;
    if (takeRelaunchedAfterBackground()) {
      // En iPhone suele ser que el sistema la cerró (memoria); también cuenta si se cerró a mano.
      Perf.count('reinicios tras segundo plano');
      Perf.event('la app se abrió de cero tras estar en segundo plano (cerrada por el sistema o a mano)');
    }
  }

  void _sample() => Perf.memory(memoryNow());

  void _hook() {
    if (_hooked) return;
    _hooked = true;
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
    _memory = Timer.periodic(memoryEvery, (_) {
      if (!Perf.active) return unawaited(_expired());
      _sample();
    });
    _report = Timer.periodic(Perf.reportEvery, (_) => unawaited(Perf.active ? flush() : _expired()));
    _life = AppLifecycleListener(
      onHide: () {
        markHidden(true);
        unawaited(flush());
      },
      onShow: () => markHidden(false),
    );
  }

  void _unhook() {
    if (!_hooked) return;
    _hooked = false;
    SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    _memory?.cancel();
    _report?.cancel();
    _life?.dispose();
    _life = null;
    markHidden(false);
  }

  /// Pasadas las 24 h: el último resumen y se apaga sola.
  Future<void> _expired() async {
    if (state.until == null) return;
    await flush(); // lo último medido (ya no se mide más: la hora ha pasado)
    _unhook();
    DebugLog.add('perf', 'la medición del rendimiento ha terminado (24 h)');
    state = (until: null, pending: _pending.length, sent: state.sent);
    await _save();
    await send();
  }

  void _onTimings(List<FrameTiming> timings) {
    for (final t in timings) {
      Perf.frame(t.buildDuration.inMicroseconds, t.rasterDuration.inMicroseconds, t.totalSpan.inMicroseconds);
    }
  }

  Future<void> _save() async {
    if (!_loaded) return;
    await perfStoreWrite(Perf.until == null && _pending.isEmpty && state.sent == 0
        ? null
        : jsonEncode({'until': Perf.until?.millisecondsSinceEpoch, 'pending': _pending, 'sent': state.sent}));
  }
}

final perfProvider = NotifierProvider<PerfController, PerfStatus>(PerfController.new);
