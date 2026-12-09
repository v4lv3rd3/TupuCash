import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../data/net.dart';
import 'sync_api.dart';

/// Envía una petición y devuelve el código y el cuerpo (texto). Con [onFingerprint], acepta cualquier certificado y
/// avisa de su huella (solo para leer `/api/info` la primera vez); si no, solo el de huella [pin] o uno de una autoridad
/// conocida. Los fallos de red salen como [SyncError].
Future<(int, String)> transportSend(Uri url, String method,
    {String? token, Object? body, String? pin, required Duration timeout, required Duration connectTimeout, void Function(String)? onFingerprint}) async {
  final client = HttpClient()
    ..connectionTimeout = connectTimeout
    ..idleTimeout = const Duration(seconds: 15)
    ..badCertificateCallback = (cert, host, port) {
      final fp = certFingerprint(cert.der);
      if (onFingerprint != null) {
        onFingerprint(fp);
        return true;
      }
      return pin != null && fp == pin;
    };
  try {
    final rq = await client.openUrl(method, url).timeout(timeout);
    rq.headers.set('accept', 'application/json');
    if (token != null) rq.headers.set('authorization', 'Bearer $token');
    if (body != null) {
      var bytes = utf8.encode(jsonEncode(body));
      rq.headers.contentType = ContentType.json;
      if (bytes.length > 4096) {
        bytes = Uint8List.fromList(gzip.encode(bytes));
        rq.headers.set('content-encoding', 'gzip');
      }
      rq.contentLength = bytes.length;
      rq.add(bytes);
    }
    final rs = await rq.close().timeout(timeout);
    final text = await readCapped(rs).timeout(timeout * 4);
    return (rs.statusCode, text);
  } on HandshakeException {
    throw const SyncError(0, 'certificate');
  } on TlsException {
    throw const SyncError(0, 'certificate');
  } on SocketException catch (e) {
    throw SyncError(0, 'offline', e.message);
  } on TimeoutException {
    throw const SyncError(0, 'offline', 'timeout');
  } on HttpException catch (e) {
    throw SyncError(0, 'offline', e.message);
  } finally {
    client.close(force: onFingerprint != null);
  }
}
