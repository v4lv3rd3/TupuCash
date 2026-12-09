import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart' show GZipEncoder;
import 'package:http/browser_client.dart';
import 'package:http/http.dart' as http;

import '../data/net.dart' show maxResponseBytes;
import 'sync_api.dart';

/// En el navegador: `fetch` al servidor (el certificado lo comprueba el navegador; no hay huella que fijar).
Future<(int, String)> transportSend(Uri url, String method,
    {String? token, Object? body, String? pin, required Duration timeout, required Duration connectTimeout, void Function(String)? onFingerprint}) async {
  final client = BrowserClient();
  try {
    final rq = http.Request(method, url)..headers['accept'] = 'application/json';
    if (token != null) rq.headers['authorization'] = 'Bearer $token';
    if (body != null) {
      var bytes = utf8.encode(jsonEncode(body));
      rq.headers['content-type'] = 'application/json';
      if (bytes.length > 4096) {
        bytes = Uint8List.fromList(GZipEncoder().encode(bytes));
        rq.headers['content-encoding'] = 'gzip';
      }
      rq.bodyBytes = bytes;
    }
    final rs = await client.send(rq).timeout(timeout);
    final b = BytesBuilder(copy: false);
    await for (final c in rs.stream.timeout(timeout * 4)) {
      b.add(c);
      if (b.length > maxResponseBytes) throw const SyncError(0, 'offline', 'too_large');
    }
    return (rs.statusCode, utf8.decode(b.takeBytes(), allowMalformed: true));
  } on TimeoutException {
    throw const SyncError(0, 'offline', 'timeout');
  } on http.ClientException catch (e) {
    throw SyncError(0, 'offline', e.message);
  } finally {
    client.close();
  }
}
