import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import 'package:tupucash_core/tupucash_core.dart';

import 'auth.dart';
import 'log.dart';
import 'settings.dart';
import 'store.dart';
import 'version.dart';

/// Un error de la API: código HTTP y un código corto que la app traduce.
class ApiError implements Exception {
  final int status;
  final String code;
  final String? message;
  const ApiError(this.status, this.code, [this.message]);
}

typedef _Session = ({Device device, User user});

/// La API HTTP del servidor (sin estado propio salvo el limitador de intentos: todo vive en [store]).
class Api {
  final Store store;
  final PasswordHasher hasher;
  final LoginLimiter limiter;

  /// Ajustes que se cambian desde el panel (registro abierto, caducidad de invitaciones…).
  final ServerSettings settings;

  /// Si cualquiera puede crearse una cuenta (por defecto no: las crea el administrador o se entra con invitación).
  bool get openRegistration => settings.registration;

  final ServerLog log;

  /// Hasta cuánto por delante de la hora del servidor se acepta el reloj de un cambio. Un dispositivo con la fecha
  /// adelantada ganaría siempre a los demás; sus cambios se rechazan (`clock_ahead`) hasta que corrija la hora.
  static const maxClockAhead = Duration(minutes: 10);
  final DateTime Function() now;

  /// Tope de cambios por petición.
  static const maxBatch = 1000;
  static const maxBody = 32 * 1024 * 1024;

  /// [openRegistration]: fijado al arrancar (línea de órdenes o entorno); sin él, lo decide el ajuste del panel.
  Api(this.store,
      {this.hasher = const PasswordHasher(),
      LoginLimiter? limiter,
      bool? openRegistration,
      ServerSettings? settings,
      ServerLog? log,
      DateTime Function()? now})
      : limiter = limiter ?? LoginLimiter(),
        settings = settings ??
            ServerSettings(store, fixed: {if (openRegistration != null) 'registration': openRegistration ? '1' : '0'}),
        log = log ?? ServerLog(level: LogLevel.off),
        now = now ?? DateTime.now;

  Handler get handler {
    final r = Router()
      ..get('/', _home)
      ..get('/api/info', _info)
      ..post('/api/auth/setup', _setup)
      ..post('/api/auth/register', _register)
      ..post('/api/auth/login', _login)
      ..post('/api/auth/logout', _authed(_logout))
      ..get('/api/me', _authed(_me))
      ..post('/api/me/password', _authed(_password))
      ..delete('/api/me/devices/<id>', (Request q, String id) => _authed((q, s) => _revoke(q, s, id))(q))
      ..post('/api/sync/push', _authed(_push))
      ..post('/api/sync/pull', _authed(_pull))
      ..post('/api/logs', _authed(_postLogs))
      ..get('/api/jars/<jar>/members', (Request q, String jar) => _authed((q, s) => _members(q, s, jar))(q))
      ..post('/api/jars/<jar>/members', (Request q, String jar) => _authed((q, s) => _addMember(q, s, jar))(q))
      ..patch('/api/jars/<jar>/members/<user>',
          (Request q, String jar, String user) => _authed((q, s) => _setMemberRole(q, s, jar, user))(q))
      ..delete('/api/jars/<jar>/members/<user>',
          (Request q, String jar, String user) => _authed((q, s) => _removeMember(q, s, jar, user))(q))
      ..post('/api/jars/<jar>/owner', (Request q, String jar) => _authed((q, s) => _transfer(q, s, jar))(q))
      ..post('/api/jars/<jar>/leave', (Request q, String jar) => _authed((q, s) => _leave(q, s, jar))(q))
      ..post('/api/invites', _authed(_createInvite))
      ..post('/api/invites/redeem', _authed(_redeem))
      ..get('/api/admin/logs', _authed(_admin(_listLogs)))
      ..get('/api/admin/users', _authed(_admin(_listUsers)))
      ..post('/api/admin/users', _authed(_admin(_createUser)))
      ..patch('/api/admin/users/<id>', (Request q, String id) => _authed(_admin((q, s) => _editUser(q, s, id)))(q));
    return const Pipeline().addMiddleware(_access).addMiddleware(_errors).addMiddleware(_headers).addHandler(r.call);
  }

  // ───────────── Infraestructura ─────────────

  /// Una línea por petición: método, ruta, resultado, tiempo, usuario y dispositivo (cortos) y lo que añada cada una.
  Middleware get _access => (inner) => (q) async {
        if (log.level == LogLevel.off) return inner(q);
        final note = RequestNote();
        final sw = Stopwatch()..start();
        final r = await inner(q.change(context: {'tupu.note': note}));
        final who = [if (note.user != null) 'u=${note.user}', if (note.device != null) 'd=${note.device}'].join(' ');
        log.info([q.method, '/${q.url.path}', '${r.statusCode}', '${sw.elapsedMilliseconds}ms', if (who.isNotEmpty) who, ...note.parts].join(' '));
        for (final d in note.debug) {
          log.debug(d);
        }
        return r;
      };

  static RequestNote _note(Request q) => (q.context['tupu.note'] as RequestNote?) ?? RequestNote();

  static Middleware get _errors => (inner) => (q) async {
        try {
          return await inner(q);
        } on ApiError catch (e) {
          return _json({'error': e.code, if (e.message != null) 'message': e.message}, e.status);
        } on FormatException catch (e) {
          return _json({'error': 'bad_request', 'message': e.message}, 400);
        } on TypeError {
          return _json({'error': 'bad_request'}, 400);
        }
      };

  static Middleware get _headers => (inner) => (q) async {
        final r = await inner(q);
        return r.change(headers: {
          'x-content-type-options': 'nosniff',
          'cache-control': 'no-store',
          'referrer-policy': 'no-referrer',
        });
      };

  static Response _json(Object body, [int status = 200]) =>
      Response(status, body: jsonEncode(body), headers: {'content-type': 'application/json; charset=utf-8'});

  static Future<Map<String, dynamic>> _body(Request q) async {
    final len = q.contentLength;
    if (len != null && len > maxBody) throw const ApiError(413, 'too_large');
    final bytes = <int>[];
    await for (final chunk in q.read()) {
      bytes.addAll(chunk);
      if (bytes.length > maxBody) throw const ApiError(413, 'too_large');
    }
    if (bytes.isEmpty) return {};
    var raw = bytes;
    if ((q.headers['content-encoding'] ?? '').toLowerCase() == 'gzip') {
      raw = [];
      await for (final chunk in Stream.value(bytes).transform(gzip.decoder)) {
        raw.addAll(chunk);
        if (raw.length > maxBody * 4) throw const ApiError(413, 'too_large');
      }
    }
    final v = jsonDecode(utf8.decode(raw));
    if (v is! Map<String, dynamic>) throw const FormatException('Se esperaba un objeto JSON');
    return v;
  }

  static String _ip(Request q) =>
      (q.context['shelf.io.connection_info'] as HttpConnectionInfo?)?.remoteAddress.address ?? 'local';

  Handler _authed(Future<Response> Function(Request, _Session) f) => (q) async {
        final h = q.headers['authorization'] ?? '';
        if (!h.startsWith('Bearer ')) throw const ApiError(401, 'unauthorized');
        final found = store.deviceByToken(tokenHash(h.substring(7).trim()));
        if (found == null) throw const ApiError(401, 'unauthorized');
        store.touchDevice(found.$1.id);
        _note(q)
          ..user = shortId(found.$2.id)
          ..device = shortId(found.$1.id);
        return f(q, (device: found.$1, user: found.$2));
      };

  Future<Response> Function(Request, _Session) _admin(Future<Response> Function(Request, _Session) f) => (q, s) {
        if (!s.user.isAdmin) throw const ApiError(403, 'forbidden');
        return f(q, s);
      };

  static String _str(Map<String, dynamic> b, String k, {int max = 200, bool required = true}) {
    final v = b[k];
    if (v == null && !required) return '';
    if (v is! String || (required && v.trim().isEmpty)) throw ApiError(400, 'bad_request', 'Falta «$k»');
    if (v.length > max) throw ApiError(400, 'bad_request', '«$k» es demasiado largo');
    return v;
  }

  static void _checkUsername(String u) {
    if (!RegExp(r'^[A-Za-z0-9._@-]{2,64}$').hasMatch(u)) {
      throw const ApiError(400, 'bad_username', 'Usuario: 2 a 64 letras, números o . _ @ -');
    }
  }

  static void _checkPassword(String p) {
    if (p.length < 8) throw const ApiError(400, 'weak_password', 'La contraseña necesita al menos 8 caracteres');
  }

  // ───────────── Públicas ─────────────

  Response _home(Request q) => Response.ok(
        '<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width">'
        '<title>TupuCash</title><body style="font-family:system-ui;max-width:34em;margin:4em auto;padding:0 1em">'
        '<h1>TupuCash</h1><p>Servidor $serverVersion funcionando.</p>'
        '<p>Conéctate desde la app: <i>Más → Sincronizar</i>, con la dirección y el puerto de este servidor.</p>',
        headers: {'content-type': 'text/html; charset=utf-8'},
      );

  Response _info(Request q) => _json({
        'name': 'TupuCash',
        'version': serverVersion,
        'protocol': syncProtocolVersion,
        'registration': openRegistration,
        'needsSetup': store.userCount() == 0,
        'time': now().millisecondsSinceEpoch,
        'epoch': store.epoch,
        'serverId': store.serverId,
      });

  Map<String, Object?> _session(User u, String deviceName, String platform) {
    final token = newToken(), id = newId();
    store.addDevice(id, u.id, tokenHash(token), deviceName, platform);
    return {'token': token, 'deviceId': id, 'user': u.toJson()};
  }

  ({String name, String platform}) _device(Map<String, dynamic> b) {
    final d = b['device'];
    if (d is! Map) return (name: '', platform: '');
    return (
      name: (d['name'] is String ? d['name'] as String : '').characters(80),
      platform: (d['platform'] is String ? d['platform'] as String : '').characters(40),
    );
  }

  /// La primera cuenta (administrador), solo mientras el servidor no tiene ninguna.
  Future<Response> _setup(Request q) async {
    final b = await _body(q);
    final u = _str(b, 'username', max: 64), p = _str(b, 'password', max: 1024);
    _checkUsername(u);
    _checkPassword(p);
    final hash = hasher.hash(p);
    final user = store.transaction(() {
      if (store.userCount() > 0) throw const ApiError(409, 'already_setup');
      final id = newId();
      store.addUser(id, u, hash, admin: true, displayName: _str(b, 'displayName', max: 80, required: false));
      return store.userById(id)!;
    });
    final d = _device(b);
    return _json(_session(user, d.name, d.platform), 201);
  }

  /// Darse de alta: con el registro abierto o con un código de invitación de alta (que puede traer una hucha).
  Future<Response> _register(Request q) async {
    final b = await _body(q);
    final code = _str(b, 'invite', max: 40, required: false);
    final invite = code.isEmpty ? null : store.validInvite(code);
    if (code.isNotEmpty && (invite == null || invite.kind != 'signup')) throw const ApiError(403, 'bad_invite');
    if (invite == null && !openRegistration) throw const ApiError(403, 'registration_closed');
    final u = _str(b, 'username', max: 64), p = _str(b, 'password', max: 1024);
    _checkUsername(u);
    _checkPassword(p);
    final hash = hasher.hash(p);
    final id = newId();
    store.transaction(() {
      if (store.userByName(u) != null) throw const ApiError(409, 'username_taken');
      store.addUser(id, u, hash, displayName: _str(b, 'displayName', max: 80, required: false));
      if (invite != null) {
        store.useInvite(invite.code, id);
        if (invite.jarId != null && store.roleIn(invite.jarId!, invite.createdBy).role != null) {
          store.addMember(invite.jarId!, id, invite.role ?? 'editor');
        }
      }
    });
    if (invite != null) _note(q).parts.add('alta con invitación');
    final d = _device(b);
    return _json(_session(store.userById(id)!, d.name, d.platform), 201);
  }

  Future<Response> _login(Request q) async {
    final b = await _body(q);
    final u = _str(b, 'username', max: 64), p = _str(b, 'password', max: 1024);
    final keys = ['u:${u.toLowerCase()}', 'ip:${_ip(q)}'];
    if (limiter.blocked(keys)) {
      _note(q).parts.add('bloqueado por demasiados intentos ip=${_ip(q)}');
      throw const ApiError(429, 'too_many_attempts', 'Demasiados intentos; espera unos minutos');
    }
    final user = store.userByName(u);
    final hash = user == null ? null : store.passwordHashOf(user.id);
    // Sin usuario también se calcula un hash, para no delatar qué usuarios existen por el tiempo de respuesta.
    final ok = hash != null ? hasher.verify(p, hash) : (hasher.verify(p, _dummy), false).$2;
    if (!ok || user == null || user.disabledAt != null) {
      limiter.fail(keys);
      _note(q).parts.add('acceso fallido ip=${_ip(q)}');
      throw const ApiError(401, 'bad_credentials');
    }
    limiter.success(keys);
    final d = _device(b);
    final session = _session(user, d.name, d.platform);
    _note(q)
      ..user = shortId(user.id)
      ..device = shortId(session['deviceId'] as String)
      ..parts.add('sesión nueva');
    return _json(session);
  }

  late final String _dummy = hasher.hash('tupucash-dummy-password');

  // ───────────── Con sesión ─────────────

  Future<Response> _logout(Request q, _Session s) async {
    store.revokeDevice(s.device.id);
    return _json({'ok': true});
  }

  Future<Response> _me(Request q, _Session s) async => _json({
        'user': s.user.toJson(),
        'deviceId': s.device.id,
        'devices': [for (final d in store.devicesOf(s.user.id)) d.toJson()],
        'jars': [
          for (final j in store.jarsOf(s.user.id))
            {'id': j.jarId, 'role': j.role, 'members': [for (final m in store.membersOf(j.jarId)) _memberJson(m)]},
        ],
      });

  // ───────────── Huchas compartidas ─────────────

  static const _roles = {'owner', 'editor', 'viewer'};

  static Map<String, Object?> _memberJson(({String userId, String username, String displayName, String role, int since}) m) =>
      {'userId': m.userId, 'username': m.username, 'displayName': m.displayName, 'role': m.role, 'since': m.since};

  /// El rol del usuario en la hucha; si no es miembro, 404 (no se delata que exista).
  String _roleOf(String jar, String userId) => store.roleIn(jar, userId).role ?? (throw const ApiError(404, 'not_found'));

  void _ownerOnly(String jar, _Session s) {
    if (_roleOf(jar, s.user.id) != 'owner') throw const ApiError(403, 'forbidden');
  }

  static String _role(Map<String, dynamic> b, {bool owner = false}) {
    final r = _str(b, 'role', max: 10);
    if (!_roles.contains(r) || (!owner && r == 'owner')) throw const ApiError(400, 'bad_role');
    return r;
  }

  Future<Response> _members(Request q, _Session s, String jar) async {
    _roleOf(jar, s.user.id);
    return _json({'members': [for (final m in store.membersOf(jar)) _memberJson(m)]});
  }

  /// El propietario añade a alguien por su nombre de usuario, como editor o lector.
  Future<Response> _addMember(Request q, _Session s, String jar) async {
    _ownerOnly(jar, s);
    final b = await _body(q);
    final role = _role(b);
    final u = store.userByName(_str(b, 'username', max: 64));
    if (u == null || u.disabledAt != null) throw const ApiError(404, 'no_such_user');
    if (store.roleIn(jar, u.id).role != null) throw const ApiError(409, 'already_member');
    store.addMember(jar, u.id, role);
    _note(q).parts.add('miembro añadido (${role == 'viewer' ? 'lector' : 'editor'})');
    return _json({'members': [for (final m in store.membersOf(jar)) _memberJson(m)]}, 201);
  }

  Future<Response> _setMemberRole(Request q, _Session s, String jar, String user) async {
    _ownerOnly(jar, s);
    final b = await _body(q);
    final role = _role(b);
    final current = store.roleIn(jar, user).role;
    if (current == null) throw const ApiError(404, 'not_found');
    if (current == 'owner') throw const ApiError(409, 'owner_role', 'Para cambiar al propietario, pasa la propiedad a otro');
    store.setRole(jar, user, role);
    return _json({'members': [for (final m in store.membersOf(jar)) _memberJson(m)]});
  }

  Future<Response> _removeMember(Request q, _Session s, String jar, String user) async {
    _ownerOnly(jar, s);
    final current = store.roleIn(jar, user).role;
    if (current == null) throw const ApiError(404, 'not_found');
    if (current == 'owner') throw const ApiError(409, 'owner_role', 'El propietario no se puede quitar');
    store.removeMember(jar, user);
    _note(q).parts.add('miembro quitado');
    return _json({'members': [for (final m in store.membersOf(jar)) _memberJson(m)]});
  }

  /// El propietario pasa la propiedad a otro miembro (él queda como editor).
  Future<Response> _transfer(Request q, _Session s, String jar) async {
    _ownerOnly(jar, s);
    final b = await _body(q);
    final to = _str(b, 'userId', max: 64);
    if (store.roleIn(jar, to).role == null) throw const ApiError(404, 'not_found');
    if (to != s.user.id) store.transferOwner(jar, to);
    return _json({'members': [for (final m in store.membersOf(jar)) _memberJson(m)]});
  }

  /// Salir de una hucha que no es tuya. El propietario antes tiene que pasarla a otro (o borrarla).
  Future<Response> _leave(Request q, _Session s, String jar) async {
    if (_roleOf(jar, s.user.id) == 'owner') {
      throw const ApiError(409, 'owner_cannot_leave', 'Pasa la propiedad a otro miembro antes de salir');
    }
    store.removeMember(jar, s.user.id);
    return _json({'ok': true});
  }

  /// Invitación: el propietario, para entrar en su hucha; un administrador, también de alta (con o sin hucha).
  Future<Response> _createInvite(Request q, _Session s) async {
    final b = await _body(q);
    final kind = _str(b, 'kind', max: 10);
    final jar = _str(b, 'jarId', max: 64, required: false);
    String? role;
    if (kind == 'jar') {
      if (jar.isEmpty) throw const ApiError(400, 'bad_request', 'Falta la hucha');
      _ownerOnly(jar, s);
      role = _role(b);
    } else if (kind == 'signup') {
      if (!s.user.isAdmin) throw const ApiError(403, 'forbidden');
      if (jar.isNotEmpty) {
        _ownerOnly(jar, s);
        role = _role(b);
      }
    } else {
      throw const ApiError(400, 'bad_request', 'Tipo de invitación desconocido');
    }
    final inv = store.createInvite(kind: kind, jarId: jar.isEmpty ? null : jar, role: role, createdBy: s.user.id, valid: settings.inviteValid);
    _note(q).parts.add('invitación creada ($kind)');
    return _json({'code': inv.code, 'expiresAt': inv.expiresAt}, 201);
  }

  /// Usar un código para entrar en una hucha (ya con sesión).
  Future<Response> _redeem(Request q, _Session s) async {
    final b = await _body(q);
    final keys = ['inv:${s.user.id}', 'ip:${_ip(q)}'];
    if (limiter.blocked(keys)) throw const ApiError(429, 'too_many_attempts', 'Demasiados intentos; espera unos minutos');
    final invite = store.validInvite(_str(b, 'code', max: 40));
    if (invite == null || invite.jarId == null) {
      limiter.fail(keys);
      throw const ApiError(404, 'bad_invite');
    }
    final jar = invite.jarId!;
    // La hucha tiene que seguir existiendo y quien invitó seguir siendo su propietario.
    if (store.roleIn(jar, invite.createdBy).role != 'owner') throw const ApiError(410, 'bad_invite');
    store.transaction(() {
      if (store.roleIn(jar, s.user.id).role == null) store.addMember(jar, s.user.id, invite.role ?? 'editor');
      store.useInvite(invite.code, s.user.id);
    });
    limiter.success(keys);
    _note(q).parts.add('entra en una hucha con invitación');
    return _json({'jarId': jar, 'role': store.roleIn(jar, s.user.id).role, 'name': store.jarName(jar)});
  }

  Future<Response> _password(Request q, _Session s) async {
    final b = await _body(q);
    final old = _str(b, 'old', max: 1024), neu = _str(b, 'new', max: 1024);
    if (!hasher.verify(old, store.passwordHashOf(s.user.id)!)) throw const ApiError(403, 'bad_credentials');
    _checkPassword(neu);
    store.setPassword(s.user.id, hasher.hash(neu));
    return _json({'ok': true});
  }

  Future<Response> _revoke(Request q, _Session s, String id) async {
    if (!store.devicesOf(s.user.id).any((d) => d.id == id)) throw const ApiError(404, 'not_found');
    store.revokeDevice(id);
    return _json({'ok': true});
  }

  void _checkProtocol(Map<String, dynamic> b) {
    final p = (b['protocol'] as num?)?.toInt() ?? 0;
    if (p != syncProtocolVersion) {
      throw ApiError(426, 'protocol', 'Protocolo $p; el servidor usa el $syncProtocolVersion. Actualiza la app o el servidor.');
    }
  }

  /// Sube cambios: cada fila se fusiona campo a campo con la del servidor y, si cambia, recibe un `seq` nuevo.
  Future<Response> _push(Request q, _Session s) async {
    final b = await _body(q);
    _checkProtocol(b);
    final raw = b['changes'];
    if (raw is! List) throw const FormatException('Falta «changes»');
    if (raw.length > maxBatch) throw const ApiError(413, 'too_many_changes', 'Máximo $maxBatch cambios por envío');
    final changes = [for (final c in raw) SyncChange.fromJson((c as Map).cast<String, dynamic>())];
    final rejected = <SyncRejection>[];
    var accepted = 0, changed = 0;
    final limit = now().add(maxClockAhead).millisecondsSinceEpoch;
    final perTable = <String, int>{};
    store.transaction(() {
      for (final c in changes) {
        if (c.table.isEmpty || c.table.length > 64 || c.id.isEmpty || c.id.length > 128) {
          rejected.add(SyncRejection(c.table, c.id, 'invalid'));
          continue;
        }
        if (c.row.clock.values.any((v) => Hlc.parse(v).millis > limit)) {
          rejected.add(SyncRejection(c.table, c.id, 'clock_ahead'));
          continue;
        }
        final reason = _canWrite(c, s.user.id);
        if (reason != null) {
          rejected.add(SyncRejection(c.table, c.id, reason));
          continue;
        }
        final merged = mergeRows(store.row(c.scope, c.table, c.id), c.row);
        if (merged.changed) {
          store.putRow(c.scope, c.table, c.id, merged.row, store.nextSeq());
          changed++;
          perTable[c.table] = (perTable[c.table] ?? 0) + 1;
        }
        accepted++;
      }
    });
    final note = _note(q)..parts.add('subida: ${changes.length} filas, $changed con cambios, ${rejected.length} rechazadas');
    if (log.isDebug) {
      if (perTable.isNotEmpty) note.debug.add('cambios por tabla: ${_counts(perTable)}');
      final reasons = <String, int>{};
      for (final r in rejected) {
        reasons['${r.table}/${r.reason}'] = (reasons['${r.table}/${r.reason}'] ?? 0) + 1;
      }
      if (reasons.isNotEmpty) note.debug.add('rechazos: ${_counts(reasons)}');
    }
    return _json({
      'accepted': accepted,
      'rejected': [for (final r in rejected) r.toJson()],
      'time': now().millisecondsSinceEpoch,
      'epoch': store.epoch,
    });
  }

  /// null si puede escribir; si no, el motivo.
  String? _canWrite(SyncChange c, String userId) {
    if (Scope.isUser(c.scope)) return Scope.idOf(c.scope) == userId ? null : 'forbidden';
    if (!Scope.isJar(c.scope)) return 'invalid';
    final jar = Scope.idOf(c.scope);
    final r = store.roleIn(jar, userId);
    if (r.role == null) {
      // Una hucha que nadie ha subido aún pasa a ser de quien sube su propia fila de `jars`.
      if (!r.exists && c.table == 'jars' && c.id == jar) {
        store.addMember(jar, userId, 'owner');
        return null;
      }
      return r.exists ? 'forbidden' : 'unknown_jar';
    }
    return r.role == 'viewer' ? 'read_only' : null;
  }

  /// Baja lo nuevo de cada alcance al que tiene acceso, desde el cursor que trae el dispositivo.
  Future<Response> _pull(Request q, _Session s) async {
    final b = await _body(q);
    _checkProtocol(b);
    final cursors = <String, int>{
      for (final e in ((b['cursors'] as Map?) ?? const {}).entries) e.key as String: (e.value as num).toInt(),
    };
    final limit = ((b['limit'] as num?)?.toInt() ?? 2000).clamp(1, 5000);
    final scopes = [Scope.user(s.user.id), for (final j in store.jarsOf(s.user.id)) Scope.jar(j.jarId)];
    final out = <SyncChange>[];
    final next = <String, int>{};
    var more = false;
    for (final sc in scopes) {
      final since = cursors[sc] ?? 0;
      final room = limit - out.length;
      if (room <= 0) {
        more = true;
        next[sc] = since;
        continue;
      }
      final got = store.changesSince(sc, since, room + 1);
      if (got.length > room) {
        more = true;
        got.removeLast();
      }
      out.addAll(got);
      next[sc] = got.isEmpty ? since : got.last.seq!;
    }
    final note = _note(q)..parts.add('bajada: ${out.length} filas de ${scopes.length} alcances${more ? ', hay más' : ''}');
    if (log.isDebug && out.isNotEmpty) {
      final perTable = <String, int>{};
      for (final c in out) {
        perTable[c.table] = (perTable[c.table] ?? 0) + 1;
      }
      note.debug.add('filas por tabla: ${_counts(perTable)}');
    }
    return _json({
      'epoch': store.epoch,
      'changes': [for (final c in out) c.toJson()],
      'cursors': next,
      'scopes': scopes,
      'more': more,
    });
  }

  // ───────────── Administración ─────────────

  /// Límites de un envío de registro: líneas y largo de cada una.
  static const maxLogLines = 2000, maxLogLine = 500;

  /// Una app manda su registro de depuración (anónimo) cuando hay errores, para verlo desde el servidor.
  Future<Response> _postLogs(Request q, _Session s) async {
    final b = await _body(q);
    final raw = b['lines'];
    if (raw is! List || raw.isEmpty) throw const ApiError(400, 'bad_request', 'Faltan las líneas');
    if (raw.length > maxLogLines) throw const ApiError(413, 'too_large');
    final lines = [for (final l in raw) l is String ? (l.length > maxLogLine ? l.substring(0, maxLogLine) : l) : '$l'];
    final errors = lines.where((l) => l.contains(' ERROR ')).length;
    store.addClientLog(s.device,
        appVersion: _str(b, 'app', max: 40, required: false), platform: _str(b, 'platform', max: 120, required: false), lines: lines, errors: errors);
    _note(q).parts.add('registro ${lines.length} líneas · $errors errores');
    return _json({'ok': true});
  }

  /// Para el panel de administración: resumen por dispositivo o los envíos de uno.
  Future<Response> _listLogs(Request q, _Session s) async {
    final device = q.url.queryParameters['device'];
    final limit = int.tryParse(q.url.queryParameters['limit'] ?? '') ?? 20;
    return _json(device == null
        ? {'devices': store.clientLogDevices()}
        : {'logs': store.clientLogs(deviceId: device, limit: limit.clamp(1, 200))});
  }

  Future<Response> _listUsers(Request q, _Session s) async => _json({
        'users': [for (final u in store.users()) u.toJson()],
      });

  Future<Response> _createUser(Request q, _Session s) async {
    final b = await _body(q);
    final u = _str(b, 'username', max: 64), p = _str(b, 'password', max: 1024);
    _checkUsername(u);
    _checkPassword(p);
    if (store.userByName(u) != null) throw const ApiError(409, 'username_taken');
    final id = newId();
    store.addUser(id, u, hasher.hash(p), admin: b['isAdmin'] == true, displayName: _str(b, 'displayName', max: 80, required: false));
    return _json({'user': store.userById(id)!.toJson()}, 201);
  }

  Future<Response> _editUser(Request q, _Session s, String id) async {
    final b = await _body(q);
    final u = store.userById(id);
    if (u == null) throw const ApiError(404, 'not_found');
    if (b['password'] is String) {
      _checkPassword(b['password'] as String);
      store.setPassword(id, hasher.hash(b['password'] as String));
    }
    if (b['disabled'] is bool) {
      if (id == s.user.id) throw const ApiError(400, 'self', 'No puedes desactivar tu propia cuenta');
      store.setDisabled(id, b['disabled'] as bool);
    }
    if (b['isAdmin'] is bool) {
      if (id == s.user.id && b['isAdmin'] == false) throw const ApiError(400, 'self', 'No puedes quitarte el administrador');
      store.db.execute('UPDATE users SET is_admin = ? WHERE id = ?', [b['isAdmin'] == true ? 1 : 0, id]);
    }
    return _json({'user': store.userById(id)!.toJson()});
  }
}

String _counts(Map<String, int> m) =>
    (m.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).map((e) => '${e.key} ${e.value}').join(', ');

extension on String {
  String characters(int max) => length <= max ? this : substring(0, max);
}
