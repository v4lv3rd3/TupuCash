import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tupucash/platform/session_store_io.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('session_store'));
  tearDown(() => dir.deleteSync(recursive: true));

  // Fallo de la 0.9.23: con un temporal de nombre fijo, dos guardados a la vez de las claves (`e2e_keys.json`) se
  // pisaban y la sincronización acababa en «PathNotFoundException en session_store_io.dart».
  test('muchas escrituras a la vez: ninguna falla, gana la última y no quedan temporales', () async {
    final store = FileSessionStore(() async => File('${dir.path}/e2e_keys.json'));
    await Future.wait([for (var i = 0; i < 50; i++) store.write('{"n":$i}')]);
    expect(await store.read(), '{"n":49}');
    expect(dir.listSync().map((e) => e.uri.pathSegments.last), ['e2e_keys.json']);
  });

  test('dos almacenes sobre el mismo fichero (como la app y el segundo plano) no se pisan', () async {
    File f() => File('${dir.path}/e2e_keys.json');
    final a = FileSessionStore(() async => f());
    final b = FileSessionStore(() async => f());
    await Future.wait([for (var i = 0; i < 30; i++) (i.isEven ? a : b).write('v$i')]);
    expect(await a.read(), 'v29');
    expect(dir.listSync(), hasLength(1));
  });

  test('borrar y leer sin fichero', () async {
    final store = FileSessionStore(() async => File('${dir.path}/sub/s.json'));
    expect(await store.read(), isNull);
    await store.write('x');
    expect(await store.read(), 'x');
    await store.delete();
    expect(await store.read(), isNull);
  });
}
