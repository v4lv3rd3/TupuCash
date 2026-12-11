import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import '../platform/deliver_file.dart';
import 'download_stub.dart' if (dart.library.js_interop) 'download_web.dart';

/// Un error de la API del panel: código corto y, a veces, un mensaje.
class AdminError implements Exception {
  final int status;
  final String code;
  final String? message;
  const AdminError(this.status, this.code, [this.message]);
  @override
  String toString() => 'AdminError($status, $code)';
}

/// Habla con la API del panel (`/admin/api/…`, mismo origen). La sesión va en una cookie que pone el servidor; todo lo
/// que cambia algo lleva la cabecera propia del panel.
class AdminClient {
  final http.Client _http;

  /// Se avisa cuando la sesión deja de valer (para volver a la pantalla de entrar).
  void Function()? onUnauthorized;

  /// Dentro de la app (no en el navegador): la dirección del panel y la sesión del panel, que aquí no guarda ningún
  /// navegador (la cookie se lleva a mano).
  final Uri? base;
  String? _cookie;

  AdminClient([http.Client? client, this.base]) : _http = client ?? http.Client();

  Uri _u(String path) => (base ?? Uri.base).resolve('/admin/api/$path');

  static const _headers = {'content-type': 'application/json', 'x-tupucash-admin': '1'};

  Future<Map<String, dynamic>> call(String method, String path, [Object? body]) async {
    final http.Response r;
    try {
      final rq = http.Request(method, _u(path))..headers.addAll(_headers);
      if (base != null && _cookie != null) rq.headers['cookie'] = _cookie!;
      if (body != null) rq.body = jsonEncode(body);
      r = await _capped(await _http.send(rq), _maxJson);
      // La cookie de sesión del panel (o su borrado al salir).
      final set = r.headers['set-cookie'];
      if (base != null && set != null) {
        final pair = set.split(';').first.trim();
        _cookie = pair.endsWith('=') ? null : pair;
      }
    } catch (_) {
      throw const AdminError(0, 'network');
    }
    return _decode(r);
  }

  Map<String, dynamic> _decode(http.Response r) {
    Map<String, dynamic> b = const {};
    try {
      final v = jsonDecode(utf8.decode(r.bodyBytes));
      if (v is Map<String, dynamic>) b = v;
    } catch (_) {}
    if (r.statusCode >= 400) {
      if (r.statusCode == 401 && b['error'] == 'unauthorized') onUnauthorized?.call();
      throw AdminError(r.statusCode, b['error'] as String? ?? 'http_${r.statusCode}', b['message'] as String?);
    }
    return b;
  }

  /// Lo más que se acepta: una respuesta normal del panel (JSON) y una copia de seguridad descargada en la app.
  static const _maxJson = 16 * 1024 * 1024, _maxDownload = 300 * 1024 * 1024;

  /// Lee la respuesta sin pasar de [max] bytes (como `net.dart` en la app): un servidor que mande más no llena la memoria.
  static Future<http.Response> _capped(http.StreamedResponse rs, int max) async {
    if ((rs.contentLength ?? 0) > max) throw const AdminError(0, 'too_large');
    final b = BytesBuilder(copy: false);
    await for (final c in rs.stream) {
      b.add(c);
      if (b.length > max) throw const AdminError(0, 'too_large');
    }
    return http.Response.bytes(b.takeBytes(), rs.statusCode, headers: rs.headers, request: rs.request);
  }

  /// Cierra las conexiones (al salir del panel dentro de la app).
  void close() => _http.close();

  Future<Map<String, dynamic>> get(String path) => call('GET', path);
  Future<Map<String, dynamic>> post(String path, [Object? body]) => call('POST', path, body ?? const {});
  Future<Map<String, dynamic>> patch(String path, Object body) => call('PATCH', path, body);
  Future<Map<String, dynamic>> put(String path, Object body) => call('PUT', path, body);
  Future<Map<String, dynamic>> delete(String path, [Object? body]) => call('DELETE', path, body);

  /// Sube un fichero tal cual (una copia).
  Future<Map<String, dynamic>> upload(String path, List<int> bytes) async {
    final http.Response r;
    try {
      r = await _http.post(_u(path),
          headers: {
            'content-type': 'application/octet-stream',
            'x-tupucash-admin': '1',
            if (base != null && _cookie != null) 'cookie': _cookie!,
          },
          body: bytes);
    } catch (_) {
      throw const AdminError(0, 'network');
    }
    return _decode(r);
  }

  /// Descarga: en el navegador, con él (la cookie va sola: es el mismo origen); dentro de la app, se baja con la cookie
  /// de la sesión y se entrega como cualquier fichero de la app (Compartir).
  Future<void> download(String path) async {
    if (base == null) return browserDownload(_u(path).toString());
    final http.Response r;
    try {
      final rq = http.Request('GET', _u(path))..headers.addAll({'x-tupucash-admin': '1', 'cookie': ?_cookie});
      r = await _capped(await _http.send(rq), _maxDownload);
    } on AdminError {
      rethrow;
    } catch (_) {
      throw const AdminError(0, 'network');
    }
    if (r.statusCode >= 400) _decode(r);
    final disp = r.headers['content-disposition'] ?? '';
    final m = RegExp(r'filename="?([^";]+)"?').firstMatch(disp);
    final raw = m?.group(1) ?? Uri.parse(path).pathSegments.last;
    // Solo el nombre (sin carpetas ni caracteres raros).
    final name = raw.split('/').last.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    await deliverFile(name.isEmpty ? 'tupucash-copia' : name, r.bodyBytes, mime: 'application/octet-stream');
  }
}
