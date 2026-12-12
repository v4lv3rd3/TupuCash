import 'dart:convert';
import 'dart:io';

import 'package:tupucash_core/tupucash_core.dart';

import 'e2e_keyring.dart';
import 'sync_api.dart';
import 'sync_db.dart';

/// Una dirección del servidor y la huella de su certificado propio (null si lo firma una autoridad conocida o es http).
class ServerAddress {
  final String url;
  final String? pin;
  const ServerAddress(this.url, this.pin);
  Uri get uri => Uri.parse(url);
  Map<String, Object?> toJson() => {'url': url, 'pin': pin};
  factory ServerAddress.fromJson(Map<String, dynamic> j) => ServerAddress(j['url'] as String, j['pin'] as String?);
  @override
  bool operator ==(Object other) => other is ServerAddress && other.url == url && other.pin == pin;
  @override
  int get hashCode => Object.hash(url, pin);
}

/// Sesión con el servidor. Se guarda en un fichero propio (no en la base de datos), así no viaja en las copias de
/// seguridad ni al exportar los datos.
///
/// Puede tener varias direcciones del **mismo servidor** (la de casa, la de la VPN, un dominio…), en orden de
/// prioridad: cada vuelta usa la primera que responde. Cada una con su huella.
class SyncSession {
  final String url;
  final String? pin;

  /// Direcciones extra, por orden de prioridad (después de [url]).
  final List<ServerAddress> more;
  final String token;
  final String userId, username, deviceId;
  final bool isAdmin;

  /// Identificador fijo del servidor (para comprobar que otra dirección es el mismo); null si el servidor no lo da.
  final String? serverId;
  const SyncSession(
      {required this.url,
      this.pin,
      this.more = const [],
      required this.token,
      required this.userId,
      required this.username,
      required this.deviceId,
      this.isAdmin = false,
      this.serverId});

  Uri get base => Uri.parse(url);
  SyncApi api() => SyncApi(base, pin: pin, token: token);

  List<ServerAddress> get addresses => [ServerAddress(url, pin), ...more];

  /// La misma sesión con otras direcciones (la primera pasa a ser la principal).
  SyncSession withAddresses(List<ServerAddress> list, {String? serverId}) => SyncSession(
        url: list.first.url,
        pin: list.first.pin,
        more: list.skip(1).toList(),
        token: token,
        userId: userId,
        username: username,
        deviceId: deviceId,
        isAdmin: isAdmin,
        serverId: serverId ?? this.serverId,
      );

  /// Nodo de este dispositivo en los relojes (corto: va en cada campo).
  String get node => deviceId.replaceAll('-', '').substring(0, 8);

  Map<String, Object?> toJson() => {
        'url': url,
        'pin': pin,
        'more': [for (final a in more) a.toJson()],
        'token': token,
        'userId': userId,
        'username': username,
        'deviceId': deviceId,
        'isAdmin': isAdmin,
        'serverId': serverId,
      };
  factory SyncSession.fromJson(Map<String, dynamic> j) => SyncSession(
        url: j['url'] as String,
        pin: j['pin'] as String?,
        more: [for (final a in (j['more'] as List? ?? const [])) ServerAddress.fromJson((a as Map).cast<String, dynamic>())],
        token: j['token'] as String,
        userId: j['userId'] as String,
        username: j['username'] as String? ?? '',
        deviceId: j['deviceId'] as String,
        isAdmin: j['isAdmin'] == true,
        serverId: j['serverId'] as String?,
      );

  /// A partir de la respuesta de login/setup/register.
  factory SyncSession.fromLogin(Uri base, String? pin, Map<String, dynamic> r, {String? serverId}) {
    final u = (r['user'] as Map).cast<String, dynamic>();
    return SyncSession(
      url: base.toString(),
      pin: pin,
      token: r['token'] as String,
      userId: u['id'] as String,
      username: u['username'] as String? ?? '',
      deviceId: r['deviceId'] as String,
      isAdmin: u['isAdmin'] == true,
      serverId: serverId,
    );
  }

  static Future<SyncSession?> load(File f) async {
    try {
      if (!await f.exists()) return null;
      return SyncSession.fromJson(jsonDecode(await f.readAsString()) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> save(File f) async {
    await f.parent.create(recursive: true);
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode(toJson()), flush: true);
    await tmp.rename(f.path);
  }

  /// El cliente de la primera dirección que responde (en orden). Con una sola, sin probar antes.
  Future<({SyncApi api, String url})> reachableApi() async {
    final list = addresses;
    if (list.length == 1) return (api: api(), url: url);
    SyncError? last;
    for (final a in list) {
      final probe = SyncApi(a.uri, pin: a.pin, token: token, timeout: const Duration(seconds: 6), connectTimeout: const Duration(seconds: 4));
      try {
        final info = await probe.call('GET', '/api/info');
        // Otra dirección que responde pero es OTRO servidor (otros datos): no se usa.
        final id = info['serverId'] as String?;
        if (serverId != null && id != null && id != serverId) {
          last = const SyncError(0, 'other_server');
          continue;
        }
        return (api: SyncApi(a.uri, pin: a.pin, token: token), url: a.url);
      } on SyncError catch (e) {
        last = e;
      }
    }
    throw last ?? const SyncError(0, 'offline');
  }
}

/// Resultado de una vuelta de sincronización.
class SyncReport {
  int pulled = 0, applied = 0, pushed = 0, rejected = 0;

  /// Huchas quitadas de este dispositivo porque ya no tienes acceso (te sacaron o se borraron en el servidor).
  final List<String> lostJars = [];

  /// Cambios deshechos aquí porque el servidor no los admite (p. ej. en una hucha de solo lectura).
  int reverted = 0;

  /// Filas bajadas que no se han podido guardar (mal formadas: de otra versión con fallos o de alguien malintencionado
  /// en una hucha compartida). Se saltan para no atascar la sincronización; «tabla/id» en [skippedRows].
  int skipped = 0;
  final List<String> skippedRows = [];
  final Set<String> tables = {};

  /// Filas bajadas y subidas por tabla (para el registro de depuración).
  final Map<String, int> pulledBy = {}, pushedBy = {};

  /// Motivos de los rechazos del servidor.
  final Map<String, int> rejectedBy = {};

  /// El servidor volvió a una copia anterior: se le volvió a subir todo lo de aquí.
  bool reseeded = false;

  /// Tiempo esperando al servidor (red incluida), en ms: el resto es trabajo del dispositivo.
  int serverMs = 0;

  /// El servidor rechazó cambios porque la hora de este dispositivo va adelantada: se quedan pendientes.
  bool clockAhead = false;

  /// El servidor no aceptó algo sin cifrar en una hucha cifrada (otro dispositivo la acaba de cifrar): hay que traer
  /// las claves y volver a subirlo.
  bool needsKeys = false;
  bool get prefsChanged => tables.contains(SyncDb.prefs);
  @override
  String toString() => 'SyncReport(pulled $pulled, applied $applied, pushed $pushed, rejected $rejected)';
}

/// Una vuelta de sincronización: primero baja lo nuevo del servidor y lo fusiona; después sube lo cambiado aquí.
///
/// **Fusión campo a campo**: cada campo lleva un reloj (HLC). El de un cambio hecho aquí sale de `updated_at` de la
/// fila (cuándo se editó, no cuándo se sincroniza), así un móvil que estuvo días sin conexión no pisa lo que se cambió
/// después en otro. Gana el reloj mayor.
class SyncEngine {
  final SyncDb sdb;
  final SyncApi api;
  final String userId;
  final HlcClock clock;

  /// Hucha de prácticas de las guías: nunca se sube.
  final String? practiceJar;

  /// Claves de las huchas cifradas (null: sin cifrado, p. ej. con un servidor anterior).
  final E2eKeyring? keys;

  SyncEngine(this.sdb, this.api, {required this.userId, required String node, this.practiceJar, this.keys, int Function()? now})
      : clock = HlcClock(node, now: now);

  static const pageSize = 2000, pushBatch = 1000;

  /// Campos que solo dicen cuándo y quién guardó: si es lo único que cambió, la fila no ha cambiado de verdad.
  static const _bookkeeping = {'updated_at', 'updated_by'};

  Future<SyncReport> run({void Function(String phase, int done)? progress}) async {
    final rep = SyncReport();
    await _pull(rep, progress);
    await _push(rep, progress);
    await sdb.setMeta('lastSync', DateTime.now().millisecondsSinceEpoch.toString());
    if (rep.tables.isNotEmpty) sdb.notify(rep.tables);
    return rep;
  }

  // ───────────── Bajar ─────────────

  Future<void> _pull(SyncReport rep, void Function(String, int)? progress) async {
    var cursors = <String, int>{
      for (final e in ((jsonDecode(await sdb.meta('cursors') ?? '{}') as Map)).entries) e.key as String: (e.value as num).toInt(),
    };
    // Una hucha de la que hay marca pero no datos aquí (te sacaron y te han vuelto a invitar, o se quitó de este
    // dispositivo): se baja entera desde el principio.
    final synced = await sdb.syncedJarIds();
    cursors.removeWhere((scope, _) => Scope.isJar(scope) && !synced.contains(Scope.idOf(scope)));
    var first = true;
    List<String>? scopes;
    while (true) {
      final t0 = DateTime.now().millisecondsSinceEpoch;
      final page = await api.pull(cursors, limit: pageSize, skip: keys?.lockedScopes ?? const {});
      scopes = page.scopes ?? scopes;
      rep.serverMs += DateTime.now().millisecondsSinceEpoch - t0;
      if (first) {
        first = false;
        final stored = await sdb.meta('epoch');
        if (page.epoch != null && stored != null && page.epoch != stored) {
          // El servidor recuperó una copia: le faltan cosas y sus números de orden volvieron atrás. Se le sube todo lo
          // de aquí (con sus relojes: gana lo más reciente campo a campo) y se vuelve a bajar desde el principio.
          await _reseed(rep);
          await sdb.setMeta('epoch', page.epoch!);
          cursors = {};
          await sdb.setMeta('cursors', '{}');
          continue;
        }
        if (page.epoch != null && stored == null) await sdb.setMeta('epoch', page.epoch!);
      }
      final next = page.cursors;
      await sdb.applying(() async {
        await _apply(page.changes, rep);
        await sdb.setMeta('cursors', jsonEncode(next));
      });
      rep.pulled += page.changes.length;
      progress?.call('pull', rep.pulled);
      cursors = next;
      if (!page.more || page.changes.isEmpty) break;
    }
    if (scopes != null) await _dropLostJars(scopes.toSet(), rep);
  }

  /// Las huchas ya sincronizadas que el servidor ya no te da (te sacaron, o se borró) se quitan de aquí. Las creadas
  /// aquí que aún no han subido no se tocan (no tienen copia acordada).
  Future<void> _dropLostJars(Set<String> scopes, SyncReport rep) async {
    for (final jar in await sdb.syncedJarIds()) {
      if (jar == practiceJar || scopes.contains(Scope.jar(jar))) continue;
      await sdb.purgeJar(jar);
      // Si vuelve a tener acceso, se baja entera otra vez (no desde donde iba).
      final cursors = (jsonDecode(await sdb.meta('cursors') ?? '{}') as Map)..remove(Scope.jar(jar));
      await sdb.setMeta('cursors', jsonEncode(cursors));
      rep.lostJars.add(jar);
      rep.tables.addAll(sdb.dataTables);
    }
  }

  Future<void> _apply(List<SyncChange> changes, SyncReport rep) async {
    final known = {...sdb.dataTables, SyncDb.prefs};
    final byTable = <String, List<SyncChange>>{};
    for (final raw in changes) {
      if (!known.contains(raw.table)) continue; // de una versión más nueva de la app: se ignora
      // De una hucha cifrada: se descifra antes de nada (si algo no se abre, la fila se salta).
      final SyncChange c;
      try {
        c = keys?.incoming(raw) ?? raw;
        // Sin claves (no debería pasar): nunca se guarda nada cifrado en la base.
        if (keys == null && raw.row.data.values.any(E2e.isSealed)) throw E2eError('${raw.table}/${raw.id}');
      } on E2eError {
        rep.skipped++;
        rep.skippedRows.add('${raw.table}/${raw.id}');
        continue;
      }
      if (c.table == SyncDb.prefs ? (c.scope != Scope.user(userId) || !isSyncedPref(c.id)) : !Scope.isJar(c.scope)) continue;
      // Una fila que no dice ser de la hucha de su alcance (o no dice de cuál) no se acepta.
      if (c.table != SyncDb.prefs) {
        final jar = Scope.idOf(c.scope);
        final own = c.table == 'jars' ? c.id : c.row.data['jar_id'];
        if (own != jar) {
          rep.skipped++;
          rep.skippedRows.add('${c.table}/${c.id}');
          continue;
        }
        if (jar == practiceJar) continue;
      }
      (byTable[c.table] ??= []).add(c);
    }
    final stmts = <Stmt>[];
    // Las sentencias de cada fila, juntas: si el lote falla, se repite fila a fila y se saltan las que fallen.
    final units = <(String, List<Stmt>, bool)>[];
    for (final MapEntry(key: table, value: list) in byTable.entries) {
      final ids = [for (final c in list) c.id];
      final shadows = await sdb.shadows(table, ids);
      final locals = await sdb.localRows(table, ids);
      final pending = await sdb.pendingIds(table, ids);
      rep.pulledBy[table] = (rep.pulledBy[table] ?? 0) + list.length;
      for (final c in list) {
        try {
          for (final v in c.row.clock.values) {
            clock.observe(Hlc.parse(v));
          }
        } on FormatException {
          rep.skipped++;
          rep.skippedRows.add('$table/${c.id}');
          continue;
        }
        final unit = <Stmt>[];
        final shadow = shadows[c.id];
        final server = mergeRows(shadow, c.row).row;
        Map<String, Object?> result;
        if (!pending.contains(c.id)) {
          result = server.data;
        } else if (shadow == null) {
          // Creada aquí sin sincronizar y el servidor ya la tiene (p. ej. el mismo programado generado en dos
          // dispositivos con el mismo ID): manda la del servidor.
          result = server.data;
          unit.add(sdb.dequeueStmt(table, c.id, 1 << 62));
        } else {
          // Con cambios locales pendientes: por campo, gana el más reciente (lo local se subirá después).
          final local = _localRow(table, locals[c.id], shadow);
          result = mergeRows(local, c.row).row.data;
        }
        final write = await sdb.localWriteStmt(table, c.id, result, locals[c.id]);
        if (write != null) {
          unit.add(write);
          rep.applied++;
          rep.tables.add(table);
        }
        shadows[c.id] = server;
        unit.add(sdb.shadowStmt(table, c.id, server));
        units.add(('$table/${c.id}', unit, write != null));
      }
    }
    try {
      await sdb.runAll([...stmts, for (final (_, u, _) in units) ...u]);
    } catch (_) {
      // Alguna fila no cabe en la base (falta un dato obligatorio, tipo imposible…): se guardan las demás.
      await sdb.runAll(stmts);
      for (final (key, u, wrote) in units) {
        try {
          await sdb.runAll(u);
        } catch (_) {
          rep.skipped++;
          rep.skippedRows.add(key);
          if (wrote) rep.applied--;
        }
      }
    }
  }

  Future<void> _reseed(SyncReport rep) async {
    rep.reseeded = true;
    await sdb.enqueueAll();
    await sdb.enqueueShadows();
    await _push(rep, null, force: true);
  }

  // ───────────── Subir ─────────────

  /// [force]: subir cada fila aunque coincida con la copia acordada (tras recuperar el servidor una copia).
  Future<void> _push(SyncReport rep, void Function(String, int)? progress, {bool force = false}) async {
    // Huchas que se acaban de cifrar (o de dejar de cifrar): se vuelven a subir enteras, con relojes nuevos (así el
    // servidor cambia lo que tenía por lo cifrado, o al revés).
    final rekey = {...?keys?.rekey}..removeWhere((j) => keys!.locked.contains(j));
    for (final jar in rekey) {
      await sdb.enqueueJar(jar);
    }
    var held = 0;
    while (true) {
      final entries = await sdb.queue(pushBatch, offset: held);
      if (entries.isEmpty) break;
      final byTable = <String, List<QueueEntry>>{};
      for (final e in entries) {
        (byTable[e.table] ??= []).add(e);
      }
      final send = <(QueueEntry, SyncChange, Shadow?)>[];
      final drop = <QueueEntry>[];
      final resets = <Stmt>[];
      for (final MapEntry(key: table, value: list) in byTable.entries) {
        final ids = [for (final e in list) e.id];
        final locals = await sdb.localRows(table, ids);
        final shadows = await sdb.shadows(table, ids);
        for (final e in list) {
          final String scope;
          if (table == SyncDb.prefs) {
            if (!isSyncedPref(e.id)) {
              drop.add(e);
              continue;
            }
            scope = Scope.user(userId);
          } else {
            if (e.jar == null || e.jar!.isEmpty || e.jar == practiceJar) {
              drop.add(e);
              continue;
            }
            scope = Scope.jar(e.jar!);
          }
          // Hucha cifrada que aquí no se puede abrir: se queda en la cola hasta que se abra.
          if (e.jar != null && keys != null && keys!.locked.contains(e.jar)) {
            held++;
            continue;
          }
          final fresh = e.jar != null && rekey.contains(e.jar);
          final shadow = shadows[e.id];
          if (locals[e.id] == null && (shadow == null || (shadow.data[purgedField] == 1 && !force))) {
            drop.add(e); // creada y borrada sin llegar a subir, o ya borrada en el servidor
            continue;
          }
          // Tras recuperar el servidor una copia, lo ya borrado aquí se le vuelve a mandar tal cual (con su reloj).
          final row = force && locals[e.id] == null && shadow != null ? shadow : _localRow(table, locals[e.id], shadow, fresh: fresh);
          // Sin cambios, o solo la fecha de modificación (algo que se volvió a guardar igual): no se sube, y aquí se
          // deja la fecha que tiene el servidor (así todos los dispositivos siguen siendo idénticos).
          final diff = shadow == null ? const <String>[] : changedFields(shadow.data, row.data);
          if (!force && !fresh && shadow != null && diff.every(_bookkeeping.contains)) {
            drop.add(e);
            if (diff.isNotEmpty && table != SyncDb.prefs) {
              resets.add(('UPDATE "$table" SET ${[for (final f in diff) '"$f" = ?'].join(', ')} WHERE id = ?', [for (final f in diff) shadow.data[f], e.id]));
            }
            continue;
          }
          send.add((e, SyncChange(scope: scope, table: table, id: e.id, row: row), shadow));
        }
      }
      var rejected = const <SyncRejection>[];
      if (send.isNotEmpty) {
        final t0 = DateTime.now().millisecondsSinceEpoch;
        final r = await api.push([for (final s in send) keys?.outgoing(s.$2) ?? s.$2]);
        rep.serverMs += DateTime.now().millisecondsSinceEpoch - t0;
        rejected = r.rejected;
      }
      final bad = {for (final r in rejected) '${r.table}/${r.id}': r.reason};
      for (final r in rejected) {
        rep.rejectedBy[r.reason] = (rep.rejectedBy[r.reason] ?? 0) + 1;
      }
      final stmts = <Stmt>[];
      final reverts = <Stmt>[];
      for (final (e, change, shadow) in send) {
        final reason = bad['${e.table}/${e.id}'];
        // Sin permiso para cambiarlo (hucha de solo lectura): se deshace aquí, como está en el servidor.
        if (reason == 'read_only' || reason == 'forbidden') {
          final local = (await sdb.localRows(e.table, [e.id]))[e.id];
          final st = shadow == null
              ? (local == null ? null : ('DELETE FROM "${e.table}" WHERE id = ?', <Object?>[e.id]))
              : await sdb.localWriteStmt(e.table, e.id, shadow.data, local);
          if (st != null) {
            reverts.add(st);
            rep.reverted++;
            rep.tables.add(e.table);
          }
        }
        // Hora adelantada: el cambio no se pierde, se queda pendiente hasta que se corrija la hora.
        if (reason == 'clock_ahead') {
          rep.clockAhead = true;
          continue;
        }
        // Sin cifrar en una hucha que otro dispositivo acaba de cifrar: se queda en la cola (con las claves, se sube).
        if (reason == 'not_encrypted') {
          rep.needsKeys = true;
          held++;
          continue;
        }
        if (reason == null) {
          stmts.add(sdb.shadowStmt(e.table, e.id, mergeRows(shadow, change.row).row));
          rep.pushedBy[e.table] = (rep.pushedBy[e.table] ?? 0) + 1;
        }
        stmts.add(sdb.dequeueStmt(e.table, e.id, e.n));
      }
      for (final e in drop) {
        stmts.add(sdb.dequeueStmt(e.table, e.id, e.n));
      }
      await sdb.db.transaction(() => sdb.runAll(stmts));
      if (resets.isNotEmpty) await sdb.applying(() => sdb.runAll(resets));
      if (reverts.isNotEmpty) await sdb.applying(() => sdb.runAll(reverts));
      rep.pushed += send.length - rejected.length;
      rep.rejected += rejected.length;
      // Lo rechazado por la hora (o por ir sin cifrar) se queda en la cola: se reintenta en la próxima vuelta.
      if (rep.clockAhead || rep.needsKeys) break;
      if (rejected.isNotEmpty) await sdb.setMeta('lastRejected', jsonEncode([for (final r in rejected.take(20)) r.toJson()]));
      progress?.call('push', rep.pushed);
    }
    // Las huchas que ya se han subido enteras, hechas.
    if (rekey.isNotEmpty && !rep.clockAhead && !rep.needsKeys) {
      final left = await sdb.queuedJars();
      keys!.rekey.removeAll(rekey.where((j) => !left.contains(j)));
      await keys!.save();
    }
  }

  /// La versión local de una fila con sus relojes: los campos que no cambiaron desde [shadow] conservan su reloj; los
  /// cambiados llevan el de cuándo se editó la fila (`updated_at`), siempre posterior al que tenían.
  /// [fresh]: todos los campos con reloj nuevo (al cifrar o dejar de cifrar su hucha).
  SyncRow _localRow(String table, Map<String, Object?>? local, Shadow? shadow, {bool fresh = false}) {
    final now = clock.now();
    final data = local ?? {purgedField: 1, if (table != SyncDb.prefs) 'deleted_at': shadow?.data['deleted_at'] ?? now};
    // Cuándo se editó; nunca más tarde que ahora (si el móvil tuvo la hora adelantada, al corregirla no queda un
    // reloj del futuro que ganaría siempre).
    final updated = local == null ? now : ((local['updated_at'] as int?) ?? now);
    final edited = updated > now ? now : updated;
    final changed = changedFields(shadow?.data, data).toSet();
    final clocks = <String, String>{};
    for (final f in data.keys) {
      final old = shadow?.clock[f];
      if (!fresh && !changed.contains(f) && old != null) {
        clocks[f] = old;
        continue;
      }
      var c = Hlc(edited, 0, clock.node);
      final prev = old == null ? null : Hlc.parse(old);
      if (prev != null && c.compareTo(prev) <= 0) c = Hlc(prev.millis, prev.counter + 1, clock.node);
      clocks[f] = c.toString();
    }
    return SyncRow(data, clocks);
  }
}
