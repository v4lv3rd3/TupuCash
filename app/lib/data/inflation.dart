import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tupucash_core/tupucash_core.dart';

import '../core/debug_log.dart';
import '../state/providers.dart';
import '../state/sync_provider.dart';
import 'inflation_bundled.dart';
import 'net.dart';
import '../sync/sync_api.dart' show SyncError;

/// De dónde salen los datos de inflación (SPEC §11.5): de tu servidor (que los pide al INE), del INE directamente
/// desde este dispositivo, o ninguno.
enum InflationSource { server, device, off }

/// Ajustes de este dispositivo (no se sincronizan: cada uno decide si su móvil habla con el INE).
const _kSource = 'inflation.source', _kFuture = 'inflation.future', _kFixed = 'inflation.fixed', _kData = 'inflation.data',
    _kAsked = 'inflation.asked';

class InflationState {
  /// La serie que hay (la que viene con la app hasta que llega una nueva).
  final InflationSeries series;

  /// Lo elegido (null = automático: tu servidor si estás conectado; si no, este dispositivo).
  final InflationSource? chosen;
  final bool connected;
  final FutureInflation future;
  final double fixedPct;
  final bool loading;
  final String? error;

  /// El servidor no da la inflación (es de antes de la 0.9.16).
  final bool serverOld;

  const InflationState({
    required this.series,
    this.chosen,
    this.connected = false,
    this.future = FutureInflation.last12,
    this.fixedPct = 2,
    this.loading = false,
    this.error,
    this.serverOld = false,
  });

  /// La fuente que se usa de verdad. En el navegador no hay «este dispositivo» (la web solo habla con su servidor).
  InflationSource get source {
    final c = chosen;
    if (c == InflationSource.off) return InflationSource.off;
    if (c == InflationSource.server || (c == null && connected)) return connected ? InflationSource.server : InflationSource.off;
    return kIsWeb ? InflationSource.off : InflationSource.device;
  }

  bool get enabled => source != InflationSource.off;

  /// Inflación anual futura estimada (en %), según lo elegido.
  double get futurePct => futureInflationPct(series, future, fixedPct: fixedPct);

  InflationState copyWith({
    InflationSeries? series,
    InflationSource? Function()? chosen,
    bool? connected,
    FutureInflation? future,
    double? fixedPct,
    bool? loading,
    String? Function()? error,
    bool? serverOld,
  }) =>
      InflationState(
        series: series ?? this.series,
        chosen: chosen == null ? this.chosen : chosen(),
        connected: connected ?? this.connected,
        future: future ?? this.future,
        fixedPct: fixedPct ?? this.fixedPct,
        loading: loading ?? this.loading,
        error: error == null ? this.error : error(),
        serverOld: serverOld ?? this.serverOld,
      );
}

/// Pide la serie al INE desde este dispositivo (nunca en el navegador). Solo la serie pública: no se manda nada tuyo.
Future<InflationSeries?> fetchInflationFromIne({Duration timeout = const Duration(seconds: 25)}) async {
  if (kIsWeb) return null;
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    final req = await client.getUrl(Uri.parse(ineInflationUrl)).timeout(timeout);
    req.headers.set(HttpHeaders.acceptHeader, 'application/json');
    req.headers.set(HttpHeaders.userAgentHeader, 'TupuCash');
    final res = await req.close().timeout(timeout);
    if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
    final text = await readCapped(res, max: ineMaxBytes).timeout(timeout);
    return InflationSeries.parseIne(jsonDecode(text), fetchedAt: DateTime.now(), source: 'device');
  } finally {
    client.close(force: true);
  }
}

/// La inflación de tu servidor. Uno de antes de la 0.9.16 no la da (404): con [fallback] («Automático» en el móvil)
/// la pide este dispositivo ([device]); si no, falla con `server_old`. [serverOld] dice si el servidor es de antes.
Future<({InflationSeries? series, bool serverOld})> inflationFromServer(Future<Map<String, dynamic>> Function() call,
    {required Future<InflationSeries?> Function() device, required bool fallback}) async {
  try {
    final r = await call();
    return (series: InflationSeries.fromJson(r['series'], source: 'server'), serverOld: false);
  } on SyncError catch (e) {
    if (e.status != 404) rethrow;
    if (!fallback) throw StateError('server_old');
    return (series: await device(), serverOld: true);
  }
}

class InflationNotifier extends Notifier<InflationState> {
  Future<void>? _loading;
  DateTime? _askedAt;
  Timer? _startTimer;

  @override
  InflationState build() {
    final connected = ref.watch(syncProvider.select((s) => s.connected));
    // Tras cada sincronización, la inflación de tu servidor si toca (como mucho unas pocas veces al mes). Se escucha
    // desde aquí, no al revés: la sincronización no depende de la inflación (si no, Riverpod ve un círculo).
    ref.listen(syncProvider.select((s) => s.lastSync), (prev, next) {
      if (next != null && next != prev) unawaited(refresh());
    });
    _loading ??= Future.microtask(_load);
    ref.onDispose(() => _startTimer?.cancel());
    final prev = stateOrNull;
    return (prev ?? InflationState(series: InflationSeries(bundledInflation))).copyWith(connected: connected);
  }

  Future<void> _load() async {
    final p = await ref.read(repositoryProvider).readPrefs();
    InflationSeries? saved;
    try {
      final raw = p[_kData];
      if (raw != null) saved = InflationSeries.fromJson(jsonDecode(raw));
    } catch (_) {}
    final chosen = InflationSource.values.where((v) => v.name == p[_kSource]).firstOrNull;
    final future = FutureInflation.values.where((v) => v.name == p[_kFuture]).firstOrNull ?? FutureInflation.last12;
    final fixed = double.tryParse(p[_kFixed] ?? '') ?? 2;
    final asked = int.tryParse(p[_kAsked] ?? '');
    _askedAt = asked == null ? null : DateTime.fromMillisecondsSinceEpoch(asked);
    // Lo guardado solo si es más nuevo que lo que viene con la app.
    final useSaved = saved != null && !saved.isEmpty && (saved.latest ?? '').compareTo(state.series.latest ?? '') >= 0;
    state = state.copyWith(series: useSaved ? saved : null, chosen: () => chosen, future: future, fixedPct: fixed.clamp(-50, 100).toDouble());
    // Sin servidor, este dispositivo. Se espera un poco: al arrancar, la sesión del servidor aún se está cargando, y con
    // servidor (o en «Automático» conectado) lo trae la sincronización.
    _startTimer?.cancel();
    _startTimer = Timer(const Duration(seconds: 8), () {
      if (state.source == InflationSource.device) unawaited(_refresh(force: false));
    });
  }

  Future<void> setSource(InflationSource? v) async {
    state = state.copyWith(chosen: () => v, error: () => null, serverOld: false);
    final repo = ref.read(repositoryProvider);
    v == null ? await repo.deletePref(_kSource) : await repo.setPref(_kSource, v.name);
    if (state.enabled) unawaited(refresh(force: true));
  }

  Future<void> setFuture(FutureInflation v, {double? fixedPct}) async {
    state = state.copyWith(future: v, fixedPct: fixedPct?.clamp(-50, 100).toDouble());
    final repo = ref.read(repositoryProvider);
    await repo.setPref(_kFuture, v.name);
    if (fixedPct != null) await repo.setPref(_kFixed, state.fixedPct.toString());
  }

  /// Datos nuevos si toca ([force]: aunque no toque, desde «Actualizar ahora»). Antes se leen los ajustes (si está
  /// desactivada no se pide nada) y, sin [force], se pide como mucho una vez cada 12 horas, salga bien o mal (aunque
  /// el servidor devuelva una serie vieja).
  Future<void> refresh({bool force = false}) async {
    await (_loading ??= Future.microtask(_load));
    return _refresh(force: force);
  }

  Future<void> _refresh({required bool force}) async {
    final src = state.source;
    if (src == InflationSource.off || state.loading) return;
    final now = DateTime.now();
    if (!force && (!state.series.due(now) || (_askedAt != null && now.difference(_askedAt!) < const Duration(hours: 12)))) return;
    _askedAt = now;
    unawaited(ref.read(repositoryProvider).setPref(_kAsked, '${now.millisecondsSinceEpoch}'));
    state = state.copyWith(loading: true);
    try {
      InflationSeries? got;
      if (src == InflationSource.server) {
        final session = ref.read(syncProvider).session;
        if (session == null) throw StateError('no_server');
        final (:api, url: _) = await session.reachableApi();
        final r = await inflationFromServer(() => api.call('GET', '/api/inflation'),
            device: fetchInflationFromIne, fallback: state.chosen == null && !kIsWeb);
        state = state.copyWith(serverOld: r.serverOld);
        got = r.series;
      } else {
        got = await fetchInflationFromIne();
        state = state.copyWith(serverOld: false);
      }
      if (got == null || got.isEmpty) throw StateError('format');
      state = state.copyWith(series: got, loading: false, error: () => null);
      await ref.read(repositoryProvider).setPref(_kData, jsonEncode(got.toJson()));
      DebugLog.add('inflation', '${src.name}: hasta ${got.latest}');
    } catch (e) {
      if (e is StateError && e.message == 'server_old') state = state.copyWith(serverOld: true);
      DebugLog.add('inflation', '${src.name}: sin datos nuevos ($e)');
      state = state.copyWith(loading: false, error: () => '$e');
    }
  }
}

final inflationProvider = NotifierProvider<InflationNotifier, InflationState>(InflationNotifier.new);
