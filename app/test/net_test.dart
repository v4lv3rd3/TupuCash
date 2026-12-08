import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tupucash/data/net.dart';

/// Un servidor malicioso (o roto) que manda una «bomba» comprimida: pocos KB que serían cientos de MB. La app corta en
/// cuanto pasa del tope, sin llenar la memoria.
void main() {
  test('respuesta comprimida enorme: se corta en el tope', () async {
    final bomb = gzip.encode(Uint8List(300 * 1024 * 1024));
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((rq) {
      rq.response.headers
        ..set('content-encoding', 'gzip')
        ..contentType = ContentType.json;
      rq.response.add(rq.uri.path == '/ok' ? gzip.encode('{"ok":true}'.codeUnits) : bomb);
      rq.response.close();
    });
    final client = HttpClient();
    addTearDown(client.close);
    final rs = await (await client.getUrl(Uri.parse('http://127.0.0.1:${server.port}/'))).close();
    await expectLater(readCapped(rs, max: 8 * 1024 * 1024), throwsA(isA<HttpException>()));
    // Lo normal se lee entero.
    final ok = await (await client.getUrl(Uri.parse('http://127.0.0.1:${server.port}/ok'))).close();
    expect(await readCapped(ok), '{"ok":true}');
  });
}
