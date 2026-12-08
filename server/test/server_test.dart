import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:test/test.dart';
import 'package:tupucash_core/tupucash_core.dart';
import 'package:tupucash_server/tupucash_server.dart';

/// Cliente mínimo contra el handler (sin red).
class C {
  final Handler h;
  String? token;
  C(this.h, [this.token]);

  Future<(int, Map<String, dynamic>)> call(String method, String path, [Object? body]) async {
    final r = await h(Request(method, Uri.parse('http://x$path'),
        body: body == null ? null : jsonEncode(body),
        headers: {if (token != null) 'authorization': 'Bearer $token', 'content-type': 'application/json'}));
    final text = await r.readAsString();
    return (r.statusCode, text.startsWith('{') ? jsonDecode(text) as Map<String, dynamic> : <String, dynamic>{});
  }

  Future<C> login(String u, String p, [String device = 'móvil']) async {
    final (s, b) = await call('POST', '/api/auth/login', {'username': u, 'password': p, 'device': {'name': device, 'platform': 'android'}});
    expect(s, 200, reason: '$b');
    return C(h, b['token'] as String);
  }

  Future<Map<String, dynamic>> push(List<SyncChange> cs) async {
    final (s, b) = await call('POST', '/api/sync/push', {'protocol': syncProtocolVersion, 'changes': [for (final c in cs) c.toJson()]});
    expect(s, 200, reason: '$b');
    return b;
  }

  Future<Map<String, dynamic>> pull([Map<String, int> cursors = const {}, int? limit]) async {
    final (s, b) = await call('POST', '/api/sync/pull', {'protocol': syncProtocolVersion, 'cursors': cursors, 'limit': ?limit});
    expect(s, 200, reason: '$b');
    return b;
  }
}

SyncChange ch(String scope, String table, String id, Map<String, Object?> data, Hlc clock) {
  // Como la app: cada fila de una hucha dice de cuál es.
  final d = {if (Scope.isJar(scope) && table != 'jars') 'jar_id': Scope.idOf(scope), ...data};
  return SyncChange(scope: scope, table: table, id: id, row: SyncRow(d, {for (final k in d.keys) k: clock.toString()}));
}

void main() {
  late Store store;
  late Api api;
  late C anon;

  setUp(() {
    store = Store.memory();
    api = Api(store, hasher: PasswordHasher.fast);
    anon = C(api.handler);
  });
  tearDown(() => store.close());

  Future<C> setupAdmin() async {
    final (s, b) = await anon.call('POST', '/api/auth/setup', {'username': 'ana', 'password': 'contraseña1'});
    expect(s, 201, reason: '$b');
    return C(api.handler, b['token'] as String);
  }

  test('info y primera cuenta (solo una vez)', () async {
    var (s, b) = await anon.call('GET', '/api/info');
    expect(b['needsSetup'], true);
    expect(b['protocol'], syncProtocolVersion);
    final admin = await setupAdmin();
    (s, b) = await anon.call('POST', '/api/auth/setup', {'username': 'otro', 'password': 'contraseña1'});
    expect(s, 409);
    (s, b) = await admin.call('GET', '/api/me');
    expect(b['user']['isAdmin'], true);
    (s, b) = await anon.call('GET', '/api/info');
    expect(b['needsSetup'], false);
    expect(b['serverId'], store.serverId, reason: 'identificador fijo del servidor');
    expect(store.serverId, Store(store.db).serverId, reason: 'no cambia al volver a abrir');
  });

  test('login, contraseña mala, sin token y cierre de sesión', () async {
    await setupAdmin();
    var (s, _) = await anon.call('POST', '/api/auth/login', {'username': 'ana', 'password': 'mala-mala'});
    expect(s, 401);
    (s, _) = await anon.call('POST', '/api/auth/login', {'username': 'nadie', 'password': 'mala-mala'});
    expect(s, 401);
    (s, _) = await anon.call('GET', '/api/me');
    expect(s, 401);
    final c = await anon.login('ANA', 'contraseña1'); // sin distinguir mayúsculas
    (s, _) = await c.call('GET', '/api/me');
    expect(s, 200);
    await c.call('POST', '/api/auth/logout');
    (s, _) = await c.call('GET', '/api/me');
    expect(s, 401);
  });

  test('frena a quien prueba contraseñas', () async {
    await setupAdmin();
    for (var i = 0; i < 5; i++) {
      await anon.call('POST', '/api/auth/login', {'username': 'ana', 'password': 'mala-$i-xx'});
    }
    final (s, _) = await anon.call('POST', '/api/auth/login', {'username': 'ana', 'password': 'contraseña1'});
    expect(s, 429);
  });

  test('registro cerrado por defecto; el admin crea, desactiva y revoca', () async {
    final admin = await setupAdmin();
    var (s, b) = await anon.call('POST', '/api/auth/register', {'username': 'luis', 'password': 'contraseña2'});
    expect(s, 403);
    (s, b) = await admin.call('POST', '/api/admin/users', {'username': 'luis', 'password': 'contraseña2'});
    expect(s, 201);
    final luisId = b['user']['id'] as String;
    final luis = await anon.login('luis', 'contraseña2');
    (s, _) = await luis.call('GET', '/api/admin/users');
    expect(s, 403);
    (s, _) = await admin.call('PATCH', '/api/admin/users/$luisId', {'disabled': true});
    expect(s, 200);
    (s, _) = await luis.call('GET', '/api/me');
    expect(s, 401, reason: 'al desactivar se cierran sus sesiones');
    (s, _) = await anon.call('POST', '/api/auth/login', {'username': 'luis', 'password': 'contraseña2'});
    expect(s, 401);
  });

  test('dos dispositivos del mismo usuario se sincronizan; los cursores evitan repetir', () async {
    await setupAdmin();
    final m1 = await anon.login('ana', 'contraseña1', 'móvil');
    final m2 = await anon.login('ana', 'contraseña1', 'tablet');
    final me = (await m1.call('GET', '/api/me')).$2['user']['id'] as String;
    final t = Hlc(DateTime(2026).millisecondsSinceEpoch, 0, 'm1');
    final r = await m1.push([
      ch(Scope.jar('J1'), 'jars', 'J1', {'name': 'Personal'}, t),
      ch(Scope.jar('J1'), 'transactions', 'T1', {'amount': -500, 'note': 'pan'}, t),
      ch(Scope.user(me), 'settings', 'theme', {'value': 'dark'}, t),
    ]);
    expect(r['accepted'], 3);
    expect(r['rejected'], isEmpty);
    var p = await m2.pull();
    expect((p['changes'] as List).length, 3);
    expect(p['more'], false);
    final cursors = (p['cursors'] as Map).cast<String, int>();
    p = await m2.pull(cursors);
    expect(p['changes'], isEmpty);

    // Repetir lo mismo no genera cambios nuevos.
    await m1.push([ch(Scope.jar('J1'), 'transactions', 'T1', {'amount': -500, 'note': 'pan'}, t)]);
    expect((await m2.pull(cursors))['changes'], isEmpty);

    // Edición concurrente de campos distintos: se conservan las dos.
    await m1.push([ch(Scope.jar('J1'), 'transactions', 'T1', {'amount': -650}, Hlc(t.millis + 10, 0, 'm1'))]);
    await m2.push([ch(Scope.jar('J1'), 'transactions', 'T1', {'note': 'pan y leche'}, Hlc(t.millis + 5, 0, 'm2'))]);
    p = await m2.pull(cursors);
    final row = (p['changes'] as List).single as Map;
    expect(row['data'], {'jar_id': 'J1', 'amount': -650, 'note': 'pan y leche'});

    // Mismo campo: gana el reloj mayor aunque llegue antes.
    await m2.push([ch(Scope.jar('J1'), 'transactions', 'T1', {'amount': -700}, Hlc(t.millis + 30, 0, 'm2'))]);
    await m1.push([ch(Scope.jar('J1'), 'transactions', 'T1', {'amount': -800}, Hlc(t.millis + 20, 0, 'm1'))]);
    expect(store.row(Scope.jar('J1'), 'transactions', 'T1')!.data['amount'], -700);
  });

  test('las huchas y ajustes de otro usuario no se ven ni se tocan', () async {
    final admin = await setupAdmin();
    await admin.call('POST', '/api/admin/users', {'username': 'luis', 'password': 'contraseña2'});
    final luis = await anon.login('luis', 'contraseña2');
    final me = (await admin.call('GET', '/api/me')).$2['user']['id'] as String;
    final t = Hlc(1, 0, 'a');
    await admin.push([ch(Scope.jar('J1'), 'jars', 'J1', {'name': 'Personal'}, t)]);
    final r = await luis.push([
      ch(Scope.jar('J1'), 'transactions', 'X', {'amount': 1}, t), // hucha de Ana
      ch(Scope.jar('J1'), 'jars', 'J1', {'name': 'Mía'}, t), // intentar adueñarse
      ch(Scope.user(me), 'settings', 'theme', {'value': 'x'}, t), // ajustes de Ana
      ch(Scope.jar('J9'), 'transactions', 'Y', {'amount': 1}, t), // hucha sin subir
    ]);
    expect(r['accepted'], 0);
    expect([for (final x in r['rejected'] as List) x['reason']], ['forbidden', 'forbidden', 'forbidden', 'unknown_jar']);
    final p = await luis.pull();
    expect(p['changes'], isEmpty);
    expect(store.row(Scope.jar('J1'), 'jars', 'J1')!.data['name'], 'Personal');
  });

  test('paginación con límite', () async {
    await setupAdmin();
    final c = await anon.login('ana', 'contraseña1');
    final t = Hlc(1, 0, 'a');
    await c.push([
      ch(Scope.jar('J'), 'jars', 'J', {'name': 'x'}, t),
      for (var i = 0; i < 25; i++) ch(Scope.jar('J'), 'transactions', 'T$i', {'amount': i}, t),
    ]);
    var cursors = <String, int>{};
    final seen = <String>{};
    var rounds = 0;
    while (true) {
      final p = await c.pull(cursors, 10);
      for (final x in p['changes'] as List) {
        seen.add(x['id'] as String);
      }
      cursors = (p['cursors'] as Map).cast<String, int>();
      rounds++;
      if (p['more'] != true) break;
    }
    expect(seen.length, 26);
    expect(rounds, 3);
  });

  test('rechaza protocolo distinto, lotes enormes y JSON roto', () async {
    await setupAdmin();
    final c = await anon.login('ana', 'contraseña1');
    var (s, _) = await c.call('POST', '/api/sync/pull', {'protocol': 99});
    expect(s, 426);
    (s, _) = await c.call('POST', '/api/sync/push', {
      'protocol': syncProtocolVersion,
      'changes': [for (var i = 0; i < Api.maxBatch + 1; i++) ch('j:J', 't', '$i', {'a': 1}, Hlc(1, 0, 'a')).toJson()],
    });
    expect(s, 413);
    final r = await api.handler(Request('POST', Uri.parse('http://x/api/sync/push'),
        body: '{no es json', headers: {'authorization': 'Bearer ${c.token}'}));
    expect(r.statusCode, 400);
  });

  test('acepta cuerpos comprimidos (gzip) y guarda los relojes compactos', () async {
    await setupAdmin();
    final c = await anon.login('ana', 'contraseña1');
    final t = Hlc(1, 0, 'a');
    final body = jsonEncode({
      'protocol': syncProtocolVersion,
      'changes': [ch(Scope.jar('J'), 'jars', 'J', {'name': 'x', 'color': 1, 'base_currency': 'EUR'}, t).toJson()],
    });
    final r = await api.handler(Request('POST', Uri.parse('http://x/api/sync/push'),
        body: gzip.encode(utf8.encode(body)), headers: {'authorization': 'Bearer ${c.token}', 'content-encoding': 'gzip'}));
    expect(r.statusCode, 200, reason: await r.readAsString());
    final stored = store.db.select('SELECT clock FROM rows').first['clock'] as String;
    expect(stored, '{"*":"${t.toString()}"}');
    expect(store.row(Scope.jar('J'), 'jars', 'J')!.clock, {'name': '$t', 'color': '$t', 'base_currency': '$t'});
  });

  test('registro: una línea por petición, sin nombres, contraseñas, tokens ni datos', () async {
    final lines = <String>[];
    final logged = Api(store, hasher: PasswordHasher.fast, log: ServerLog(level: LogLevel.debug, sink: lines.add));
    final c0 = C(logged.handler);
    await c0.call('POST', '/api/auth/setup', {'username': 'ana', 'password': 'contraseña1'});
    final c = await c0.login('ana', 'contraseña1');
    await c0.call('POST', '/api/auth/login', {'username': 'ana', 'password': 'equivocada'});
    final t = Hlc(DateTime.now().millisecondsSinceEpoch, 0, 'a');
    await c.push([
      ch(Scope.jar('J'), 'jars', 'J', {'name': 'Hucha secreta'}, t),
      ch(Scope.jar('J'), 'transactions', 'T', {'note': 'regalo sorpresa', 'amount': -4321}, t),
    ]);
    await c.pull();
    final all = lines.join('\n');
    expect(all, contains('POST /api/sync/push 200'));
    expect(all, contains('subida: 2 filas, 2 con cambios, 0 rechazadas'));
    expect(all, contains('cambios por tabla:'));
    expect(all, contains('bajada: 2 filas'));
    expect(all, contains('acceso fallido'));
    for (final secret in ['ana', 'contraseña1', 'equivocada', c.token!, 'Hucha secreta', 'regalo sorpresa', '4321']) {
      expect(all, isNot(contains(secret)), reason: 'el registro no debe contener «$secret»');
    }
  });

  test('un dispositivo con la hora adelantada no puede imponer sus cambios', () async {
    await setupAdmin();
    final c = await anon.login('ana', 'contraseña1');
    final now = DateTime.now().millisecondsSinceEpoch;
    final r = await c.push([
      ch(Scope.jar('J'), 'jars', 'J', {'name': 'bien'}, Hlc(now, 0, 'a')),
      ch(Scope.jar('J'), 'transactions', 'T', {'amount': 1}, Hlc(now + const Duration(days: 365).inMilliseconds, 0, 'a')),
    ]);
    expect(r['accepted'], 1);
    expect([for (final x in r['rejected'] as List) x['reason']], ['clock_ahead']);
    expect(store.row(Scope.jar('J'), 'transactions', 'T'), isNull);
    expect(r['time'], isA<int>());
  });

  test('registros de errores de las apps: cada dispositivo envía los suyos y solo el admin los ve', () async {
    final admin = await setupAdmin();
    await admin.call('POST', '/api/admin/users', {'username': 'luis', 'password': 'contraseña2'});
    final luis = await anon.login('luis', 'contraseña2', 'Galaxy Tab');
    var (s, b) = await luis.call('POST', '/api/logs', {
      'app': '0.9.4',
      'platform': 'android 16',
      'lines': ['2026-12-07T15:38:12 sync    bajadas 0', '2026-12-07T15:38:13 sin capturar ERROR DriftRemoteException', 'x' * 900],
    });
    expect(s, 200, reason: '$b');
    (s, _) = await anon.call('POST', '/api/logs', {'lines': ['a']});
    expect(s, 401, reason: 'hace falta sesión');
    (s, _) = await luis.call('POST', '/api/logs', {'lines': []});
    expect(s, 400);
    (s, _) = await luis.call('GET', '/api/admin/logs');
    expect(s, 403, reason: 'solo el administrador');
    (s, b) = await admin.call('GET', '/api/admin/logs');
    expect(s, 200);
    final d = (b['devices'] as List).single as Map;
    expect((d['user'], d['device'], d['app'], d['reports'], d['errors']), ('luis', 'Galaxy Tab', '0.9.4', 1, 1));
    (s, b) = await admin.call('GET', '/api/admin/logs?device=${d['deviceId']}');
    final log = (b['logs'] as List).single as Map;
    expect((log['lines'] as List).length, 3);
    expect(((log['lines'] as List)[2] as String).length, Api.maxLogLine, reason: 'las líneas larguísimas se recortan');
  });

  test('registros de errores: se guardan como mucho ${Store.logsPerDevice} envíos por dispositivo', () async {
    final admin = await setupAdmin();
    for (var i = 0; i < Store.logsPerDevice + 5; i++) {
      await admin.call('POST', '/api/logs', {'lines': ['l$i']});
    }
    final d = store.clientLogDevices().single;
    expect(d['reports'], Store.logsPerDevice);
    expect(store.clientLogs(deviceId: d['deviceId'] as String, limit: 1).single['lines'], ['l${Store.logsPerDevice + 4}']);
  });

  test('contraseñas Argon2id: verifica la buena y no la mala', () {
    final h = PasswordHasher.fast.hash('secreto123');
    expect(h, startsWith(r'$argon2id$v=19$m=64,t=1,p=1$'));
    expect(PasswordHasher.fast.verify('secreto123', h), true);
    expect(PasswordHasher.fast.verify('secreto124', h), false);
  });

  test('copias de seguridad: guarda las N más recientes', () async {
    final dir = Directory.systemTemp.createTempSync('tupu-bk');
    addTearDown(() => dir.deleteSync(recursive: true));
    await setupAdmin();
    final b = Backups(store, dir.path, keep: 2);
    for (var i = 0; i < 3; i++) {
      final p = b.run();
      // Nombres distintos aunque vayan en el mismo segundo.
      File(p).renameSync('${dir.path}/tupucash-2026010$i-000000.sqlite');
    }
    b.run();
    expect(b.list().length, 2);
  });

  test('recuperar una copia: aunque queden escrituras pendientes de un corte, queda exactamente la copia', () async {
    final dir = Directory.systemTemp.createTempSync('tupu-restore');
    addTearDown(() => dir.deleteSync(recursive: true));
    final st = Store.open('${dir.path}/tupucash.sqlite');
    final epoch0 = st.epoch;
    st.addUser('u1', 'ana', 'x');
    st.backupTo('${dir.path}/copia.sqlite');
    st.addUser('u2', 'luis', 'x'); // después de la copia (queda en el -wal: no se cierra, como en un corte)
    expect(File('${dir.path}/tupucash.sqlite-wal').existsSync(), true);
    expect(() => restoreBackup(dir.path, '${dir.path}/no-existe.sqlite'), throwsArgumentError);
    File('${dir.path}/basura.sqlite').writeAsStringSync('hola');
    expect(() => restoreBackup(dir.path, '${dir.path}/basura.sqlite'), throwsFormatException);
    final before = restoreBackup(dir.path, '${dir.path}/copia.sqlite');
    final back = Store.open('${dir.path}/tupucash.sqlite');
    expect(back.users().map((u) => u.username), ['ana']);
    expect(back.epoch, isNot(epoch0), reason: 'época nueva para que los dispositivos le devuelvan lo suyo');
    back.close();
    final saved = Store.open(before!);
    expect(saved.users().map((u) => u.username).toSet(), {'ana', 'luis'}, reason: 'lo de antes, completo');
    saved.close();
  });

  test('servidor real con certificado propio: la huella coincide y el login funciona', () async {
    final dir = Directory.systemTemp.createTempSync('tupu-srv');
    addTearDown(() => dir.deleteSync(recursive: true));
    final s = await startServer(ServerConfig(dataDir: dir.path, port: 0, bind: '127.0.0.1', adminPort: 0));
    addTearDown(() async {
      s.backups.cancel();
      await s.http.close(force: true);
      await s.admin?.close(force: true);
      s.store.close();
    });
    String? seen;
    final client = HttpClient()
      ..badCertificateCallback = (cert, host, port) {
        seen = fingerprintOfDer(cert.der);
        return seen == s.fingerprint;
      };
    final rq = await client.getUrl(Uri.parse('https://127.0.0.1:${s.http.port}/api/info'));
    final rs = await rq.close();
    final body = jsonDecode(await rs.transform(utf8.decoder).join()) as Map;
    expect(body['name'], 'TupuCash');
    expect(seen, s.fingerprint);
    // El certificado sobrevive a un reinicio (la app lo tiene fijado).
    expect(loadOrCreateSelfSigned(dir.path).fingerprint, s.fingerprint);
    // El panel, en su propio puerto (mismo certificado); su API no existe en el puerto de sincronización.
    expect(s.admin, isNotNull);
    expect(s.admin!.port, isNot(s.http.port));
    final page = await (await client.getUrl(Uri.parse('https://127.0.0.1:${s.admin!.port}/'))).close();
    expect(page.statusCode, 200);
    expect(page.headers.value('content-security-policy'), contains("frame-ancestors 'none'"));
    await page.drain<void>();
    final api = await (await client.getUrl(Uri.parse('https://127.0.0.1:${s.http.port}/admin/api/summary'))).close();
    expect(api.statusCode, 404);
    await api.drain<void>();
    client.close(force: true);
  });
}
