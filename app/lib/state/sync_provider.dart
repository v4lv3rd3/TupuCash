import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../core/debug_log.dart';
import '../core/perf.dart';
import '../data/backup.dart';
import '../sync/background.dart';
import '../sync/error_report.dart';
export '../sync/error_report.dart' show sendLogsPref, logsSentPref;
import '../sync/sync_api.dart';
import '../sync/sync_db.dart';
import '../platform/session_store.dart';
import '../platform/web_entry.dart';
import '../sync/sync_engine.dart';
import 'providers.dart';
import 'sharing.dart';

/// Estado de la sincronización para la UI.
class SyncStatus {
  final SyncSession? session;
  final bool running;
  final DateTime? lastSync;
  final SyncError? error;
  final int pending;

  /// Progreso de la primera sincronización (filas bajadas/subidas).
  final String? phase;
  final int done;

  /// Sincronizar con la app cerrada (de este dispositivo).
  final BgSync background;

  /// Dirección con la que se habló la última vez (si hay varias).
  final String? activeUrl;
  const SyncStatus(
      {this.session, this.running = false, this.lastSync, this.error, this.pending = 0, this.phase, this.done = 0, this.background = BgSync.off, this.activeUrl});

  bool get connected => session != null;

  SyncStatus copyWith(
          {bool? running,
          DateTime? lastSync,
          SyncError? error,
          bool clearError = false,
          int? pending,
          String? phase,
          int? done,
          BgSync? background,
          SyncSession? session,
          String? activeUrl}) =>
      SyncStatus(
        background: background ?? this.background,
        activeUrl: activeUrl ?? this.activeUrl,
        session: session ?? this.session,
        running: running ?? this.running,
        lastSync: lastSync ?? this.lastSync,
        error: clearError ? null : (error ?? this.error),
        pending: pending ?? this.pending,
        phase: phase,
        done: done ?? 0,
      );
}

/// Cómo empezar a sincronizar un dispositivo que ya tiene datos.
enum FirstSync {
  /// Subir todo lo de aquí (el servidor no tiene nada de este usuario, o se quieren juntar ambos).
  upload,

  /// Quedarse con lo del servidor y quitar lo de este dispositivo (se guarda antes una copia de seguridad).
  replace,
}

/// Dónde se guarda la sesión (fuera de la base de datos). Se puede cambiar en los tests.
SessionStore syncSessionStore = platformSessionStore();

Future<SyncSession?> _loadSession() async {
  try {
    final raw = await syncSessionStore.read();
    return raw == null ? null : SyncSession.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  } catch (_) {
    return null;
  }
}

Future<void> _saveSession(SyncSession s) => syncSessionStore.write(jsonEncode(s.toJson()));

class SyncController extends Notifier<SyncStatus> {
  Timer? _periodic, _debounce;
  StreamSubscription<void>? _changes;
  Future<SyncReport?>? _current;
  bool _again = false;

  @override
  SyncStatus build() {
    ref.onDispose(_stop);
    return const SyncStatus();
  }

  SyncDb get _sdb => SyncDb(ref.read(repositoryProvider).db);

  /// Al arrancar la app: si hay sesión, prepara los triggers y sincroniza; si no, borra restos de una sesión anterior
  /// (p. ej. una base de datos recuperada de otro móvil).
  Future<void> start() async {
    final session = await _loadSession();
    final bg = BgSync.parse((await ref.read(repositoryProvider).readPrefs())[bgSyncPref]);
    if (session == null) {
      DebugLog.add('sync', 'arranque sin sesión');
      if (await _sdb.installed()) await _sdb.uninstall();
      state = SyncStatus(background: bg);
      await scheduleBackgroundSync(BgSync.off).catchError((Object _) {});
      return;
    }
    await markAppActive(true);
    // Cliente web recién entrado: lo de este navegador es lo del servidor (lo que hubiera aquí sin sincronizar, la
    // hucha vacía que se crea al abrir por primera vez, se quita tras la primera bajada).
    DebugLog.add('sync', 'arranque d=${session.node}');
    final fresh = kIsWeb && !await _sdb.installed();
    await _sdb.install();
    if (fresh) await _sdb.setMeta('replaceLocal', '1');
    await _sdb.setMeta('author', session.userId);
    final last = int.tryParse(await _sdb.meta('lastSync') ?? '');
    state = SyncStatus(
        session: session, background: bg, lastSync: last == null ? null : DateTime.fromMillisecondsSinceEpoch(last), pending: await _sdb.pendingCount());
    await scheduleBackgroundSync(bg).catchError((Object _) {});
    _watch();
    syncNow();
  }

  void _watch() {
    _periodic?.cancel();
    _periodic = Timer.periodic(const Duration(minutes: 5), (_) {
      markAppActive(true);
      syncNow();
    });
    _changes?.cancel();
    final db = ref.read(repositoryProvider).db;
    _changes = db.tableUpdates().listen((_) {
      if (state.running) return;
      _debounce?.cancel();
      _debounce = Timer(const Duration(seconds: 4), () async {
        if (await _sdb.pendingCount() > 0) syncNow();
      });
    });
  }

  void _stop() {
    _periodic?.cancel();
    _debounce?.cancel();
    _changes?.cancel();
  }

  /// Vuelta de sincronización (si ya hay una en marcha, se encadena otra al terminar).
  /// Tu rol y los miembros de cada hucha (para solo lectura, autoría y la pantalla de miembros).
  Future<void> refreshAccess([SyncApi? api]) async {
    try {
      final a = api ?? (await state.session!.reachableApi()).api;
      final me = await a.me();
      await ref.read(jarAccessProvider.notifier).update(me['jars'] as List? ?? const []);
      final who = me['user'];
      if (who is Map) {
        ref.read(accountSecurityProvider.notifier).state =
            (twoFactor: who['twoFactor'] == true, isAdmin: who['isAdmin'] == true, skipped: who['twoFactorSkipped'] == true);
      }
      // El enlace al panel: solo a los administradores y si el panel les deja entrar desde aquí (lo decide el servidor).
      final admin = me['adminUrl'];
      final u = admin is String ? Uri.tryParse(admin) : null;
      ref.read(adminPanelUrlProvider.notifier).state = u != null && (u.scheme == 'https' || u.scheme == 'http') && u.host.isNotEmpty ? u.toString() : null;
    } catch (_) {
      ref.read(adminPanelUrlProvider.notifier).state = null;
    }
  }

  /// Errores nuevos del registro al servidor tras sincronizar. Un servidor antiguo, sin esta función, no lo recibe.
  Future<void> _reportErrors(SyncApi api, Map<String, String> prefs, {bool all = false}) async {
    try {
      await sendErrorReport(api, prefs, ref.read(repositoryProvider).setPref, all: all);
    } catch (_) {
      if (all) rethrow;
    }
  }

  /// Enviar ya todo el registro al servidor (desde Ajustes → Ayuda), haya errores o no.
  Future<void> sendLogNow() async {
    final session = state.session;
    if (session == null) throw const SyncError(0, 'not_connected');
    final (:api, url: _) = await session.reachableApi();
    await _reportErrors(api, await ref.read(repositoryProvider).readPrefs(), all: true);
  }

  Future<SyncReport?> syncNow() {
    if (_current != null) {
      _again = true;
      return _current!;
    }
    return _current = _run().whenComplete(() {
      _current = null;
      if (_again) {
        _again = false;
        syncNow();
      }
    });
  }

  Future<SyncReport?> _run() async {
    var session = state.session;
    if (session == null) return null;
    final node = session.node;
    state = state.copyWith(running: true);
    final sw = Stopwatch()..start();
    try {
      final prefs = await ref.read(repositoryProvider).readPrefs();
      final practice = prefs['practiceJar'];
      final (:api, :url) = await session.reachableApi();
      if (session.serverId == null) {
        // Sesiones de antes: se apunta el identificador del servidor (para comprobar las direcciones extra).
        final id = (await api.call('GET', '/api/info'))['serverId'] as String?;
        if (id != null) {
          session = session.withAddresses(session.addresses, serverId: id);
          await _saveSession(session);
          state = state.copyWith(session: session);
        }
      }
      state = state.copyWith(activeUrl: url);
      final engine = SyncEngine(_sdb, api,
          userId: session.userId, node: session.node, practiceJar: practice == null || practice.isEmpty ? null : practice);
      final rep = await engine.run(progress: (phase, done) => state = state.copyWith(running: true, phase: phase, done: done));
      // «Usar lo del servidor»: tras la primera vuelta completa, fuera lo local que el servidor no tiene.
      if (await _sdb.meta('replaceLocal') == '1') {
        await _sdb.dropUnsynced();
        await _sdb.setMeta('replaceLocal', '0');
        _sdb.notifyAll();
        rep.tables.add('jars');
      }
      if (rep.prefsChanged || rep.tables.contains('jars')) await ref.read(settingsProvider.notifier).reloadFromPrefs();
      final pending = await _sdb.pendingCount();
      Perf.time('sync', sw.elapsedMilliseconds);
      Perf.time('sync en el servidor', rep.serverMs);
      if (sw.elapsedMilliseconds >= 3000) Perf.event('sync ${sw.elapsedMilliseconds} ms (bajadas ${rep.pulled}, subidas ${rep.pushed})');
      DebugLog.add('sync', 'd=${session.node} bajadas ${rep.pulled}${_by(rep.pulledBy)} · aplicadas ${rep.applied} · '
          'subidas ${rep.pushed}${_by(rep.pushedBy)}${rep.rejected > 0 ? ' · rechazadas${_by(rep.rejectedBy)}' : ''} · '
          'pendientes $pending · ${sw.elapsedMilliseconds} ms (servidor ${rep.serverMs} ms)');
      if (rep.skipped > 0) {
        DebugLog.error('sync', 'filas ignoradas por mal formadas: ${rep.skipped} (${rep.skippedRows.take(10).join(', ')})', null);
      }
      // Rechazos que no se arreglan solos (tope del servidor, filas que no cuadran): que lleguen al registro de errores.
      final serious = {for (final e in rep.rejectedBy.entries) if (e.key == 'quota' || e.key == 'invalid' || e.key == 'too_large') e.key: e.value};
      if (serious.isNotEmpty) DebugLog.error('sync', 'el servidor rechazó filas: $serious', null);
      if (rep.clockAhead) {
        state = state.copyWith(running: false, lastSync: DateTime.now(), error: const SyncError(0, 'clock_ahead'), pending: pending);
        return rep;
      }
      state = state.copyWith(running: false, lastSync: DateTime.now(), clearError: true, pending: pending);
      unawaited(_reportErrors(api, prefs));
      unawaited(refreshAccess(api));
      if (rep.lostJars.isNotEmpty) {
        DebugLog.add('sync', 'd=${session.node} huchas quitadas de aquí (sin acceso): ${rep.lostJars.length}');
        // Si era la única, se crea una hucha nueva vacía (la app siempre necesita una) y se abre.
        final repo = ref.read(repositoryProvider);
        if ((await repo.watchJars().first).isEmpty) await repo.ensureDefaultJar(prefs['locale'] == 'en' ? 'en' : 'es');
        await ref.read(settingsProvider.notifier).reloadFromPrefs();
      }
      return rep;
    } on SyncError catch (e) {
      DebugLog.add('sync', 'd=$node error ${e.code}${e.status > 0 ? ' (HTTP ${e.status})' : ''} · ${sw.elapsedMilliseconds} ms');
      state = state.copyWith(running: false, error: e, pending: await _sdb.pendingCount());
      return null;
    } catch (e, st) {
      debugPrint('sync: $e\n$st');
      DebugLog.error('sync', e, st, 'd=$node fallo interno');
      state = state.copyWith(running: false, error: SyncError(0, 'internal', '${e.runtimeType}'), pending: await _sdb.pendingCount());
      return null;
    }
  }

  /// Tras iniciar sesión: guarda la sesión, prepara la base de datos y hace la primera sincronización.
  Future<SyncReport?> connect(SyncSession session, FirstSync mode) async {
    final sdb = _sdb;
    await sdb.uninstall(); // restos de otra sesión
    await sdb.install();
    await sdb.setMeta('author', session.userId);
    if (mode == FirstSync.upload) await sdb.enqueueAll();
    if (mode == FirstSync.replace) {
      // Copia de lo que había, por si acaso (en la carpeta de copias automáticas: se puede recuperar desde la app).
      final dir = Directory('${(await getApplicationSupportDirectory()).path}/backups');
      await dir.create(recursive: true);
      await Backup(ref.read(repositoryProvider).db).exportTo(dir);
      await sdb.setMeta('replaceLocal', '1');
    }
    await _saveSession(session);
    DebugLog.add('sync', 'd=${session.node} conectado (${mode == FirstSync.upload ? 'subir lo de aquí' : 'usar lo del servidor'})');
    state = SyncStatus(session: session, running: true, phase: 'pull', background: state.background);
    final rep = await syncNow();
    _watch();
    await markAppActive(true);
    await scheduleBackgroundSync(state.background).catchError((Object _) {});
    return rep;
  }

  /// Elegir cómo sincronizar con la app cerrada.
  Future<void> setBackground(BgSync mode) async {
    await ref.read(repositoryProvider).setPref(bgSyncPref, mode.name);
    state = state.copyWith(background: mode);
    DebugLog.add('sync', 'segundo plano: ${mode.name}');
    if (state.connected) await scheduleBackgroundSync(mode).catchError((Object _) {});
  }

  /// Guarda las direcciones del servidor (en orden de prioridad).
  Future<void> setAddresses(List<ServerAddress> list) async {
    final session = state.session;
    if (session == null || list.isEmpty) return;
    final next = session.withAddresses(list);
    await _saveSession(next);
    state = state.copyWith(session: next);
    DebugLog.add('sync', 'direcciones del servidor: ${list.length}');
  }

  /// La app pasa a segundo plano: deja de marcarse como abierta y, si toca, deja programada la subida de lo pendiente.
  Future<void> onBackground() async {
    if (!state.connected) return;
    await markAppActive(false);
    if (state.background == BgSync.pending) {
      await scheduleBackgroundSync(BgSync.pending, hasPending: await _sdb.pendingCount() > 0).catchError((Object _) {});
    }
  }

  /// Vuelve a primer plano: la app sincroniza sola (la tarea de fondo se aparta).
  Future<void> onForeground() async {
    if (!state.connected) return;
    await markAppActive(true);
    if (state.background == BgSync.pending) await scheduleBackgroundSync(BgSync.pending).catchError((Object _) {});
    syncNow();
  }

  /// Cierra la sesión en el servidor (si se puede) y deja este dispositivo como antes: los datos se quedan.
  Future<void> disconnect() async {
    final session = state.session;
    _stop();
    if (session != null) {
      try {
        await session.api().logout();
      } catch (_) {}
    }
    await syncSessionStore.delete();
    // En el navegador, cerrar sesión es no dejar nada: se borran sus datos y se vuelve a la entrada.
    if (kIsWeb) return webSignOut(() => ref.read(repositoryProvider).db.close());
    DebugLog.add('sync', 'd=${session?.node ?? '-'} desconectado');
    await _sdb.uninstall();
    ref.read(jarAccessProvider.notifier).clear();
    await scheduleBackgroundSync(BgSync.off).catchError((Object _) {});
    await markAppActive(false);
    state = SyncStatus(background: state.background);
    ref.read(adminPanelUrlProvider.notifier).state = null;
    ref.read(accountSecurityProvider.notifier).state = null;
  }

  /// ¿Tiene este dispositivo datos propios que merezca la pena conservar?
  Future<bool> hasLocalData() async {
    final db = ref.read(repositoryProvider).db;
    final r = await db.customSelect('''
      SELECT (SELECT COUNT(*) FROM transactions WHERE deleted_at IS NULL AND kind NOT IN ('opening', 'revaluation'))
           + (SELECT CASE WHEN COUNT(*) > 1 THEN 1 ELSE 0 END FROM jars WHERE deleted_at IS NULL) AS n''').getSingle();
    return r.read<int>('n') > 0;
  }
}

/// « (tabla 3, otra 1)» para el registro.
String _by(Map<String, int> m) => m.isEmpty
    ? ''
    : ' (${(m.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).map((e) => '${e.key} ${e.value}').join(', ')})';

final syncProvider = NotifierProvider<SyncController, SyncStatus>(SyncController.new);

/// Dirección del panel de administración para el cliente web (de `/api/me`; null = no eres administrador, el panel
/// está apagado o no te dejaría entrar desde aquí).
class AdminPanelUrl extends Notifier<String?> {
  @override
  String? build() => null;
  @override
  set state(String? v) => super.state = v;
}

final adminPanelUrlProvider = NotifierProvider<AdminPanelUrl, String?>(AdminPanelUrl.new);

/// La seguridad de la cuenta en el servidor (de `/api/me`): verificación en dos pasos, si es administrador y si ha dicho
/// «ahora no» a activarla. Null hasta saberlo (o sin servidor).
typedef AccountSecurity = ({bool twoFactor, bool isAdmin, bool skipped});

class AccountSecurityNotifier extends Notifier<AccountSecurity?> {
  @override
  AccountSecurity? build() => null;
  @override
  set state(AccountSecurity? v) => super.state = v;
}

final accountSecurityProvider = NotifierProvider<AccountSecurityNotifier, AccountSecurity?>(AccountSecurityNotifier.new);

/// Nombre de este dispositivo para el servidor («Pixel 8», «Samsung SM-A546B»…).
Future<String> deviceName() async {
  if (!kIsWeb && Platform.isAndroid) {
    try {
      final m = await const MethodChannel('tupucash/update').invokeMethod<String>('model');
      if (m != null && m.isNotEmpty) return m;
    } catch (_) {}
  }
  return kIsWeb ? 'Web' : Platform.operatingSystem;
}
