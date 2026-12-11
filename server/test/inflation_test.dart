import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:shelf/shelf.dart';
import 'package:test/test.dart';
import 'package:tupucash_core/tupucash_core.dart';
import 'package:tupucash_server/tupucash_server.dart';

/// Una respuesta como la del INE con 14 meses del índice.
Uint8List ineBody() => Uint8List.fromList(utf8.encode(jsonEncode([
      {
        'Nombre': 'Nacional. Índice general. Índice. ',
        'Data': [
          for (var i = 0; i < 14; i++) {'Anyo': 2025 + (i ~/ 12), 'FK_Periodo': i % 12 + 1, 'Valor': 100 + i * 0.2},
        ],
      },
    ])));

Future<(int, String)> send(Handler h, String method, String path, {Object? json, String? token}) async {
  final r = await h(Request(method, Uri.parse('http://x$path'),
      body: json == null ? null : utf8.encode(jsonEncode(json)),
      headers: {'content-type': 'application/json', if (token != null) 'authorization': 'Bearer $token'}));
  return (r.statusCode, await r.readAsString());
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('tupu-infl'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('se pide al INE solo cuando una app la quiere y toca; se guarda y se reparte', () async {
    var calls = 0;
    var t = DateTime(2026, 3, 1, 10);
    Uri? asked;
    final svc = InflationService(
        dataDir: dir.path,
        now: () => t,
        fetch: (u, max) async {
          calls++;
          asked = u;
          expect(max, ineMaxBytes);
          return ineBody();
        });
    expect(calls, 0, reason: 'al arrancar no se pide nada');
    final store = Store.memory();
    final api = Api(store, hasher: PasswordHasher.fast, inflation: svc);
    // Sin sesión, no.
    expect((await send(api.handler, 'GET', '/api/inflation')).$1, 401);
    final (s0, b0) = await send(api.handler, 'POST', '/api/auth/setup', json: {'username': 'ana', 'password': 'contraseña1'});
    expect(s0, 201);
    final token = jsonDecode(b0)['token'] as String;
    final (s, b) = await send(api.handler, 'GET', '/api/inflation', token: token);
    expect(s, 200, reason: b);
    final series = InflationSeries.fromJson((jsonDecode(b) as Map)['series'])!;
    expect(series.points.length, 14);
    expect(series.latest, '2026-02');
    expect(calls, 1);
    expect(asked.toString(), ineInflationUrl);
    expect(File('${dir.path}/inflation.json').existsSync(), isTrue);
    // El mismo día, otra app: no se vuelve a pedir.
    await send(api.handler, 'GET', '/api/inflation', token: token);
    expect(calls, 1);
    // Al reiniciar, lo guardado vale sin pedir.
    t = DateTime(2026, 3, 5);
    final again = InflationService(dataDir: dir.path, now: () => t, fetch: (_, _) async => throw StateError('no debería'));
    expect((await again.get())!.latest, '2026-02');
    store.close();
  });

  test('si el INE falla o contesta otra cosa: 503 la primera vez y no se insiste cada vez', () async {
    var calls = 0;
    final svc = InflationService(
        dataDir: dir.path,
        fetch: (_, _) async {
          calls++;
          return Uint8List.fromList(utf8.encode('{"no": "es la serie"}'));
        });
    final store = Store.memory();
    final api = Api(store, hasher: PasswordHasher.fast, inflation: svc);
    final (_, b0) = await send(api.handler, 'POST', '/api/auth/setup', json: {'username': 'ana', 'password': 'contraseña1'});
    final token = jsonDecode(b0)['token'] as String;
    expect((await send(api.handler, 'GET', '/api/inflation', token: token)).$1, 503);
    expect(svc.error, 'formato');
    expect((await send(api.handler, 'GET', '/api/inflation', token: token)).$1, 503);
    expect(calls, 1, reason: 'tras un fallo se espera una hora');
    // Sin servicio de inflación: 503.
    final bare = Api(Store.memory(), hasher: PasswordHasher.fast);
    final (_, b1) = await send(bare.handler, 'POST', '/api/auth/setup', json: {'username': 'eva', 'password': 'contraseña1'});
    expect((await send(bare.handler, 'GET', '/api/inflation', token: jsonDecode(b1)['token'] as String)).$1, 503);
    store.close();
  });
}
