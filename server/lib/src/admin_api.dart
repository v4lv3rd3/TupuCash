import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import 'api.dart' show ApiError;
import 'auth.dart';
import 'credentials.dart';
import 'limits.dart';
import 'update.dart';
import 'backup.dart';
import 'links.dart';
import 'log.dart';
import 'settings.dart';
import 'client_ip.dart';
import 'static_site.dart';
import 'store.dart';
import 'two_factor.dart';
import 'version.dart';

/// Quién puede entrar al panel según su IP: `private` (red de casa), `any`, `off` o una lista de IPs y rangos CIDR.
class IpAllow {
  final bool off, any;
  final List<(List<int>, int)> _nets;
  IpAllow._(this.off, this.any, this._nets);

  static const _private = ['127.0.0.0/8', '10.0.0.0/8', '172.16.0.0/12', '192.168.0.0/16', '169.254.0.0/16', '::1/128', 'fc00::/7', 'fe80::/10'];

  factory IpAllow.parse(String spec) {
    final s = spec.trim().toLowerCase();
    if (s == 'off' || s == 'no' || s == 'none') return IpAllow._(true, false, const []);
    if (s == 'any' || s == 'all' || s == '*') return IpAllow._(false, true, const []);
    final items = [for (final p in s.split(',')) p.trim()].where((p) => p.isNotEmpty).expand((p) => p == 'private' ? _private : [p]);
    return IpAllow._(false, false, [for (final i in items) _cidr(i)]);
  }

  static (List<int>, int) _cidr(String s) {
    final parts = s.split('/');
    final addr = InternetAddress.tryParse(parts[0]) ?? (throw FormatException('IP no válida en la lista del panel: $s'));
    final bits = addr.rawAddress.length * 8;
    final len = parts.length > 1 ? int.tryParse(parts[1]) ?? -1 : bits;
    if (len < 0 || len > bits) throw FormatException('Rango no válido en la lista del panel: $s');
    return (addr.rawAddress, len);
  }

  bool allows(InternetAddress a) {
    if (off) return false;
    if (any) return true;
    var raw = a.rawAddress;
    // IPv4 dentro de IPv6 (::ffff:192.168.1.10).
    if (raw.length == 16 && raw.take(10).every((b) => b == 0) && raw[10] == 0xff && raw[11] == 0xff) raw = raw.sublist(12);
    for (final (net, len) in _nets) {
      if (net.length != raw.length) continue;
      var ok = true;
      for (var i = 0; i < len; i++) {
        final byte = i ~/ 8, bit = 7 - i % 8;
        if ((net[byte] >> bit & 1) != (raw[byte] >> bit & 1)) {
          ok = false;
          break;
        }
      }
      if (ok) return true;
    }
    return false;
  }
}

typedef _Admin = User;

/// API y web del panel de administración, en su propio puerto. Sesión en una cookie (`HttpOnly`, `SameSite=Strict`) y
/// una cabecera propia obligatoria en todo lo que cambia algo (otra web no puede mandarla sin permiso CORS).
class AdminApi {
  final Store store;
  final ServerSettings settings;
  final Backups backups;

  /// Comprobar versiones nuevas y pedir la actualización (null: sin esa función, p. ej. en tests).
  final UpdateChecker? updates;
  final PasswordHasher hasher;
  final LoginLimiter limiter;
  final ServerLog log;
  final IpAllow allow;

  /// Proxies de los que se cree `X-Forwarded-For` y `X-Forwarded-Proto` (por defecto ninguno).
  final IpAllow trustedProxies;

  /// Carpeta con la web del panel (Flutter web compilado); sin ella se enseña un aviso.
  final String? webDir;
  final String dataDir;

  /// Si la cookie lleva `Secure` (con HTTPS).
  final bool secureCookie;
  final DateTime startedAt = DateTime.now();

  static const sessionLength = Duration(hours: 12);

  /// Tope de una copia subida.
  static const maxUpload = 1024 * 1024 * 1024;

  /// Contraseñas en un hilo aparte y como mucho dos a la vez.
  late final Passwords passwords = Passwords(hasher);
  late final Credentials credentials =
      Credentials(store, passwords, kdf: identical(hasher, PasswordHasher.fast) ? Kdf.fast : Kdf.standard);
  static const cookieName = 'tupu_admin';
  static const csrfHeader = 'x-tupucash-admin';

  /// El cliente web: su puerto (null = el servidor no lo sirve) y, tras un proxy, su dirección.
  final int? clientPort;
  final String? clientUrl;

  AdminApi(this.store,
      {required this.settings,
      required this.backups,
      this.updates,
      required this.dataDir,
      this.webDir,
      this.hasher = const PasswordHasher(),
      LoginLimiter? limiter,
      ServerLog? log,
      IpAllow? allow,
      IpAllow? trustedProxies,
      this.clientPort,
      this.clientUrl,
      this.secureCookie = true})
      : limiter = limiter ?? LoginLimiter(),
        log = log ?? ServerLog(level: LogLevel.off),
        allow = allow ?? IpAllow.parse('private'),
        trustedProxies = trustedProxies ?? IpAllow.parse('off');

  Handler get handler {
    final r = Router()
      ..post('/admin/api/login', _login)
      ..post('/admin/api/logout', _logout)
      ..get('/admin/api/session', _a((q, a) async => _json({
            'user': a.toJson(),
            'accent': store.adminAccent(a.id),
            // Enlace al cliente web (la misma dirección con su puerto), si el servidor lo sirve.
            if (clientPort != null) 'clientUrl': ?sameHostUrl(q, clientPort!, override: clientUrl, tls: secureCookie),
          })))
      ..put('/admin/api/me/accent', _a(_setAccent))
      ..post('/admin/api/me/2fa/setup', _a(_twoFactorSetup))
      ..post('/admin/api/me/2fa/enable', _a(_twoFactorEnable))
      ..post('/admin/api/me/2fa/disable', _a(_twoFactorDisable))
      ..post('/admin/api/me/2fa/skip', _a((q, a) async {
            _csrf(q);
            store.setTotpSkipped(a.id, true);
            return _json({'ok': true});
          }))
      ..delete('/admin/api/users/<id>/2fa', (Request q, String id) => _a((q, a) => _removeTwoFactor(q, a, id))(q))
      ..delete('/admin/api/devices/<id>/record', (Request q, String id) => _a((q, a) => _deleteDevice(q, a, id))(q))
      ..delete('/admin/api/users/<id>/revoked-devices', (Request q, String id) => _a((q, a) => _deleteRevoked(q, a, id))(q))
      ..get('/admin/api/summary', _a(_summary))
      ..get('/admin/api/users', _a(_users))
      ..post('/admin/api/users', _a(_createUser))
      ..patch('/admin/api/users/<id>', (Request q, String id) => _a((q, a) => _editUser(q, a, id))(q))
      ..get('/admin/api/users/<id>/impact', (Request q, String id) => _a((q, a) => _impact(q, a, id))(q))
      ..delete('/admin/api/users/<id>', (Request q, String id) => _a((q, a) => _deleteUser(q, a, id))(q))
      ..delete('/admin/api/devices/<id>', (Request q, String id) => _a((q, a) => _revokeDevice(q, a, id))(q))
      ..get('/admin/api/jars', _a(_jars))
      ..post('/admin/api/jars/<jar>/members', (Request q, String jar) => _a((q, a) => _addMember(q, a, jar))(q))
      ..patch('/admin/api/jars/<jar>/members/<user>', (Request q, String jar, String user) => _a((q, a) => _setRole(q, a, jar, user))(q))
      ..delete('/admin/api/jars/<jar>/members/<user>',
          (Request q, String jar, String user) => _a((q, a) => _removeMember(q, a, jar, user))(q))
      ..post('/admin/api/jars/<jar>/owner', (Request q, String jar) => _a((q, a) => _transfer(q, a, jar))(q))
      ..delete('/admin/api/jars/<jar>', (Request q, String jar) => _a((q, a) => _deleteJar(q, a, jar))(q))
      ..get('/admin/api/invites', _a(_invites))
      ..post('/admin/api/invites', _a(_createInvite))
      ..delete('/admin/api/invites/<code>', (Request q, String code) => _a((q, a) => _cancelInvite(q, a, code))(q))
      ..get('/admin/api/backups', _a(_backups))
      ..post('/admin/api/backups', _a(_backupNow))
      ..post('/admin/api/backups/upload', _a(_upload))
      ..get('/admin/api/backups/<name>', (Request q, String name) => _a((q, a) => _download(q, a, name))(q))
      ..post('/admin/api/backups/<name>/restore', (Request q, String name) => _a((q, a) => _restore(q, a, name))(q))
      ..get('/admin/api/logs', _a(_logs))
      ..get('/admin/api/logs/<device>', (Request q, String d) => _a((q, a) => _deviceLogs(q, a, d))(q))
      ..post('/admin/api/logs/<device>/seen', (Request q, String d) => _a((q, a) => _seen(q, a, d))(q))
      ..delete('/admin/api/logs/<device>', (Request q, String d) => _a((q, a) => _deleteLogs(q, a, d))(q))
      ..get('/admin/api/perf', _a(_perf))
      ..get('/admin/api/perf/<device>', (Request q, String d) => _a((q, a) => _devicePerf(q, a, d))(q))
      ..get('/admin/api/perf/<device>/download', (Request q, String d) => _a((q, a) => _downloadPerf(q, a, d))(q))
      ..delete('/admin/api/perf/<device>', (Request q, String d) => _a((q, a) => _deletePerf(q, a, d))(q))
      ..get('/admin/api/settings', _a((q, a) async => _json({'settings': settings.toJson()})))
      ..post('/admin/api/compact', _a(_compact))
      ..put('/admin/api/settings', _a(_saveSettings))
      ..get('/admin/api/update', _a((q, a) async => _json(_updates.toJson())))
      ..post('/admin/api/update/check', _a(_checkUpdate))
      ..post('/admin/api/update/apply', _a(_applyUpdate))
      ..get('/admin/api/audit', _a((q, a) async => _json({'audit': store.auditLog()})));
    return const Pipeline().addMiddleware(ClientIp.middleware(trustedProxies)).addMiddleware(_ipCheck).addMiddleware(maxInFlight(64)).addMiddleware(_errors).addMiddleware(_headers).addHandler((q) async {
      if (q.url.path.startsWith('admin/api/')) return r.call(q);
      if (q.method != 'GET' && q.method != 'HEAD') return Response.notFound('');
      return _static(q);
    });
  }

  // ───────────── Infraestructura ─────────────

  Middleware get _ipCheck => (inner) => (q) {
        // Sin información de conexión (tests): se trata como local.
        final ip = ClientIp.of(q) ?? InternetAddress.loopbackIPv4;
        if (!allow.allows(ip)) {
          log.info('panel: rechazado ${ip.address}');
          return Response.forbidden('');
        }
        return inner(q);
      };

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
          stderr.writeln('Panel: error atendiendo ${q.method} /${q.url.path}: $e');
          return _json({'error': 'internal'}, 500);
        }
      };

  static Middleware get _headers => (inner) => (q) async {
        final r = await inner(q);
        return r.change(headers: {
          'x-content-type-options': 'nosniff',
          'referrer-policy': 'no-referrer',
          'x-frame-options': 'DENY',
          'content-security-policy': "default-src 'self'; script-src 'self' 'wasm-unsafe-eval'; style-src 'self' 'unsafe-inline'; "
              "img-src 'self' data: blob:; font-src 'self' data:; connect-src 'self' blob:; worker-src 'self' blob:; frame-ancestors 'none'",
          if (q.url.path.startsWith('admin/api/')) 'cache-control': 'no-store',
          if (q.requestedUri.scheme == 'https') 'strict-transport-security': 'max-age=31536000',
        });
      };

  static Response _json(Object body, [int status = 200]) =>
      Response(status, body: jsonEncode(body), headers: {'content-type': 'application/json; charset=utf-8'});

  static Future<Map<String, dynamic>> _body(Request q, [BodyLimit limit = BodyLimit.normal]) async {
    final bytes = await readBody(q, limit);
    if (bytes.isEmpty) return {};
    final v = jsonDecode(utf8.decode(bytes));
    if (v is! Map<String, dynamic>) throw const FormatException('Se esperaba un objeto JSON');
    return v;
  }

  static String _str(Map<String, dynamic> b, String k, {int max = 200, bool required = true}) {
    final v = b[k];
    if (v == null && !required) return '';
    if (v is! String || (required && v.trim().isEmpty)) throw ApiError(400, 'bad_request', 'Falta «$k»');
    if (v.length > max) throw ApiError(400, 'bad_request', '«$k» es demasiado largo');
    return v;
  }

  static String _ip(Request q) => ClientIp.text(q);

  String? _cookie(Request q) {
    for (final part in (q.headers['cookie'] ?? '').split(';')) {
      final i = part.indexOf('=');
      if (i > 0 && part.substring(0, i).trim() == cookieName) return part.substring(i + 1).trim();
    }
    return null;
  }

  /// Todo lo que cambia algo lleva la cabecera propia (otra web no puede ponerla sin CORS, que aquí no hay).
  static void _csrf(Request q) {
    if (q.method != 'GET' && q.method != 'HEAD' && q.headers[csrfHeader] != '1') throw const ApiError(403, 'csrf');
  }

  Handler _a(Future<Response> Function(Request, _Admin) f) => (q) async {
        _csrf(q);
        final token = _cookie(q);
        final admin = token == null || token.length > 200 ? null : store.adminBySession(tokenHash(token));
        if (admin == null) throw const ApiError(401, 'unauthorized');
        return f(q, admin);
      };

  void _audit(_Admin a, String action, {String target = '', String detail = ''}) {
    store.audit(a.id, action, target: target, detail: detail);
    log.info('panel: ${shortId(a.id)} $action${target.isEmpty ? '' : ' $target'}');
  }

  // ───────────── Acceso ─────────────

  late final TwoFactorFlows twoFactor = TwoFactorFlows(store, DateTime.now);

  Future<Response> _login(Request q) async {
    _csrf(q);
    final b = await _body(q, BodyLimit.public);
    final u = _str(b, 'username', max: 64), p = _str(b, 'password', max: 1024);
    final keys = ['admin:${u.toLowerCase()}', 'ip:${_ip(q)}'];
    if (limiter.blocked(keys)) throw const ApiError(429, 'too_many_attempts', 'Demasiados intentos; espera unos minutos');
    final user = store.userByName(u);
    // El panel manda la contraseña (lo sirve este servidor); se comprueba contra la clave de entrar de la cuenta.
    final ok = await credentials.check(user, password: p);
    if (!ok || user == null || user.disabledAt != null || !user.isAdmin) {
      limiter.fail(keys);
      log.info('panel: acceso fallido ip=${_ip(q)}');
      // Mismo error si no existe, si la contraseña está mal o si no es administrador.
      throw const ApiError(401, 'bad_credentials');
    }
    // Segundo paso (si lo tiene): sin código se pide; un código malo cuenta como intento fallido.
    try {
      twoFactor.check(user.id, b['otp'] is String ? b['otp'] as String : null);
    } on ApiError catch (e) {
      if (e.code == 'bad_otp') {
        limiter.fail(keys);
        log.info('panel: código de verificación fallido ip=${_ip(q)}');
      }
      rethrow;
    }
    limiter.success(keys);
    final token = newToken();
    store.addAdminSession(tokenHash(token), user.id, sessionLength);
    _audit(user, 'login', detail: _ip(q));
    return _json({'user': user.toJson()}).change(headers: {
      'set-cookie': '$cookieName=$token; Path=/; HttpOnly; SameSite=Strict; Max-Age=${sessionLength.inSeconds}${secureCookie || ClientIp.forwardedHttps(q) ? '; Secure' : ''}',
    });
  }

  Future<Response> _logout(Request q) async {
    _csrf(q);
    final token = _cookie(q);
    if (token != null) store.removeAdminSession(tokenHash(token));
    return _json({'ok': true}).change(headers: {'set-cookie': '$cookieName=; Path=/; HttpOnly; SameSite=Strict; Max-Age=0'});
  }

  // ───────────── Resumen ─────────────

  Future<Response> _summary(Request q, _Admin a) async {
    final users = store.users();
    final devices = [for (final u in users) ...store.devicesOf(u.id)];
    final now = DateTime.now().millisecondsSinceEpoch;
    final last = backups.all().where((b) => b.kind == 'auto').firstOrNull;
    final db = File('$dataDir/tupucash.sqlite');
    return _json({
      'version': serverVersion,
      'uptimeSeconds': DateTime.now().difference(startedAt).inSeconds,
      'dbBytes': db.existsSync() ? db.lengthSync() : 0,
      'freeBytes': await _freeBytes(),
      'users': users.length,
      'admins': users.where((u) => u.isAdmin).length,
      'devices': devices.where((d) => d.revokedAt == null).length,
      'activeDevices': devices.where((d) => d.revokedAt == null && (d.lastSeenAt ?? 0) > now - 7 * 86400000).length,
      'jars': store.jars().length,
      'rows': store.rowCount(),
      'lastBackup': last?.at.millisecondsSinceEpoch,
      'unseenErrors': store.unseenLogErrors(),
      'reclaimableBytes': store.reclaimableBytes(),
    });
  }

  Future<int?> _freeBytes() async {
    try {
      final r = await Process.run('df', ['-Pk', dataDir]);
      final line = (r.stdout as String).trim().split('\n').last.split(RegExp(r'\s+'));
      return int.parse(line[3]) * 1024;
    } catch (_) {
      return null;
    }
  }

  // ───────────── Usuarios y dispositivos ─────────────

  Map<String, Object?> _userJson(User u) {
    final devices = store.devicesOf(u.id);
    return {
      ...u.toJson(),
      'devices': [for (final d in devices) d.toJson()],
      'jars': [
        for (final j in store.jarsOf(u.id)) {'id': j.jarId, 'name': store.jarName(j.jarId), 'role': j.role, 'encrypted': store.isEncrypted(j.jarId)},
      ],
      // Tiene huchas cifradas: si se le cambia la contraseña desde aquí, las abrirá con un dispositivo que ya las tenga o
      // con su clave de recuperación (el panel lo avisa).
      'encryption': store.hasEncryptedJars(u.id),
      'lastSeenAt': devices.map((d) => d.lastSeenAt ?? 0).fold<int>(0, (x, y) => x > y ? x : y),
    };
  }

  Future<Response> _users(Request q, _Admin a) async => _json({'users': [for (final u in store.users()) _userJson(u)]});

  static void _checkUsername(String u) {
    if (!RegExp(r'^[A-Za-z0-9._@-]{2,64}$').hasMatch(u)) {
      throw const ApiError(400, 'bad_username', 'Usuario: 2 a 64 letras, números o . _ @ -');
    }
  }

  static void _checkPassword(String p) {
    if (p.length < 8) throw const ApiError(400, 'weak_password', 'La contraseña necesita al menos 8 caracteres');
  }

  Future<Response> _createUser(Request q, _Admin a) async {
    final b = await _body(q);
    final u = _str(b, 'username', max: 64), p = _str(b, 'password', max: 1024);
    _checkUsername(u);
    _checkPassword(p);
    if (store.userByName(u) != null) throw const ApiError(409, 'username_taken');
    final id = newId();
    final cred = (await credentials.forNew(u, password: p))!;
    store.addUser(id, u, cred.hash,
        admin: b['isAdmin'] == true, displayName: _str(b, 'displayName', max: 80, required: false), kdf: (salt: cred.salt, kdf: cred.kdf));
    _audit(a, 'user.create', target: u, detail: b['isAdmin'] == true ? 'admin' : '');
    return _json({'user': _userJson(store.userById(id)!)}, 201);
  }

  User _user(String id) => store.userById(id) ?? (throw const ApiError(404, 'not_found'));

  Future<Response> _editUser(Request q, _Admin a, String id) async {
    final u = _user(id);
    final b = await _body(q);
    final changes = <String>[];
    if (b['username'] != null) {
      final n = _str(b, 'username', max: 64);
      _checkUsername(n);
      final other = store.userByName(n);
      if (other != null && other.id != id) throw const ApiError(409, 'username_taken');
      store.renameUser(id, username: n);
      changes.add('usuario');
    }
    if (b['displayName'] != null) {
      store.renameUser(id, displayName: _str(b, 'displayName', max: 80, required: false));
      changes.add('nombre');
    }
    if (b['password'] != null) {
      final p = _str(b, 'password', max: 1024);
      _checkPassword(p);
      // La clave de entrar sale de la contraseña nueva con una sal nueva. Ojo: su clave de cifrado iba envuelta con la
      // contraseña de antes; sus huchas cifradas se abren con un dispositivo que ya las tenga o con su clave de
      // recuperación (el panel lo avisa).
      await credentials.set(id, store.userById(id)!.username, password: p, newSalt: true);
      // Contraseña nueva: fuera las sesiones abiertas con la anterior (salvo la de este panel).
      final mine = _cookie(q);
      store.revokeSessionsOf(id, exceptAdminSession: mine == null ? null : tokenHash(mine));
      changes.add('contraseña');
    }
    if (b['isAdmin'] is bool && b['isAdmin'] != u.isAdmin) {
      if (b['isAdmin'] == false && u.disabledAt == null && store.adminCount() <= 1) {
        throw const ApiError(409, 'last_admin', 'Tiene que quedar al menos un administrador');
      }
      store.setAdmin(id, b['isAdmin'] as bool);
      changes.add(b['isAdmin'] == true ? 'ahora admin' : 'ya no es admin');
    }
    if (b['disabled'] is bool && b['disabled'] != (u.disabledAt != null)) {
      if (b['disabled'] == true && u.isAdmin && store.adminCount() <= 1) {
        throw const ApiError(409, 'last_admin', 'Tiene que quedar al menos un administrador');
      }
      store.setDisabled(id, b['disabled'] as bool);
      changes.add(b['disabled'] == true ? 'desactivado' : 'activado');
    }
    _audit(a, 'user.edit', target: store.userById(id)!.username, detail: changes.join(', '));
    return _json({'user': _userJson(store.userById(id)!)});
  }

  /// Antes de borrar: qué huchas compartidas hay que pasar a otro (y a quién por defecto) y cuáles se borrarán.
  Future<Response> _impact(Request q, _Admin a, String id) async {
    _user(id);
    final i = store.userImpact(id);
    return _json({
      'shared': [
        for (final j in i.sharedOwned)
          {
            'jarId': j,
            'name': store.jarName(j),
            'members': [
              for (final m in store.membersOf(j).where((m) => m.userId != id)) {'userId': m.userId, 'username': m.username, 'role': m.role},
            ],
          },
      ],
      'deleted': [for (final j in i.soloOwned) {'jarId': j, 'name': store.jarName(j)}],
    });
  }

  Future<Response> _deleteUser(Request q, _Admin a, String id) async {
    final u = _user(id);
    if (u.isAdmin && u.disabledAt == null && store.adminCount() <= 1) {
      throw const ApiError(409, 'last_admin', 'Tiene que quedar al menos un administrador');
    }
    if (id == a.id) throw const ApiError(409, 'self', 'No puedes borrarte a ti mismo');
    final b = await _body(q);
    final owners = <String, String>{
      for (final e in ((b['newOwners'] as Map?) ?? const {}).entries) e.key as String: e.value as String,
    };
    store.deleteUser(id, newOwners: owners);
    _audit(a, 'user.delete', target: u.username);
    store.compact(); // que el fichero encoja (SQLite no lo hace solo)
    return _json({'ok': true});
  }

  Future<Response> _revokeDevice(Request q, _Admin a, String id) async {
    store.revokeDevice(id);
    _audit(a, 'device.revoke', target: shortId(id));
    return _json({'ok': true});
  }

  /// Borra un dispositivo con la sesión ya cerrada (para limpiar la lista; uno conectado hay que cerrarlo antes).
  Future<Response> _deleteDevice(Request q, _Admin a, String id) async {
    if (!store.deleteRevokedDevice(id)) throw const ApiError(409, 'not_revoked', 'Cierra antes su sesión');
    _audit(a, 'device.delete', target: shortId(id));
    return _json({'ok': true});
  }

  Future<Response> _deleteRevoked(Request q, _Admin a, String id) async {
    final u = _user(id);
    final n = store.deleteRevokedDevicesOf(id);
    _audit(a, 'device.delete', target: u.username, detail: '$n');
    return _json({'deleted': n});
  }

  // ───────────── Verificación en dos pasos (la del propio administrador; quitársela a otro) ─────────────

  Future<void> _checkOwnPassword(Map<String, dynamic> b, _Admin a) async {
    final keys = ['adminpw:${a.id}'];
    if (limiter.blocked(keys)) throw const ApiError(429, 'too_many_attempts', 'Demasiados intentos; espera unos minutos');
    if (!await credentials.check(store.userById(a.id), password: _str(b, 'password', max: 1024))) {
      limiter.fail(keys);
      throw const ApiError(403, 'bad_credentials');
    }
    limiter.success(keys);
  }

  Future<Response> _twoFactorSetup(Request q, _Admin a) async {
    _csrf(q);
    await _checkOwnPassword(await _body(q), a);
    if (store.twoFactorOf(a.id).enabled) throw const ApiError(409, 'already_enabled');
    return _json(twoFactor.setup(a));
  }

  Future<Response> _twoFactorEnable(Request q, _Admin a) async {
    _csrf(q);
    final keys = ['otp:${a.id}'];
    if (limiter.blocked(keys)) throw const ApiError(429, 'too_many_attempts', 'Demasiados intentos; espera unos minutos');
    try {
      final r = twoFactor.enable(a, _str(await _body(q), 'code', max: 16));
      limiter.success(keys);
      // Las demás sesiones (dispositivos y otras del panel) se cierran, como al cambiar la contraseña.
      final token = _cookie(q);
      store.revokeSessionsOf(a.id, exceptAdminSession: token == null ? null : tokenHash(token));
      _audit(a, 'user.2fa.on', target: a.username);
      return _json(r);
    } on ApiError catch (e) {
      if (e.code == 'bad_otp') limiter.fail(keys);
      rethrow;
    }
  }

  Future<Response> _twoFactorDisable(Request q, _Admin a) async {
    _csrf(q);
    final b = await _body(q);
    await _checkOwnPassword(b, a);
    final keys = ['otp:${a.id}'];
    if (limiter.blocked(keys)) throw const ApiError(429, 'too_many_attempts', 'Demasiados intentos; espera unos minutos');
    try {
      twoFactor.check(a.id, b['otp'] is String ? b['otp'] as String : null);
    } on ApiError catch (e) {
      if (e.code == 'bad_otp') limiter.fail(keys);
      rethrow;
    }
    store.disableTotp(a.id);
    _audit(a, 'user.2fa.off', target: a.username);
    return _json({'ok': true});
  }

  /// Quitar la verificación en dos pasos a un usuario que ha perdido el móvil (queda en el registro).
  Future<Response> _removeTwoFactor(Request q, _Admin a, String id) async {
    _csrf(q);
    final u = _user(id);
    store.disableTotp(id);
    _audit(a, 'user.2fa.remove', target: u.username);
    return _json({'ok': true});
  }

  /// Color de acento del panel para este administrador.
  Future<Response> _setAccent(Request q, _Admin a) async {
    final accent = _str(await _body(q), 'accent', max: 20);
    if (!RegExp(r'^[a-z]{2,20}$').hasMatch(accent)) throw const ApiError(400, 'bad_request');
    store.setAdminAccent(a.id, accent);
    return _json({'accent': accent});
  }

  // ───────────── Huchas ─────────────

  Future<Response> _jars(Request q, _Admin a) async => _json({
        'jars': [
          for (final j in store.jars())
            {
              'id': j.jarId,
              'name': j.name,
              'rows': j.rows,
              'lastChange': j.lastChange,
              'deleted': j.deleted,
              'encrypted': j.encrypted,
              'members': [
                for (final m in store.membersOf(j.jarId)) {'userId': m.userId, 'username': m.username, 'role': m.role, 'since': m.since},
              ],
            },
        ],
      });

  void _jarExists(String jar) {
    if (!store.roleIn(jar, '').exists) throw const ApiError(404, 'not_found');
  }

  static String _role(Map<String, dynamic> b) {
    final r = _str(b, 'role', max: 10);
    if (r != 'editor' && r != 'viewer') throw const ApiError(400, 'bad_role');
    return r;
  }

  Future<Response> _addMember(Request q, _Admin a, String jar) async {
    _jarExists(jar);
    if (store.isEncrypted(jar)) throw const ApiError(409, 'encrypted', 'Esta hucha está cifrada: compartirla llegará más adelante');
    final b = await _body(q);
    final role = _role(b);
    final u = store.userByName(_str(b, 'username', max: 64)) ?? (throw const ApiError(404, 'no_such_user'));
    if (store.roleIn(jar, u.id).role != null) throw const ApiError(409, 'already_member');
    store.addMember(jar, u.id, role);
    _audit(a, 'jar.member.add', target: store.jarName(jar), detail: '${u.username} ($role)');
    return _json({'ok': true}, 201);
  }

  Future<Response> _setRole(Request q, _Admin a, String jar, String user) async {
    final b = await _body(q);
    final role = _role(b);
    final current = store.roleIn(jar, user).role ?? (throw const ApiError(404, 'not_found'));
    if (current == 'owner') throw const ApiError(409, 'owner_role', 'Para cambiar al propietario, pasa la propiedad a otro');
    store.setRole(jar, user, role);
    _audit(a, 'jar.member.role', target: store.jarName(jar), detail: '${store.userById(user)?.username} → $role');
    return _json({'ok': true});
  }

  Future<Response> _removeMember(Request q, _Admin a, String jar, String user) async {
    final current = store.roleIn(jar, user).role ?? (throw const ApiError(404, 'not_found'));
    if (current == 'owner') throw const ApiError(409, 'owner_role', 'El propietario no se puede quitar: pasa antes la propiedad');
    store.removeMember(jar, user);
    _audit(a, 'jar.member.remove', target: store.jarName(jar), detail: '${store.userById(user)?.username}');
    return _json({'ok': true});
  }

  Future<Response> _transfer(Request q, _Admin a, String jar) async {
    final b = await _body(q);
    final to = _str(b, 'userId', max: 64);
    if (store.roleIn(jar, to).role == null) throw const ApiError(404, 'not_found');
    store.transferOwner(jar, to);
    _audit(a, 'jar.owner', target: store.jarName(jar), detail: '${store.userById(to)?.username}');
    return _json({'ok': true});
  }

  Future<Response> _deleteJar(Request q, _Admin a, String jar) async {
    _jarExists(jar);
    final name = store.jarName(jar);
    final b = await _body(q);
    // Confirmación escribiendo el nombre de la hucha (o su id si no tiene nombre).
    if (_str(b, 'confirm', max: 200) != (name.isEmpty ? jar : name)) throw const ApiError(400, 'confirm', 'El nombre no coincide');
    store.deleteJar(jar);
    _audit(a, 'jar.delete', target: name.isEmpty ? shortId(jar) : name);
    // Varias seguidas (selección múltiple): se compacta al final, con `compact=0` en todas menos la última.
    if (q.url.queryParameters['compact'] != '0') store.compact();
    return _json({'ok': true});
  }

  // ───────────── Invitaciones ─────────────

  Future<Response> _invites(Request q, _Admin a) async => _json({'invites': store.invites()});

  Future<Response> _createInvite(Request q, _Admin a) async {
    final b = await _body(q);
    final kind = _str(b, 'kind', max: 10);
    if (kind != 'signup' && kind != 'jar') throw const ApiError(400, 'bad_request', 'Tipo de invitación desconocido');
    final jar = _str(b, 'jarId', max: 64, required: false);
    if (kind == 'jar' && jar.isEmpty) throw const ApiError(400, 'bad_request', 'Falta la hucha');
    String? role;
    String createdBy = a.id;
    if (jar.isNotEmpty) {
      _jarExists(jar);
      role = _role(b);
      // La invitación vale mientras quien la crea siga siendo propietario: se firma en nombre del propietario.
      createdBy = store.membersOf(jar).firstWhere((m) => m.role == 'owner').userId;
    }
    final days = (b['days'] as num?)?.toInt();
    final valid = days == null ? settings.inviteValid : Duration(days: days.clamp(1, 90));
    final inv = store.createInvite(kind: kind, jarId: jar.isEmpty ? null : jar, role: role, createdBy: createdBy, valid: valid);
    _audit(a, 'invite.create', target: inv.code, detail: '$kind${jar.isEmpty ? '' : ' ${store.jarName(jar)} ($role)'}');
    return _json({'code': inv.code, 'expiresAt': inv.expiresAt}, 201);
  }

  Future<Response> _cancelInvite(Request q, _Admin a, String code) async {
    store.cancelInvite(code);
    _audit(a, 'invite.cancel', target: code);
    return _json({'ok': true});
  }

  // ───────────── Copias ─────────────

  Future<Response> _backups(Request q, _Admin a) async => _json({
        'backups': [
          for (final b in backups.all()) {'name': b.name, 'size': b.size, 'at': b.at.millisecondsSinceEpoch, 'kind': b.kind},
        ],
        'keep': backups.keep,
        'hour': backups.hour,
        'dbBytes': File('$dataDir/tupucash.sqlite').existsSync() ? File('$dataDir/tupucash.sqlite').lengthSync() : 0,
        'reclaimableBytes': store.reclaimableBytes(),
      });

  Future<Response> _backupNow(Request q, _Admin a) async {
    final path = backups.run();
    final name = path.split('/').last;
    _audit(a, 'backup.create', target: name);
    return _json({'name': name}, 201);
  }

  Future<Response> _download(Request q, _Admin a, String name) async {
    final path = backups.pathOf(name) ?? (throw const ApiError(404, 'not_found'));
    _audit(a, 'backup.download', target: name);
    final f = File(path);
    return Response.ok(f.openRead(), headers: {
      'content-type': 'application/octet-stream',
      'content-length': '${f.lengthSync()}',
      'content-disposition': 'attachment; filename="$name"',
    });
  }

  /// Subir una copia (el fichero tal cual en el cuerpo). Se comprueba antes de guardarla.
  Future<Response> _upload(Request q, _Admin a) async {
    Directory(backups.dir).createSync(recursive: true);
    final n = DateTime.now();
    String two(int x) => x.toString().padLeft(2, '0');
    final name = 'subida-${n.year}${two(n.month)}${two(n.day)}-${two(n.hour)}${two(n.minute)}${two(n.second)}.sqlite';
    final len = q.contentLength;
    if (len != null && len > maxUpload) throw const ApiError(413, 'too_large');
    if ((q.headers['content-encoding'] ?? 'identity') != 'identity') throw const ApiError(415, 'unsupported_encoding');
    final tmp = File('${backups.dir}/.$name.part');
    final sink = tmp.openWrite();
    var size = 0;
    try {
      await for (final c in q.read()) {
        size += c.length;
        if (size > maxUpload) throw const ApiError(413, 'too_large');
        sink.add(c);
      }
      await sink.close();
      checkBackupFile(tmp.path);
      tmp.renameSync('${backups.dir}/$name');
    } catch (_) {
      await sink.close().catchError((Object _) {});
      if (tmp.existsSync()) tmp.deleteSync();
      rethrow;
    }
    _audit(a, 'backup.upload', target: name);
    return _json({'name': name}, 201);
  }

  Future<Response> _restore(Request q, _Admin a, String name) async {
    final path = backups.pathOf(name) ?? (throw const ApiError(404, 'not_found'));
    final before = restoreOnline(store, backups.dir, path);
    _audit(a, 'backup.restore', target: name, detail: 'antes: $before');
    return _json({'ok': true, 'before': before});
  }

  // ───────────── Errores de las apps ─────────────

  Future<Response> _logs(Request q, _Admin a) async => _json({'devices': store.clientLogDevices()});

  Future<Response> _deviceLogs(Request q, _Admin a, String d) async =>
      _json({'logs': store.clientLogs(deviceId: d, limit: (int.tryParse(q.url.queryParameters['limit'] ?? '') ?? 20).clamp(1, 200))});

  Future<Response> _seen(Request q, _Admin a, String d) async {
    store.markLogsSeen(d);
    return _json({'ok': true});
  }

  // ───────────── Rendimiento ─────────────

  Future<Response> _perf(Request q, _Admin a) async => _json({'devices': store.perfDevices()});

  Future<Response> _devicePerf(Request q, _Admin a, String d) async =>
      _json({'reports': store.perfReports(d, limit: (int.tryParse(q.url.queryParameters['limit'] ?? '') ?? 100).clamp(1, Store.perfPerDevice))});

  /// Todo lo de un dispositivo en un fichero JSON (para estudiarlo con calma).
  Future<Response> _downloadPerf(Request q, _Admin a, String d) async {
    // El identificador va en el nombre del fichero (una cabecera): solo letras, números y guiones.
    if (!RegExp(r'^[A-Za-z0-9-]{1,64}$').hasMatch(d)) throw const ApiError(404, 'not_found');
    final body = const JsonEncoder.withIndent(' ').convert({'deviceId': d, 'reports': store.perfReports(d)});
    final name = 'TupuCash-rendimiento-${shortId(d)}-${DateTime.now().toIso8601String().substring(0, 10)}.json';
    return Response.ok(body, headers: {
      'content-type': 'application/json; charset=utf-8',
      'content-disposition': 'attachment; filename="$name"',
    });
  }

  Future<Response> _deletePerf(Request q, _Admin a, String d) async {
    store.deletePerf(d);
    _audit(a, 'perf.delete', target: shortId(d));
    return _json({'ok': true});
  }

  Future<Response> _deleteLogs(Request q, _Admin a, String d) async {
    store.deleteLogs(d);
    _audit(a, 'logs.delete', target: shortId(d));
    return _json({'ok': true});
  }

  /// Compactar la base a mano (el resumen dice cuánto se puede recuperar).
  Future<Response> _compact(Request q, _Admin a) async {
    final freed = store.compact();
    _audit(a, 'db.compact', detail: '${(freed / 1024).round()} KB');
    return _json({'freedBytes': freed, 'dbBytes': File('$dataDir/tupucash.sqlite').lengthSync()});
  }

  // ───────────── Ajustes ─────────────

  Future<Response> _saveSettings(Request q, _Admin a) async {
    final b = await _body(q);
    for (final e in b.entries) {
      settings.set(e.key, '${e.value}');
      if (e.key == 'log') log.level = settings.logLevel;
      if (e.key == 'backup_keep') backups.prune();
      if (e.key == 'backup_hour') backups.reschedule();
      _audit(a, 'settings', target: e.key, detail: '${e.value}');
    }
    return _json({'settings': settings.toJson()});
  }

  // ───────────── Actualizaciones ─────────────

  UpdateChecker get _updates => updates ?? (throw const ApiError(404, 'not_found'));

  Future<Response> _checkUpdate(Request q, _Admin a) async {
    await _updates.check();
    return _json(_updates.toJson());
  }

  /// Pide al actualizador (servicio de root aparte) que instale la última versión. Solo si la hay y está instalado.
  Future<Response> _applyUpdate(Request q, _Admin a) async {
    final u = _updates;
    if (!u.canSelfUpdate) throw const ApiError(409, 'no_self_update', 'Este servidor no se puede actualizar solo');
    if (!u.available) throw const ApiError(409, 'up_to_date', 'Ya está la última versión');
    u.request();
    _audit(a, 'server.update', target: u.latest!.version);
    return _json(u.toJson(), 202);
  }

  // ───────────── Web del panel ─────────────

  late final StaticSite _site = StaticSite(webDir,
      missing: '<!doctype html><meta charset="utf-8"><title>TupuCash</title><body style="font-family:system-ui;max-width:34em;margin:4em auto">'
          '<h1>TupuCash</h1><p>Panel de administración del servidor $serverVersion: falta la web del panel.</p>'
          '<p>Con el paquete instalado con <code>install.sh</code>, vuelve a ejecutarlo desde la carpeta del paquete o copia su '
          'carpeta <code>web</code> a <code>/opt/tupucash/web</code> y reinicia el servicio. También se puede indicar con '
          '<code>TUPUCASH_ADMIN_WEB</code>.</p>');

  Future<Response> _static(Request q) async => _site.serve(q);
}
