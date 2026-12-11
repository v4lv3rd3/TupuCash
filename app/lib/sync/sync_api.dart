import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/digests/sha256.dart';
import 'package:tupucash_core/tupucash_core.dart';

import 'transport.dart';
import '../platform/info.dart';

/// Huella SHA-256 de un certificado (DER), como la enseña el servidor: `AB:CD:…`.
String certFingerprint(Uint8List der) =>
    SHA256Digest().process(der).map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase()).join(':');

/// Dirección del servidor a partir de lo que escribe la persona: `192.168.1.10`, `casa.lan:9000`,
/// `https://tupu.midominio.es`… Sin esquema se usa https y, sin puerto, el 8443 del servidor. Solo https: sin cifrar,
/// la contraseña y la sesión irían a la vista de cualquiera en la misma red ([InsecureAddress]).
Uri parseServerAddress(String input) {
  var s = input.trim();
  if (s.isEmpty) throw const FormatException('empty');
  final hasScheme = s.contains('://');
  if (!hasScheme) s = 'https://$s';
  final u = Uri.parse(s);
  if (u.scheme == 'http') throw const InsecureAddress();
  if (u.scheme != 'https') throw const FormatException('scheme');
  if (u.userInfo.isNotEmpty) throw const FormatException('userinfo');
  if (u.host.isEmpty) throw const FormatException('host');
  final port = u.hasPort ? u.port : (hasScheme ? (u.scheme == 'https' ? 443 : 80) : 8443);
  final path = u.path.endsWith('/') ? u.path.substring(0, u.path.length - 1) : u.path;
  return Uri(scheme: u.scheme, host: u.host, port: port, path: path);
}

/// Una dirección `http://` (sin cifrar): no se admite.
class InsecureAddress extends FormatException {
  const InsecureAddress() : super('insecure');
}

/// Un error al hablar con el servidor.
class SyncError implements Exception {
  /// HTTP (0 = sin conexión).
  final int status;

  /// Código corto: `unauthorized`, `bad_credentials`, `too_many_attempts`, `protocol`, `offline`, `certificate`…
  final String code;
  final String? message;
  const SyncError(this.status, this.code, [this.message]);
  @override
  String toString() => 'SyncError($status, $code${message == null ? '' : ', $message'})';
}

/// Lo que se sabe del servidor antes de iniciar sesión.
class ServerProbe {
  final Uri base;

  /// Huella del certificado si no lo firma una autoridad conocida (certificado propio): hay que confirmarla.
  final String? fingerprint;
  final Map<String, dynamic> info;
  const ServerProbe(this.base, this.fingerprint, this.info);
  bool get needsSetup => info['needsSetup'] == true;
  bool get registration => info['registration'] == true;

  /// Identificador fijo del servidor (null en servidores 0.9.0/0.9.1).
  String? get serverId => info['serverId'] as String?;
  int get protocol => (info['protocol'] as num?)?.toInt() ?? 0;
  String get version => info['version'] as String? ?? '?';
}

/// Cliente HTTP del servidor. Si [pin] tiene valor, solo acepta el certificado con esa huella (el propio del servidor,
/// confirmado la primera vez, como hace SSH). Un certificado de una autoridad conocida se acepta como en el navegador.
class SyncApi {
  final Uri base;
  final String? pin;
  final String? token;
  final Duration timeout, connectTimeout;
  SyncApi(this.base, {this.pin, this.token, this.timeout = const Duration(seconds: 30), this.connectTimeout = const Duration(seconds: 10)});

  SyncApi withToken(String t) => SyncApi(base, pin: pin, token: t, timeout: timeout, connectTimeout: connectTimeout);

  /// Primera conexión: acepta cualquier certificado solo para leer `/api/info` y apuntar su huella (no se envía nada).
  static Future<ServerProbe> probe(Uri base) async {
    String? seen;
    final info = await SyncApi(base)._send('GET', '/api/info', onFingerprint: (f) => seen = f);
    if (info['name'] != 'TupuCash') throw const SyncError(0, 'not_tupucash');
    return ServerProbe(base, seen, info);
  }

  Future<Map<String, dynamic>> call(String method, String path, [Object? body]) => _send(method, path, body: body);

  Future<Map<String, dynamic>> _send(String method, String path, {Object? body, void Function(String)? onFingerprint}) async {
    // Nunca sin cifrar (por si quedó guardada una dirección http de antes).
    if (base.scheme != 'https') throw const SyncError(0, 'insecure');
    final (status, text) = await transportSend(base.replace(path: '${base.path}$path'), method,
        token: token, body: body, pin: pin, timeout: timeout, connectTimeout: connectTimeout, onFingerprint: onFingerprint);
    final Object? json;
    try {
      json = text.isEmpty ? <String, dynamic>{} : jsonDecode(text);
    } on FormatException {
      throw const SyncError(0, 'not_tupucash');
    }
    final map = json is Map<String, dynamic> ? json : <String, dynamic>{};
    if (status >= 400) throw SyncError(status, map['error'] as String? ?? 'http_$status', map['message'] as String?);
    return map;
  }

  static Map<String, String> _device(String name) => {'name': name, 'platform': osName};

  /// [otp]: el código de la verificación en dos pasos (o uno de recuperación), si el servidor lo pide (`otp_required`).
  Future<Map<String, dynamic>> login(String user, String password, String deviceName, {String? otp}) => call('POST',
      '/api/auth/login', {'username': user, 'password': password, 'device': _device(deviceName), 'otp': ?otp});

  // Verificación en dos pasos de la cuenta.
  Future<Map<String, dynamic>> twoFactorSetup(String password) => call('POST', '/api/me/2fa/setup', {'password': password});
  Future<Map<String, dynamic>> twoFactorEnable(String code) => call('POST', '/api/me/2fa/enable', {'code': code});
  Future<Map<String, dynamic>> twoFactorDisable(String password, String otp) =>
      call('POST', '/api/me/2fa/disable', {'password': password, 'otp': otp});
  Future<Map<String, dynamic>> twoFactorSkip() => call('POST', '/api/me/2fa/skip');

  Future<Map<String, dynamic>> setup(String user, String password, String deviceName) =>
      call('POST', '/api/auth/setup', {'username': user, 'password': password, 'device': _device(deviceName)});

  /// Darse de alta (registro abierto o con [invite], un código de invitación de alta).
  Future<Map<String, dynamic>> register(String user, String password, String deviceName, {String? invite}) => call('POST',
      '/api/auth/register', {'username': user, 'password': password, 'device': _device(deviceName), if (invite != null && invite.isNotEmpty) 'invite': invite});

  Future<void> logout() => call('POST', '/api/auth/logout');

  Future<Map<String, dynamic>> me() => call('GET', '/api/me');

  Future<({int accepted, List<SyncRejection> rejected})> push(List<SyncChange> changes) async {
    final r = await call('POST', '/api/sync/push', {'protocol': syncProtocolVersion, 'changes': [for (final c in changes) c.toJson()]});
    return (
      accepted: (r['accepted'] as num?)?.toInt() ?? 0,
      rejected: [for (final x in (r['rejected'] as List? ?? const [])) SyncRejection.fromJson((x as Map).cast<String, dynamic>())],
    );
  }

  /// [epoch]: identificador de los datos del servidor; cambia si se recupera una copia (null en servidores 0.9.0).
  /// Lo nuevo de cada alcance. [scopes]: los alcances a los que tiene acceso (null si el servidor no lo dice).
  Future<({List<SyncChange> changes, Map<String, int> cursors, bool more, String? epoch, List<String>? scopes})> pull(
      Map<String, int> cursors,
      {int limit = 1000}) async {
    final r = await call('POST', '/api/sync/pull', {'protocol': syncProtocolVersion, 'cursors': cursors, 'limit': limit});
    return (
      changes: [for (final x in (r['changes'] as List? ?? const [])) SyncChange.fromJson((x as Map).cast<String, dynamic>())],
      cursors: {for (final e in ((r['cursors'] as Map?) ?? const {}).entries) e.key as String: (e.value as num).toInt()},
      more: r['more'] == true,
      epoch: r['epoch'] as String?,
      scopes: (r['scopes'] as List?)?.cast<String>(),
    );
  }
}
