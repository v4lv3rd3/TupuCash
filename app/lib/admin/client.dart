import 'dart:convert';

import 'package:http/http.dart' as http;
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

  AdminClient([http.Client? client]) : _http = client ?? http.Client();

  Uri _u(String path) => Uri.base.resolve('/admin/api/$path');

  static const _headers = {'content-type': 'application/json', 'x-tupucash-admin': '1'};

  Future<Map<String, dynamic>> call(String method, String path, [Object? body]) async {
    final http.Response r;
    try {
      final rq = http.Request(method, _u(path))..headers.addAll(_headers);
      if (body != null) rq.body = jsonEncode(body);
      r = await http.Response.fromStream(await _http.send(rq));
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

  Future<Map<String, dynamic>> get(String path) => call('GET', path);
  Future<Map<String, dynamic>> post(String path, [Object? body]) => call('POST', path, body ?? const {});
  Future<Map<String, dynamic>> patch(String path, Object body) => call('PATCH', path, body);
  Future<Map<String, dynamic>> put(String path, Object body) => call('PUT', path, body);
  Future<Map<String, dynamic>> delete(String path, [Object? body]) => call('DELETE', path, body);

  /// Sube un fichero tal cual (una copia).
  Future<Map<String, dynamic>> upload(String path, List<int> bytes) async {
    final http.Response r;
    try {
      r = await _http.post(_u(path), headers: {'content-type': 'application/octet-stream', 'x-tupucash-admin': '1'}, body: bytes);
    } catch (_) {
      throw const AdminError(0, 'network');
    }
    return _decode(r);
  }

  /// Descarga con el navegador (la cookie va sola: es el mismo origen).
  void download(String path) => browserDownload(_u(path).toString());
}
