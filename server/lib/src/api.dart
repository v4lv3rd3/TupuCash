import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import 'package:tupucash_core/tupucash_core.dart';

import 'admin_api.dart' show IpAllow;
import 'client_ip.dart';
import 'credentials.dart';
import 'inflation.dart';
import 'links.dart';
import 'static_site.dart';
import 'auth.dart';
import 'limits.dart';
import 'log.dart';
import 'settings.dart';
import 'store.dart';
import 'two_factor.dart';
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

  /// La inflación para las apps (`GET /api/inflation`); null = no se ofrece.
  final InflationService? inflation;

  /// El panel de administración: su puerto, quién entra y, tras un proxy, su dirección. Con esto `GET /api/me` da a
  /// los administradores el enlace al panel (`adminUrl`), solo si entran desde una red que el panel admite.
  final int? adminPort;
  final IpAllow adminAllow;
  final String? adminUrl;

  /// Si el servidor cifra (para el esquema de los enlaces).
  final bool tls;

  /// Hasta cuánto por delante de la hora del servidor se acepta el reloj de un cambio. Un dispositivo con la fecha
  /// adelantada ganaría siempre a los demás; sus cambios se rechazan (`clock_ahead`) hasta que corrija la hora.
  static const maxClockAhead = Duration(minutes: 10);
  final DateTime Function() now;

  /// Tope de cambios por petición.
  static const maxBatch = 1000;

  /// Tope de una fila (en JSON): ninguna fila de la app se acerca; evita que alguien llene la base con filas enormes.
  static const maxRowBytes = 64 * 1024;

  /// Tope de lo que se baja en una petición (aprox.): con más, se pide en varias.
  static const maxPullBytes = 16 * 1024 * 1024;

  /// Huchas que puede crear (ser propietario) una cuenta, y sesiones abiertas a la vez: al pasar, se cierra la más vieja.
  static const maxOwnedJars = 200, maxDevices = 50;

  /// Filas por alcance (una hucha o los ajustes de un usuario) e invitaciones vigentes por usuario: muy por encima de
  /// cualquier uso real, para que nadie con cuenta pueda llenar el disco.
  static const maxActiveInvites = 50;
  final int maxRowsPerScope;

  /// Carpeta del cliente web (la app en el navegador), servido en «/». Null: una página que dice que el servidor va.
  final String? clientWebDir;

  /// Contraseñas en un hilo aparte y como mucho dos a la vez.
  late final Passwords passwords = Passwords(hasher);

  /// Cómo entra cada cuenta (clave de entrar o contraseña; ver [Credentials]).
  late final Credentials credentials =
      Credentials(store, passwords, kdf: identical(hasher, PasswordHasher.fast) ? Kdf.fast : Kdf.standard);

  /// Altas por IP (con el registro abierto) y cambios de contraseña por cuenta: pocos por hora.
  final LoginLimiter signupLimiter = LoginLimiter(maxFailures: 10, window: const Duration(hours: 1));

  /// Desde dónde se puede crear la primera cuenta (administrador): solo la red de casa, para que nadie de fuera se
  /// adelante con un servidor recién instalado y expuesto a internet.
  final IpAllow setupAllow;

  /// Proxies de los que se cree `X-Forwarded-For` (por defecto ninguno).
  final IpAllow trustedProxies;

  /// [openRegistration]: fijado al arrancar (línea de órdenes o entorno); sin él, lo decide el ajuste del panel.
  Api(this.store,
      {this.hasher = const PasswordHasher(),
      LoginLimiter? limiter,
      bool? openRegistration,
      ServerSettings? settings,
      ServerLog? log,
      IpAllow? setupAllow,
      IpAllow? trustedProxies,
      this.maxRowsPerScope = 1000000,
      this.clientWebDir,
      this.inflation,
      this.adminPort,
      IpAllow? adminAllow,
      this.adminUrl,
      this.tls = true,
      DateTime Function()? now})
      : limiter = limiter ?? LoginLimiter(),
        setupAllow = setupAllow ?? IpAllow.parse('private'),
        trustedProxies = trustedProxies ?? IpAllow.parse('off'),
        settings = settings ??
            ServerSettings(store, fixed: {if (openRegistration != null) 'registration': openRegistration ? '1' : '0'}),
        log = log ?? ServerLog(level: LogLevel.off),
        adminAllow = adminAllow ?? IpAllow.parse('off'),
        now = now ?? DateTime.now;

  Handler get handler {
    final r = Router(notFoundHandler: _web)
      ..get('/api/info', _info)
      ..post('/api/auth/setup', _setup)
      ..post('/api/auth/register', _register)
      ..post('/api/auth/prelogin', _prelogin)
      ..post('/api/auth/login', _login)
      ..post('/api/auth/logout', _authed(_logout))
      ..get('/api/me', _authed(_me))
      ..get('/api/me/keys', _authed(_keys))
      ..put('/api/me/keys', _authed(_putUserKeys))
      ..put('/api/me/pubkey', _authed(_putUserPub))
      ..put('/api/jars/<jar>/key', (Request q, String jar) => _authed((q, s) => _putJarKey(q, s, jar))(q))
      ..delete('/api/jars/<jar>/key', (Request q, String jar) => _authed((q, s) => _deleteJarKey(q, s, jar))(q))
      ..post('/api/me/password', _authed(_password))
      ..post('/api/me/2fa/setup', _authed(_twoFactorSetup))
      ..post('/api/me/2fa/enable', _authed(_twoFactorEnable))
      ..post('/api/me/2fa/disable', _authed(_twoFactorDisable))
      ..post('/api/me/2fa/skip', _authed(_twoFactorSkip))
      ..post('/api/auth/verify', _authed(_verify))
      ..delete('/api/me/devices/<id>', (Request q, String id) => _authed((q, s) => _revoke(q, s, id))(q))
      ..post('/api/sync/push', _authed(_push))
      ..post('/api/sync/pull', _authed(_pull))
      ..post('/api/logs', _authed(_postLogs))
      ..post('/api/perf', _authed(_postPerf))
      ..get('/api/inflation', _authed(_inflation))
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
    return const Pipeline()
        .addMiddleware(maxInFlight(256))
        .addMiddleware(ClientIp.middleware(trustedProxies))
        .addMiddleware(_access)
        .addMiddleware(_errors)
        .addMiddleware(_headers)
        .addHandler(r.call);
  }

  // ───────────── Infraestructura ─────────────

  /// Una línea por petición: método, ruta, resultado, tiempo, usuario y dispositivo (cortos) y lo que añada cada una.
  Middleware get _access => (inner) => (q) async {
        if (log.level == LogLevel.off) return inner(q);
        final note = RequestNote();
        final sw = Stopwatch()..start();
        final r = await inner(q.change(context: {'tupu.note': note}));
        // Los ficheros del cliente web (fuentes, scripts…) no se apuntan si van bien: llenarían el registro.
        if (!q.url.path.startsWith('api/') && r.statusCode < 400) return r;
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
        } catch (e) {
          // Sin detalles hacia fuera.
          stderr.writeln('Error atendiendo ${q.method} /${q.url.path}: $e');
          return _json({'error': 'internal'}, 500);
        }
      };

  static Middleware get _headers => (inner) => (q) async {
        final r = await inner(q);
        final api = q.url.path.startsWith('api/');
        return r.change(headers: {
          'x-content-type-options': 'nosniff',
          'referrer-policy': 'no-referrer',
          if (api) 'cache-control': 'no-store',
          // El cliente web: solo lo suyo (nada de terceros) y sin que otra web lo meta en un marco.
          if (!api) ...{
            'x-frame-options': 'DENY',
            'content-security-policy': "default-src 'self'; script-src 'self' 'wasm-unsafe-eval'; style-src 'self' 'unsafe-inline'; "
                "img-src 'self' data: blob:; font-src 'self' data:; connect-src 'self' blob:; worker-src 'self' blob:; "
                "manifest-src 'self'; frame-ancestors 'none'; base-uri 'self'; form-action 'self'",
            'cross-origin-opener-policy': 'same-origin',
            // Sin «Cross-Origin-Embedder-Policy»: bloqueaba los marcos de las extensiones (el menú de autorrelleno de
            // Bitwarden salía pero no rellenaba) y la base del navegador va en IndexedDB, que no lo necesita.
            'cross-origin-resource-policy': 'same-origin',
            'permissions-policy': 'camera=(), microphone=(), geolocation=(), payment=()',
          },
          if (q.requestedUri.scheme == 'https') 'strict-transport-security': 'max-age=31536000',
        });
      };

  static Response _json(Object body, [int status = 200]) =>
      Response(status, body: jsonEncode(body), headers: {'content-type': 'application/json; charset=utf-8'});

  static Future<Map<String, dynamic>> _body(Request q, [BodyLimit limit = BodyLimit.normal]) async {
    final raw = await readBody(q, limit);
    if (raw.isEmpty) return {};
    final v = jsonDecode(utf8.decode(raw));
    if (v is! Map<String, dynamic>) throw const FormatException('Se esperaba un objeto JSON');
    return v;
  }

  static String _ip(Request q) => ClientIp.text(q);

  Handler _authed(Future<Response> Function(Request, _Session) f) => (q) async {
        final h = q.headers['authorization'] ?? '';
        if (!h.startsWith('Bearer ') || h.length > 200) throw const ApiError(401, 'unauthorized');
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

  late final StaticSite _client = StaticSite(clientWebDir, missing: '');

  /// Lo que no es de la API: el cliente web (o, sin él, una página que dice que el servidor funciona).
  Response _web(Request q) {
    // Ni la API ni el panel (que va en su propio puerto) caen en la web.
    final p = q.url.path;
    if (p == 'api' || p.startsWith('api/') || p == 'admin' || p.startsWith('admin/')) return _json({'error': 'not_found'}, 404);
    if (q.method != 'GET' && q.method != 'HEAD') return Response.notFound('');
    return _client.available ? _client.serve(q) : _home(q);
  }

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
    while (store.activeDevices(u.id) >= maxDevices) {
      store.revokeOldestDevice(u.id);
    }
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
    if (store.userCount() > 0) throw const ApiError(409, 'already_setup');
    final ip = ClientIp.of(q);
    if (ip != null && !setupAllow.allows(ip)) {
      throw const ApiError(403, 'setup_local_only',
          'La primera cuenta se crea desde la red de casa (o con «tupucash-server user add <nombre> --admin»)');
    }
    final b = await _body(q, BodyLimit.public);
    final u = _str(b, 'username', max: 64);
    _checkUsername(u);
    final cred = await _newCredential(u, b);
    final user = store.transaction(() {
      if (store.userCount() > 0) throw const ApiError(409, 'already_setup');
      final id = newId();
      store.addUser(id, u, cred.hash, admin: true, displayName: _str(b, 'displayName', max: 80, required: false), kdf: (salt: cred.salt, kdf: cred.kdf));
      return store.userById(id)!;
    });
    final d = _device(b);
    return _json(_session(user, d.name, d.platform), 201);
  }

  /// Darse de alta: con el registro abierto o con un código de invitación de alta (que puede traer una hucha).
  Future<Response> _register(Request q) async {
    final ipKey = ['signup:${_ip(q)}'];
    if (signupLimiter.blocked(ipKey) || limiter.blocked(['ip:${_ip(q)}'])) {
      throw const ApiError(429, 'too_many_attempts', 'Demasiados intentos; espera un rato');
    }
    final b = await _body(q, BodyLimit.public);
    final code = _str(b, 'invite', max: 40, required: false);
    final invite = code.isEmpty ? null : store.validInvite(code);
    if (code.isNotEmpty && (invite == null || invite.kind != 'signup')) {
      // Probar códigos cuenta como intento fallido de entrar.
      limiter.fail(['ip:${_ip(q)}']);
      throw const ApiError(403, 'bad_invite');
    }
    if (invite == null && !openRegistration) throw const ApiError(403, 'registration_closed');
    final u = _str(b, 'username', max: 64);
    _checkUsername(u);
    signupLimiter.fail(ipKey);
    final cred = await _newCredential(u, b);
    final id = newId();
    store.transaction(() {
      if (store.userByName(u) != null) throw const ApiError(409, 'username_taken');
      store.addUser(id, u, cred.hash, displayName: _str(b, 'displayName', max: 80, required: false), kdf: (salt: cred.salt, kdf: cred.kdf));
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

  /// Antes de entrar: la sal y los parámetros con los que la app saca su clave de la contraseña (la de una cuenta que no
  /// existe sale igual de creíble).
  Future<Response> _prelogin(Request q) async {
    final b = await _body(q, BodyLimit.public);
    return _json(credentials.prelogin(_str(b, 'username', max: 64)));
  }

  /// La credencial de una cuenta nueva: la clave de entrar (la app; la contraseña ya la comprobó ella) o la contraseña.
  Future<({String hash, Uint8List salt, Kdf kdf})> _newCredential(String username, Map<String, dynamic> b) async {
    final c = Credentials.fromBody(b);
    if (c.authKey == null) _checkPassword(c.password ?? '');
    final r = await credentials.forNew(username, authKey: c.authKey, password: c.password);
    if (r == null) throw const ApiError(400, 'bad_request', 'Falta la contraseña');
    return r;
  }

  Future<Response> _login(Request q) async {
    final b = await _body(q, BodyLimit.public);
    final u = _str(b, 'username', max: 64);
    final cred = Credentials.fromBody(b);
    if (cred.authKey == null && cred.password == null) throw const ApiError(400, 'bad_request', 'Falta la contraseña');
    final keys = ['u:${u.toLowerCase()}', 'ip:${_ip(q)}'];
    if (limiter.blocked(keys)) {
      _note(q).parts.add('bloqueado por demasiados intentos ip=${_ip(q)}');
      throw const ApiError(429, 'too_many_attempts', 'Demasiados intentos; espera unos minutos');
    }
    final user = store.userByName(u);
    // Con la clave de entrar (la app) o la contraseña (la web); sin usuario también se calcula un hash, para no delatar
    // qué usuarios existen por el tiempo de respuesta.
    final ok = await credentials.check(user, authKey: cred.authKey, password: cred.password);
    if (!ok || user == null || user.disabledAt != null) {
      limiter.fail(keys);
      _note(q).parts.add('acceso fallido ip=${_ip(q)}');
      throw const ApiError(401, 'bad_credentials');
    }
    // Segundo paso (si lo tiene): sin código se pide; un código malo cuenta como intento fallido.
    try {
      twoFactor.check(user.id, b['otp'] is String ? b['otp'] as String : null);
    } on ApiError catch (e) {
      if (e.code == 'bad_otp') {
        limiter.fail(keys);
        _note(q).parts.add('código de verificación fallido ip=${_ip(q)}');
      }
      rethrow;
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

  late final TwoFactorFlows twoFactor = TwoFactorFlows(store, now);

  // ───────────── Con sesión ─────────────

  Future<Response> _logout(Request q, _Session s) async {
    store.revokeDevice(s.device.id);
    return _json({'ok': true});
  }

  Future<Response> _me(Request q, _Session s) async => _json({
        'user': s.user.toJson(),
        'adminUrl': ?_adminLink(q, s),
        'deviceId': s.device.id,
        'devices': [for (final d in store.devicesOf(s.user.id)) d.toJson()],
        'jars': [
          for (final j in store.jarsOf(s.user.id))
            {'id': j.jarId, 'role': j.role, 'members': [for (final m in store.membersOf(j.jarId)) _memberJson(m)]},
        ],
      });

  /// La serie del IPC (la pide el servidor al INE si toca). 503 si aún no hay.
  Future<Response> _inflation(Request q, _Session s) async {
    final series = await inflation?.get();
    if (series == null) return _json({'error': 'unavailable'}, 503);
    return _json({'series': series.toJson()});
  }

  /// El enlace al panel para un administrador, si el panel está encendido y le dejaría entrar desde aquí.
  String? _adminLink(Request q, _Session s) {
    final port = adminPort;
    if (!s.user.isAdmin || port == null || adminAllow.off) return null;
    // Sin información de conexión, como hace el panel: local.
    final ip = ClientIp.of(q) ?? InternetAddress.loopbackIPv4;
    if (!adminAllow.allows(ip)) return null;
    return sameHostUrl(q, port, override: adminUrl, tls: tls);
  }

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

  // ───────────── Cifrado de extremo a extremo: claves envueltas (el servidor las guarda, no las puede abrir) ─────────────

  static const maxKeyBytes = 16 * 1024;

  /// La clave de la cuenta (envuelta con la contraseña y con la de recuperación) y las de sus huchas cifradas.
  Future<Response> _keys(Request q, _Session s) async {
    final uk = store.userKeys(s.user.id);
    final jars = store.jarKeysOf(s.user.id);
    return _json({
      'user': uk == null ? null : jsonDecode(uk),
      'jars': {for (final e in jars.entries) e.key: jsonDecode(e.value)},
      // Quién está en cada una de sus huchas y las claves públicas de todos (para pasarse la clave de las compartidas).
      'members': {for (final j in store.jarsOf(s.user.id)) j.jarId: [for (final m in store.membersOf(j.jarId)) m.userId]},
      'pubs': {for (final e in store.pubsNear(s.user.id).entries) e.key: jsonDecode(e.value)},
    });
  }

  static String _keyData(Map<String, dynamic> b) {
    final d = b['data'];
    if (d is! Map) throw const ApiError(400, 'bad_request', 'Falta «data»');
    final j = jsonEncode(d);
    if (j.length > maxKeyBytes) throw const ApiError(413, 'too_large');
    return j;
  }

  Future<Response> _putUserKeys(Request q, _Session s) async {
    store.setUserKeys(s.user.id, _keyData(await _body(q)));
    _note(q).parts.add('clave de la cuenta guardada (envuelta)');
    return _json({'ok': true});
  }

  /// La clave pública de la cuenta (X25519 y ML-KEM-768, en base64): con ella los demás miembros le pasan la clave de
  /// una hucha compartida cifrada.
  Future<Response> _putUserPub(Request q, _Session s) async {
    final b = await _body(q);
    final d = b['data'];
    if (d is! Map || d['x'] is! String || d['k'] is! String) throw const ApiError(400, 'bad_request', 'Falta la clave pública');
    final j = jsonEncode({'x': d['x'], 'k': d['k']});
    if (j.length > 4096) throw const ApiError(413, 'too_large');
    store.setUserPub(s.user.id, j);
    return _json({'ok': true});
  }

  /// Cifrar una hucha (o cambiar su clave, o dar la clave a un miembro nuevo): solo su propietario.
  /// Una hucha que aún no se ha subido pasa a ser suya (como al subir su primera fila).
  Future<Response> _putJarKey(Request q, _Session s, String jar) async {
    final b = await _body(q);
    final data = _keyData(b);
    final r = store.roleIn(jar, s.user.id);
    if (r.role == null) {
      if (r.exists) throw const ApiError(403, 'forbidden');
      if (jar.length > 128 || store.ownedJars(s.user.id) >= maxOwnedJars) throw const ApiError(429, 'quota');
      store.addMember(jar, s.user.id, 'owner');
    } else if (r.role != 'owner') {
      throw const ApiError(403, 'forbidden');
    }
    store.setJarKey(jar, data, s.user.id);
    _note(q).parts.add('hucha cifrada');
    return _json({'ok': true});
  }

  /// Dejar de cifrar una hucha (la app ya ha vuelto a subir sus filas sin cifrar).
  Future<Response> _deleteJarKey(Request q, _Session s, String jar) async {
    _ownerOnly(jar, s);
    store.deleteJarKey(jar);
    _note(q).parts.add('hucha sin cifrar');
    return _json({'ok': true});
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
    if (store.activeInvites(s.user.id) >= maxActiveInvites) {
      throw const ApiError(429, 'quota', 'Demasiadas invitaciones sin usar: anula alguna antes de crear otra');
    }
    final inv = store.createInvite(kind: kind, jarId: jar.isEmpty ? null : jar, role: role, createdBy: s.user.id, valid: settings.inviteValid);
    _note(q).parts.add('invitación creada ($kind)');
    return _json({'code': inv.code, 'expiresAt': inv.expiresAt}, 201);
  }

  /// Usar un código para entrar en una hucha (ya con sesión).
  Future<Response> _redeem(Request q, _Session s) async {
    final keys = ['inv:${s.user.id}', 'ip:${_ip(q)}'];
    if (limiter.blocked(keys)) throw const ApiError(429, 'too_many_attempts', 'Demasiados intentos; espera unos minutos');
    final b = await _body(q);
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

  /// Cambiar la contraseña: con la actual (con tope de intentos, por si alguien tiene el móvil) y cerrando las sesiones
  /// de los demás dispositivos.
  Future<Response> _password(Request q, _Session s) async {
    final keys = ['pw:${s.user.id}'];
    if (limiter.blocked(keys)) throw const ApiError(429, 'too_many_attempts', 'Demasiados intentos; espera unos minutos');
    final b = await _body(q, BodyLimit.public);
    final old = Credentials.fromBody(b, keyField: 'oldAuthKey', passwordField: 'old');
    final neu = Credentials.fromBody(b, keyField: 'newAuthKey', passwordField: 'new');
    if (!await credentials.check(s.user, authKey: old.authKey, password: old.password)) {
      limiter.fail(keys);
      throw const ApiError(403, 'bad_credentials');
    }
    limiter.success(keys);
    if (neu.authKey == null) _checkPassword(neu.password ?? '');
    // La clave nueva sale con la misma sal (la app ya la ha calculado así).
    if (!await credentials.set(s.user.id, s.user.username, authKey: neu.authKey, password: neu.password)) {
      throw const ApiError(400, 'bad_request', 'Falta la contraseña nueva');
    }
    store.revokeSessionsOf(s.user.id, exceptDevice: s.device.id);
    _note(q).parts.add('contraseña cambiada; cerradas las demás sesiones');
    return _json({'ok': true});
  }

  // ───────────── Verificación en dos pasos ─────────────

  /// La contraseña de la sesión, para lo que cambia la seguridad de la cuenta (con los límites de cambiar la contraseña).
  Future<void> _checkOwnPassword(Map<String, dynamic> b, _Session s) async {
    final keys = ['pw:${s.user.id}'];
    if (limiter.blocked(keys)) throw const ApiError(429, 'too_many_attempts', 'Demasiados intentos; espera unos minutos');
    final c = Credentials.fromBody(b);
    if (!await credentials.check(s.user, authKey: c.authKey, password: c.password)) {
      limiter.fail(keys);
      throw const ApiError(403, 'bad_credentials');
    }
    limiter.success(keys);
  }

  Future<Response> _twoFactorSetup(Request q, _Session s) async {
    await _checkOwnPassword(await _body(q, BodyLimit.public), s);
    if (store.twoFactorOf(s.user.id).enabled) throw const ApiError(409, 'already_enabled');
    return _json(twoFactor.setup(s.user));
  }

  Future<Response> _twoFactorEnable(Request q, _Session s) async {
    final b = await _body(q, BodyLimit.public);
    final keys = ['otp:${s.user.id}'];
    if (limiter.blocked(keys)) throw const ApiError(429, 'too_many_attempts', 'Demasiados intentos; espera unos minutos');
    try {
      final r = twoFactor.enable(s.user, _str(b, 'code', max: 16));
      limiter.success(keys);
      // Como al cambiar la contraseña: las demás sesiones (otros dispositivos, el panel) se cierran, por si alguna era
      // de quien no debía.
      store.revokeSessionsOf(s.user.id, exceptDevice: s.device.id);
      _note(q).parts.add('verificación en dos pasos activada; cerradas las demás sesiones');
      return _json(r);
    } on ApiError catch (e) {
      if (e.code == 'bad_otp') limiter.fail(keys);
      rethrow;
    }
  }

  Future<Response> _twoFactorDisable(Request q, _Session s) async {
    final b = await _body(q, BodyLimit.public);
    await _checkOwnPassword(b, s);
    final keys = ['otp:${s.user.id}'];
    if (limiter.blocked(keys)) throw const ApiError(429, 'too_many_attempts', 'Demasiados intentos; espera unos minutos');
    try {
      twoFactor.check(s.user.id, b['otp'] is String ? b['otp'] as String : null);
    } on ApiError catch (e) {
      if (e.code == 'bad_otp') limiter.fail(keys);
      rethrow;
    }
    store.disableTotp(s.user.id);
    _note(q).parts.add('verificación en dos pasos quitada');
    return _json({'ok': true});
  }

  /// Un administrador dice «ahora no» a activarla (no se le vuelve a ofrecer).
  Future<Response> _twoFactorSkip(Request q, _Session s) async {
    store.setTotpSkipped(s.user.id, true);
    return _json({'ok': true});
  }

  /// Comprobar la contraseña de la sesión abierta (desbloquear el cliente web tras un rato sin usarlo). Cuenta para los
  /// mismos límites que entrar; si se agotan los intentos, esta sesión se cierra (quien tenga el navegador ya no la
  /// puede seguir usando para probar contraseñas).
  Future<Response> _verify(Request q, _Session s) async {
    final dev = ['dev:${s.device.id}'];
    final keys = ['u:${s.user.username.toLowerCase()}', 'ip:${_ip(q)}', ...dev];
    // Solo los fallos de ESTA sesión la cierran (los de otros con el mismo nombre solo hacen esperar).
    if (limiter.blocked(dev)) return _revokeLocked(q, s);
    if (limiter.blocked(keys)) throw const ApiError(429, 'too_many_attempts', 'Demasiados intentos; espera unos minutos');
    final b = await _body(q, BodyLimit.public);
    final c = Credentials.fromBody(b);
    if (!await credentials.check(s.user, authKey: c.authKey, password: c.password)) {
      limiter.fail(keys);
      _note(q).parts.add('desbloqueo fallido');
      if (limiter.blocked(dev)) return _revokeLocked(q, s);
      throw const ApiError(403, 'bad_credentials');
    }
    limiter.success(keys);
    return _json({'ok': true});
  }

  Response _revokeLocked(Request q, _Session s) {
    store.revokeDevice(s.device.id);
    _note(q).parts.add('desbloqueo: demasiados intentos, sesión cerrada');
    throw const ApiError(429, 'too_many_attempts', 'Demasiados intentos: la sesión se ha cerrado');
  }

  Future<Response> _revoke(Request q, _Session s, String id) async {
    if (!store.devicesOf(s.user.id).any((d) => d.id == id)) throw const ApiError(404, 'not_found');
    store.revokeDevice(id);
    return _json({'ok': true});
  }

  void _checkProtocol(Map<String, dynamic> b, _Session s) {
    final p = (b['protocol'] as num?)?.toInt() ?? 0;
    if (p < minSyncProtocolVersion || p > syncProtocolVersion) {
      throw ApiError(426, 'protocol', 'Protocolo $p; el servidor usa el $syncProtocolVersion. Actualiza la app o el servidor.');
    }
    // Una app de antes no sabe de huchas cifradas: escribiría lo cifrado tal cual. Se le pide que se actualice (lo que
    // tenga pendiente se queda en su cola).
    if (p < 2 && store.hasEncryptedJars(s.user.id)) {
      throw const ApiError(426, 'protocol', 'Tienes huchas cifradas: actualiza la app para sincronizarlas.');
    }
  }

  /// Sube cambios: cada fila se fusiona campo a campo con la del servidor y, si cambia, recibe un `seq` nuevo.
  Future<Response> _push(Request q, _Session s) async {
    final b = await _body(q, BodyLimit.sync);
    _checkProtocol(b, s);
    final raw = b['changes'];
    if (raw is! List) throw const FormatException('Falta «changes»');
    if (raw.length > maxBatch) throw const ApiError(413, 'too_many_changes', 'Máximo $maxBatch cambios por envío');
    final rejected = <SyncRejection>[];
    final changes = <SyncChange>[];
    for (final c in raw) {
      final m = (c as Map).cast<String, dynamic>();
      final change = SyncChange.fromJson(m);
      if (jsonEncode(m).length > maxRowBytes) {
        rejected.add(SyncRejection(change.table, change.id, 'too_large'));
        continue;
      }
      changes.add(change);
    }
    var accepted = 0, changed = 0;
    final limit = now().add(maxClockAhead).millisecondsSinceEpoch;
    final perTable = <String, int>{}, rowsIn = <String, int>{};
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
        final existing = store.row(c.scope, c.table, c.id);
        // Una fila nueva de una hucha tiene que decir de cuál es (si no, nadie podría guardarla).
        if (existing == null && Scope.isJar(c.scope) && c.table != 'jars' && c.row.data['jar_id'] != Scope.idOf(c.scope)) {
          rejected.add(SyncRejection(c.table, c.id, 'invalid'));
          continue;
        }
        if (existing == null) {
          final n = rowsIn[c.scope] ??= store.scopeRowCount(c.scope);
          if (n >= maxRowsPerScope) {
            rejected.add(SyncRejection(c.table, c.id, 'quota'));
            continue;
          }
          rowsIn[c.scope] = n + 1;
        }
        final merged = mergeRows(existing, c.row);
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
    // Cada fila va en el alcance de su hucha: una que diga ser de otra (o una fila de `jars` con otro id) se rechaza,
    // para que nadie meta filas ajenas en la copia de los demás miembros.
    if (c.table == 'jars' ? c.id != jar : (c.row.data.containsKey('jar_id') && c.row.data['jar_id'] != jar)) return 'invalid';
    // En una hucha cifrada todo va cifrado (salvo lo que el servidor necesita): un cliente con un fallo no puede dejar
    // datos a la vista.
    if (store.isEncrypted(jar) &&
        c.row.data.entries.any((e) => !E2e.plainFields.contains(e.key) && !E2e.isSealed(e.value))) {
      return 'not_encrypted';
    }
    final r = store.roleIn(jar, userId);
    if (r.role == null) {
      // Una hucha que nadie ha subido aún pasa a ser de quien sube su propia fila de `jars`.
      if (!r.exists && c.table == 'jars' && c.id == jar) {
        if (jar.length > 128 || store.ownedJars(userId) >= maxOwnedJars) return 'quota';
        store.addMember(jar, userId, 'owner');
        return null;
      }
      return r.exists ? 'forbidden' : 'unknown_jar';
    }
    return r.role == 'viewer' ? 'read_only' : null;
  }

  /// Baja lo nuevo de cada alcance al que tiene acceso, desde el cursor que trae el dispositivo.
  Future<Response> _pull(Request q, _Session s) async {
    final b = await _body(q, BodyLimit.sync);
    _checkProtocol(b, s);
    final cursors = <String, int>{
      for (final e in ((b['cursors'] as Map?) ?? const {}).entries) e.key as String: (e.value as num).toInt(),
    };
    final limit = ((b['limit'] as num?)?.toInt() ?? 2000).clamp(1, 5000);
    final scopes = [Scope.user(s.user.id), for (final j in store.jarsOf(s.user.id)) Scope.jar(j.jarId)];
    // Huchas cifradas que este dispositivo aún no puede abrir: no se le mandan (ni avanza su cursor) hasta que pueda.
    final skip = {for (final x in (b['skip'] as List?) ?? const []) if (x is String) x};
    final out = <SyncChange>[];
    final next = <String, int>{};
    var more = false, bytes = 0;
    for (final sc in scopes) {
      final since = cursors[sc] ?? 0;
      if (skip.contains(sc)) {
        next[sc] = since;
        continue;
      }
      final room = limit - out.length;
      if (room <= 0 || bytes >= maxPullBytes) {
        more = true;
        next[sc] = since;
        continue;
      }
      final page = store.changesPage(sc, since, room, maxPullBytes - bytes);
      if (page.more) more = true;
      bytes += page.bytes;
      out.addAll(page.changes);
      next[sc] = page.changes.isEmpty ? since : page.changes.last.seq!;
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
    final b = await _body(q, BodyLimit.sync);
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

  /// Resúmenes de «Medir el rendimiento» por envío y tamaño de cada uno (JSON) como mucho.
  static const maxPerfReports = 60, maxPerfReport = 64 * 1024;

  /// Los resúmenes de rendimiento de un dispositivo (anónimos: tiempos, fotogramas, memoria). Se guardan tal cual
  /// (cada uno, un objeto JSON con tope) para verlos en el panel.
  Future<Response> _postPerf(Request q, _Session s) async {
    final b = await _body(q, BodyLimit.normal);
    final raw = b['reports'];
    if (raw is! List || raw.isEmpty) throw const ApiError(400, 'bad_request', 'Faltan los resúmenes');
    if (raw.length > maxPerfReports) throw const ApiError(413, 'too_large');
    final reports = <String>[];
    for (final r in raw) {
      if (r is! Map) throw const ApiError(400, 'bad_request', 'Cada resumen es un objeto');
      final json = jsonEncode(r);
      if (json.length > maxPerfReport) throw const ApiError(413, 'too_large');
      reports.add(json);
    }
    store.addPerfReports(s.device,
        appVersion: _str(b, 'app', max: 40, required: false), platform: _str(b, 'platform', max: 120, required: false), reports: reports);
    _note(q).parts.add('rendimiento ${reports.length} resúmenes');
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
    final cred = (await credentials.forNew(u, password: p))!;
    store.addUser(id, u, cred.hash,
        admin: b['isAdmin'] == true, displayName: _str(b, 'displayName', max: 80, required: false), kdf: (salt: cred.salt, kdf: cred.kdf));
    return _json({'user': store.userById(id)!.toJson()}, 201);
  }

  Future<Response> _editUser(Request q, _Session s, String id) async {
    final b = await _body(q);
    final u = store.userById(id);
    if (u == null) throw const ApiError(404, 'not_found');
    if (b['password'] is String) {
      _checkPassword(b['password'] as String);
      await credentials.set(id, u.username, password: b['password'] as String, newSalt: true);
      // Contraseña nueva: fuera las sesiones abiertas con la anterior (salvo este dispositivo, si es la propia).
      store.revokeSessionsOf(id, exceptDevice: id == s.user.id ? s.device.id : null);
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
