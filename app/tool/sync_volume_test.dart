import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tupucash/core/ids.dart';
import 'package:tupucash/data/db.dart';
import 'package:tupucash/data/repository.dart';
import 'package:tupucash/sync/sync_api.dart';
import 'package:tupucash/sync/sync_db.dart';
import 'package:tupucash/sync/sync_engine.dart';
import 'package:tupucash_server/tupucash_server.dart' as srv;

/// Volumen real: años de datos inventados (N movimientos con 2 líneas) contra el servidor real. Mide la primera subida y
/// la primera bajada en otro dispositivo. flutter test tool/sync_volume_test.dart  (TXNS=40000 para elegir cuántos)
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  test('volumen', () async {
    final n = int.parse(Platform.environment['TXNS'] ?? '40000');
    final dir = Directory.systemTemp.createTempSync('tupu-vol');
    final server = await srv.startServer(srv.ServerConfig(dataDir: dir.path, port: 0, bind: '127.0.0.1'));
    final base = parseServerAddress('127.0.0.1:${server.http.port}');
    final pin = (await SyncApi.probe(base)).fingerprint;

    final dbA = AppDatabase(NativeDatabase.memory());
    final repo = Repository(dbA);
    final jar = await repo.ensureDefaultJar('es');
    final acc = await repo.createAccount(jarId: jar, name: 'Banco', group: 'available', currency: 'EUR', locale: 'es');
    final cats = (await dbA.select(dbA.categories).get()).where((c) => c.kind == 'expense').map((c) => c.id).toList();
    final sw = Stopwatch()..start();
    final start = DateTime(2019);
    await dbA.batch((b) {
      for (var i = 0; i < n; i++) {
        final id = newId(), now = DateTime.now().millisecondsSinceEpoch;
        final d = dateKey(start.add(Duration(hours: i * 4)));
        b.insert(dbA.txns, TxnsCompanion.insert(id: id, createdAt: now, updatedAt: now, jarId: jar, date: d, kind: 'expense', note: Value('nota $i')));
        b.insert(dbA.txnLines, TxnLinesCompanion.insert(id: newId(), createdAt: now, updatedAt: now, jarId: jar, transactionId: id,
            accountId: Value(acc), amountMinor: -(i % 5000), currency: const Value('EUR'), baseMinor: -(i % 5000)));
        b.insert(dbA.txnLines, TxnLinesCompanion.insert(id: newId(), createdAt: now, updatedAt: now, jarId: jar, transactionId: id,
            categoryId: Value(cats[i % cats.length]), amountMinor: i % 5000, currency: const Value('EUR'), baseMinor: i % 5000, sort: const Value(1)));
      }
    });
    // ignore: avoid_print
    print('Datos: $n movimientos (${n * 3} filas) en ${sw.elapsedMilliseconds} ms');

    final r = await SyncApi(base, pin: pin).setup('ana', {'password': 'contraseña1'}, 'A');
    final sA = SyncSession.fromLogin(base, pin, r);
    final sdbA = SyncDb(dbA);
    await sdbA.install();
    await sdbA.enqueueAll();
    sw.reset();
    final up = await SyncEngine(sdbA, sA.api(), userId: sA.userId, node: sA.node).run();
    final upMs = sw.elapsedMilliseconds;

    final dbB = AppDatabase(NativeDatabase.memory());
    await Repository(dbB).ensureDefaultJar('es');
    final rB = await SyncApi(base, pin: pin).login('ana', {'password': 'contraseña1'}, 'B');
    final sB = SyncSession.fromLogin(base, pin, rB);
    final sdbB = SyncDb(dbB);
    await sdbB.install();
    sw.reset();
    final down = await SyncEngine(sdbB, sB.api(), userId: sB.userId, node: sB.node).run();
    final downMs = sw.elapsedMilliseconds;
    final dbSize = File('${dir.path}/tupucash.sqlite').lengthSync() + (File('${dir.path}/tupucash.sqlite-wal').existsSync() ? File('${dir.path}/tupucash.sqlite-wal').lengthSync() : 0);
    // ignore: avoid_print
    print('Esperando al servidor: subida ${(up.serverMs / 1000).toStringAsFixed(1)} s, bajada ${(down.serverMs / 1000).toStringAsFixed(1)} s');
    // ignore: avoid_print
    print('Primera subida: ${up.pushed} filas en ${(upMs / 1000).toStringAsFixed(1)} s · primera bajada: ${down.pulled} filas en '
        '${(downMs / 1000).toStringAsFixed(1)} s · base del servidor ${(dbSize / 1024 / 1024).toStringAsFixed(1)} MB · '
        'memoria del proceso ${(ProcessInfo.maxRss / 1024 / 1024).toStringAsFixed(0)} MB');
    expect(down.pulled, up.pushed);
    expect(await sdbA.pendingCount(), 0);

    // Una vuelta sin cambios: lo que cuesta mantenerse al día.
    sw.reset();
    await SyncEngine(sdbB, sB.api(), userId: sB.userId, node: sB.node).run();
    // ignore: avoid_print
    print('Vuelta sin cambios: ${sw.elapsedMilliseconds} ms');

    server.backups.cancel();
    await server.http.close(force: true);
    server.store.close();
    await dbA.close();
    await dbB.close();
    dir.deleteSync(recursive: true);
  }, timeout: const Timeout(Duration(minutes: 30)));
}
