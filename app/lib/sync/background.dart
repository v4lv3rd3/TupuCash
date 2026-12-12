import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:workmanager/workmanager.dart';

import '../core/debug_log.dart';
import '../data/db.dart';
import 'sync_api.dart';
import 'sync_db.dart';
import '../platform/session_store_io.dart';
import 'e2e_keyring.dart';
import 'sync_engine.dart';
import '../platform/info.dart';

/// Sincronizar con la app cerrada (Android, WorkManager). Desactivado por defecto.
enum BgSync {
  off(null),
  pending(null),
  every15(Duration(minutes: 15)),
  every60(Duration(hours: 1)),
  every360(Duration(hours: 6));

  final Duration? every;
  const BgSync(this.every);

  static BgSync parse(String? s) => BgSync.values.where((v) => v.name == s).firstOrNull ?? BgSync.off;
}

/// Preferencia (del dispositivo: no se sincroniza).
const bgSyncPref = 'bgSync';

const _task = 'tupucash-sync';
const _uniquePending = 'tupucash-sync-pending', _uniquePeriodic = 'tupucash-sync-periodic';

/// Punto de entrada de WorkManager (otro isolate, a veces con la app cerrada del todo).
@pragma('vm:entry-point')
void syncCallbackDispatcher() {
  Workmanager().executeTask((task, input) => runBackgroundSync());
}

/// Marca «la app está abierta»: mientras exista (y sea reciente) la tarea de fondo no hace nada, porque ya sincroniza la
/// propia app. Se renueva al volver a la app y en cada sincronización, y se borra al salir.
Future<File> _activeMarker() async => File('${(await getApplicationSupportDirectory()).path}/app_active');

Future<void> markAppActive(bool active) async {
  if (!isAndroid) return; // solo hace falta donde hay sincronización en segundo plano
  try {
    final f = await _activeMarker();
    if (active) {
      await f.writeAsString('${DateTime.now().millisecondsSinceEpoch}');
    } else if (await f.exists()) {
      await f.delete();
    }
  } catch (_) {}
}

/// Una vuelta de sincronización desde segundo plano. `false` pide a Android que lo reintente más tarde (sin red, servidor
/// apagado o fuera de casa).
Future<bool> runBackgroundSync() async {
  final dir = await getApplicationSupportDirectory();
  await DebugLog.init(dir);
  try {
    return await _backgroundSync(dir);
  } finally {
    // Android cierra este entorno en cuanto termina la tarea: lo apuntado tiene que estar ya en el fichero.
    await DebugLog.flush();
  }
}

Future<bool> _backgroundSync(Directory dir) async {
  // En qué paso iba, para el registro si algo falla.
  var stage = 'marca';
  try {
    final marker = await _activeMarker();
    if (await marker.exists()) {
      final t = int.tryParse(await marker.readAsString()) ?? 0;
      if (DateTime.now().millisecondsSinceEpoch - t < const Duration(minutes: 10).inMilliseconds) {
        DebugLog.add('fondo', 'nada que hacer: la app está abierta y sincroniza ella');
        return true;
      }
    }
    stage = 'sesión';
    final session = await SyncSession.load(File('${dir.path}/sync_session.json'));
    if (session == null) return true;
    stage = 'abrir base';
    final db = AppDatabase();
    try {
      final sdb = SyncDb(db);
      if (!await sdb.installed()) return true;
      stage = 'leer ajustes';
      final prefs = {for (final p in await db.select(db.prefs).get()) p.key: p.value};
      final practice = prefs['practiceJar'];
      final sw = Stopwatch()..start();
      stage = 'conectar';
      final (:api, url: _) = await session.reachableApi();
      // Las claves de las huchas cifradas (las mismas que usa la app).
      stage = 'claves';
      await api.negotiate();
      final keys = E2eKeyring(FileSessionStore(() async => File('${dir.path}/e2e_keys.json')));
      await keys.load();
      await keys.refresh(api, session.userId);
      stage = 'sincronizar';
      final rep = await SyncEngine(sdb, api,
              userId: session.userId,
              node: session.node,
              practiceJar: practice == null || practice.isEmpty ? null : practice,
              keys: keys)
          .run();
      DebugLog.add('fondo', 'd=${session.node} bajadas ${rep.pulled} · subidas ${rep.pushed} · rechazadas ${rep.rejected} · '
          'pendientes ${await sdb.pendingCount()} · ${sw.elapsedMilliseconds} ms');
      return true;
    } on SyncError catch (e) {
      DebugLog.add('fondo', 'd=${session.node} error ${e.code}${e.status > 0 ? ' (HTTP ${e.status})' : ''}');
      return e.code != 'offline' && e.code != 'internal';
    } finally {
      await db.close();
    }
  } catch (e, st) {
    DebugLog.error('fondo', e, st, stage);
    return false;
  }
}

/// Programa (o quita) el trabajo de fondo según el modo. [hasPending]: hay cambios sin subir (modo [BgSync.pending]).
Future<void> scheduleBackgroundSync(BgSync mode, {bool hasPending = false}) async {
  if (!isAndroid) return;
  final wm = Workmanager();
  final net = Constraints(networkType: NetworkType.connected);
  if (mode == BgSync.off) {
    await wm.cancelByUniqueName(_uniquePending);
    await wm.cancelByUniqueName(_uniquePeriodic);
    return;
  }
  if (mode.every != null) {
    await wm.cancelByUniqueName(_uniquePending);
    await wm.registerPeriodicTask(_uniquePeriodic, _task,
        frequency: mode.every, constraints: net, existingWorkPolicy: ExistingPeriodicWorkPolicy.update, backoffPolicy: BackoffPolicy.exponential);
    return;
  }
  await wm.cancelByUniqueName(_uniquePeriodic);
  if (hasPending) {
    await wm.registerOneOffTask(_uniquePending, _task,
        constraints: net, existingWorkPolicy: ExistingWorkPolicy.replace, backoffPolicy: BackoffPolicy.exponential,
        backoffPolicyDelay: const Duration(minutes: 1));
  } else {
    await wm.cancelByUniqueName(_uniquePending);
  }
}
