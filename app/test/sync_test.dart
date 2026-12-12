import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tupucash/data/backup.dart';
import 'package:tupucash/data/db.dart';
import 'package:tupucash/data/repository.dart';
import 'package:tupucash/data/txn_extras.dart';
import 'package:tupucash/core/debug_log.dart';
import 'package:tupucash/sync/error_report.dart';
import 'package:tupucash/sync/sync_api.dart';
import 'package:tupucash/sync/sync_db.dart';
import 'package:tupucash/sync/sync_engine.dart';
import 'package:tupucash_core/tupucash_core.dart';
import 'package:tupucash_server/tupucash_server.dart' as srv;

/// Un cliente que se corta (como si cayera la red o se apagara el servidor) tras [okCalls] subidas o bajadas.
class FlakyApi extends SyncApi {
  final String failOn;
  int okCalls;
  FlakyApi(SyncApi base, {required this.failOn, this.okCalls = 1}) : super(base.base, pin: base.pin, token: base.token);

  void _maybeFail(String what) {
    if (what != failOn) return;
    if (okCalls-- <= 0) throw const SyncError(0, 'offline', 'corte simulado');
  }

  @override
  Future<({int accepted, List<SyncRejection> rejected})> push(List<SyncChange> changes) {
    _maybeFail('push');
    return super.push(changes);
  }

  @override
  Future<({List<SyncChange> changes, Map<String, int> cursors, bool more, String? epoch, List<String>? scopes})> pull(Map<String, int> cursors,
      {int limit = 1000, Set<String> skip = const {}}) {
    _maybeFail('pull');
    return super.pull(cursors, limit: limit, skip: skip);
  }
}

/// Un «móvil»: su base de datos y su sesión con el servidor.
class Device {
  final AppDatabase db = AppDatabase(NativeDatabase.memory());
  late final Repository repo = Repository(db);
  late final SyncDb sdb = SyncDb(db);
  late SyncSession session;
  String? practiceJar;

  Future<SyncReport> sync({SyncApi? api, int Function()? now}) async {
    final r = await SyncEngine(sdb, api ?? session.api(), userId: session.userId, node: session.node, practiceJar: practiceJar, now: now).run();
    if (await sdb.meta('replaceLocal') == '1') {
      await sdb.dropUnsynced();
      await sdb.setMeta('replaceLocal', '0');
    }
    return r;
  }

  /// Todas las filas de todas las tablas (sin la columna local `clock`), para comparar dispositivos.
  Future<Map<String, List<Map<String, Object?>>>> dump() async => {
        for (final t in sdb.dataTables)
          t: [
            for (final r in await db.customSelect('SELECT * FROM "$t" ORDER BY id').get()) Map.of(r.data)..remove('clock'),
          ],
      };

  Future<int> count(String sql) async => (await db.customSelect(sql).getSingle()).data.values.first as int;
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late Directory dir;
  late ({HttpServer http, HttpServer? admin, String? fingerprint, srv.Store store, srv.Backups backups}) server;
  late Uri base;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('tupu-sync');
    server = await srv.startServer(srv.ServerConfig(dataDir: dir.path, port: 0, bind: '127.0.0.1', adminAllow: 'off'));
    base = parseServerAddress('127.0.0.1:${server.http.port}');
  });
  tearDown(() async {
    server.backups.cancel();
    await server.http.close(force: true);
    server.store.close();
    dir.deleteSync(recursive: true);
  });

  Future<Device> login(Device d, {bool setup = false}) async {
    final probe = await SyncApi.probe(base);
    expect(probe.fingerprint, server.fingerprint, reason: 'la app ve la misma huella que enseña el servidor');
    final api = SyncApi(base, pin: probe.fingerprint);
    final r = setup ? await api.setup('ana', {'password': 'contraseña1'}, 'test') : await api.login('ana', {'password': 'contraseña1'}, 'test');
    d.session = SyncSession.fromLogin(base, probe.fingerprint, r, serverId: probe.serverId);
    await d.sdb.install();
    return d;
  }

  test('sin la huella fijada no se conecta (certificado propio)', () async {
    final api = SyncApi(base); // sin pin
    await expectLater(api.call('GET', '/api/info'), throwsA(isA<SyncError>().having((e) => e.code, 'code', 'certificate')));
    final wrong = SyncApi(base, pin: 'AA:BB');
    await expectLater(wrong.call('GET', '/api/info'), throwsA(isA<SyncError>().having((e) => e.code, 'code', 'certificate')));
  });

  test('dos móviles: primera subida, «usar lo del servidor», ediciones, borrados y ajustes', () async {
    // ── Móvil A con datos.
    final a = Device();
    final jar = await a.repo.ensureDefaultJar('es');
    final acc = await a.repo.createAccount(jarId: jar, name: 'Banco', group: 'available', currency: 'EUR', openingMinor: 100000, locale: 'es');
    final cat = (await a.db.select(a.db.categories).get()).firstWhere((c) => c.kind == 'expense').id;
    final t1 = await a.repo.addIncomeExpense(jarId: jar, kind: 'expense', accountId: acc, currency: 'EUR', split: [(cat, 1250)], date: '2026-12-01', note: 'pan');
    await a.repo.setPref('theme', 'light');
    await a.repo.setPref('pin', 'secreto'); // del dispositivo: no viaja
    await login(a, setup: true);
    await a.sdb.enqueueAll();
    var r = await a.sync();
    expect(r.pushed, greaterThan(10));
    expect(r.rejected, 0);
    expect(await a.sdb.pendingCount(), 0);

    // ── Móvil B, recién instalado (con su propia hucha por defecto): se queda con lo del servidor.
    final b = Device();
    final bJar = await b.repo.ensureDefaultJar('es');
    await login(b);
    await b.sdb.setMeta('replaceLocal', '1');
    r = await b.sync();
    expect(r.pulled, greaterThan(10));
    expect(await b.count("SELECT COUNT(*) FROM jars WHERE id = '$bJar'"), 0, reason: 'su hucha vacía desaparece');
    expect(await b.dump(), await a.dump());
    final bPrefs = await b.repo.readPrefs();
    expect(bPrefs['theme'], 'light');
    expect(bPrefs['pin'], isNull);

    // ── Ediciones en los dos, campos distintos del mismo movimiento: se conservan ambas.
    await (a.db.update(a.db.txns)..where((t) => t.id.equals(t1))).write(TxnsCompanion(note: const Value('pan y leche'), updatedAt: Value(DateTime.now().millisecondsSinceEpoch)));
    await (b.db.update(b.db.txns)..where((t) => t.id.equals(t1))).write(TxnsCompanion(date: const Value('2026-12-02'), updatedAt: Value(DateTime.now().millisecondsSinceEpoch)));
    final t2 = await b.repo.addIncomeExpense(jarId: jar, kind: 'expense', accountId: acc, currency: 'EUR', split: [(cat, 300)], date: '2026-12-03', note: 'café');
    await a.sync();
    await b.sync();
    await a.sync();
    expect(await a.dump(), await b.dump());
    final txn = await (a.db.select(a.db.txns)..where((t) => t.id.equals(t1))).getSingle();
    expect((txn.note, txn.date), ('pan y leche', '2026-12-02'));
    expect(await a.count("SELECT COUNT(*) FROM transactions WHERE id = '$t2'"), 1);

    // ── A la papelera en B; borrar del todo en A.
    await b.repo.deleteTxn(t2);
    await b.sync();
    await a.sync();
    expect(await a.count("SELECT COUNT(*) FROM transactions WHERE id = '$t2' AND deleted_at IS NOT NULL"), 1);
    await TxnExtras(a.repo).purgeTxn(t1);
    await a.sync();
    await b.sync();
    expect(await b.count("SELECT COUNT(*) FROM transactions WHERE id = '$t1'"), 0);
    expect(await b.count("SELECT COUNT(*) FROM transaction_lines WHERE transaction_id = '$t1'"), 0);
    expect(await a.dump(), await b.dump());

    // ── Lo de bajar no se vuelve a subir.
    expect(await a.sdb.pendingCount(), 0);
    expect(await b.sdb.pendingCount(), 0);
    r = await b.sync();
    expect((r.pulled, r.pushed), (0, 0));
  });

  test('un móvil que estuvo sin conexión no pisa un cambio posterior hecho en otro', () async {
    final a = Device(), b = Device();
    final jar = await a.repo.ensureDefaultJar('es');
    final acc = await a.repo.createAccount(jarId: jar, name: 'Banco', group: 'available', currency: 'EUR', locale: 'es');
    await login(a, setup: true);
    await a.sdb.enqueueAll();
    await a.sync();
    await login(b);
    await b.sdb.setMeta('replaceLocal', '1');
    await b.sync();

    // A renombra el lunes (sin conexión); B lo renombra el martes y sincroniza; A se conecta el miércoles.
    // Momentos relativos a ahora (siempre después de crear la cuenta): con fechas fijas la prueba dependía del día.
    await Future<void>.delayed(const Duration(milliseconds: 5));
    final monday = DateTime.now().millisecondsSinceEpoch;
    await Future<void>.delayed(const Duration(milliseconds: 5));
    final tuesday = DateTime.now().millisecondsSinceEpoch;
    await a.db.customStatement('UPDATE accounts SET name = ?, updated_at = ? WHERE id = ?', ['Lunes', monday, acc]);
    await b.db.customStatement('UPDATE accounts SET name = ?, updated_at = ? WHERE id = ?', ['Martes', tuesday, acc]);
    await b.sync();
    await a.sync();
    await b.sync();
    for (final d in [a, b]) {
      expect((await (d.db.select(d.db.accounts)..where((x) => x.id.equals(acc))).getSingle()).name, 'Martes');
    }
  });

  test('el mismo programado generado en dos móviles no se duplica ni pisa lo editado', () async {
    final a = Device(), b = Device();
    final jar = await a.repo.ensureDefaultJar('es');
    final acc = await a.repo.createAccount(jarId: jar, name: 'Banco', group: 'available', currency: 'EUR', locale: 'es');
    final cat = (await a.db.select(a.db.categories).get()).firstWhere((c) => c.kind == 'expense').id;
    await login(a, setup: true);
    await a.sdb.enqueueAll();
    await a.sync();
    await login(b);
    await b.sdb.setMeta('replaceLocal', '1');
    await b.sync();
    // El programado se crea en A y, antes de que B lo baje, B recibe la misma definición por otra vía (p. ej. una
    // copia): los dos generan las mismas ocurrencias, con los mismos IDs, por su cuenta.
    final sid = await a.repo.createSchedule(jarId: jar, kind: 'expense', accountId: acc, categoryId: cat, amountMinor: 5000, startDate: '2026-10-01');
    await a.repo.recurring.runAll();
    final sched = await (a.db.select(a.db.schedules)..where((x) => x.id.equals(sid))).getSingle();
    final occId = (await a.db.customSelect("SELECT id FROM transactions WHERE schedule_id = '$sid' ORDER BY date LIMIT 1").getSingle()).read<String>('id');
    await a.db.customStatement('UPDATE transactions SET note = ?, updated_at = ? WHERE id = ?', ['editada en A', DateTime.now().millisecondsSinceEpoch, occId]);
    await a.sync();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await b.db.into(b.db.schedules).insert(sched.copyWith(lastGenerated: const Value(null)));
    await b.repo.recurring.runAll();
    expect(await b.count("SELECT COUNT(*) FROM transactions WHERE schedule_id = '$sid'"), greaterThan(0));
    await b.sync();
    await a.sync();
    expect(await a.dump(), await b.dump());
    final lines = await b.count("SELECT COUNT(*) FROM transaction_lines l JOIN transactions t ON t.id = l.transaction_id WHERE t.schedule_id = '$sid'");
    final txns = await b.count("SELECT COUNT(*) FROM transactions WHERE schedule_id = '$sid'");
    expect(lines, txns * 2, reason: 'cada ocurrencia, sus dos líneas: ni una más');
    expect((await b.db.customSelect("SELECT note FROM transactions WHERE id = '$occId'").getSingle()).read<String>('note'), 'editada en A');
  });

  test('editar el mismo movimiento en dos móviles sin conexión (nota en uno, importe en otro): una sola línea', () async {
    final a = Device(), b = Device();
    final jar = await a.repo.ensureDefaultJar('es');
    final acc = await a.repo.createAccount(jarId: jar, name: 'Banco', group: 'available', currency: 'EUR', locale: 'es');
    final cat = (await a.db.select(a.db.categories).get()).firstWhere((c) => c.kind == 'expense').id;
    final t = await a.repo.addIncomeExpense(jarId: jar, kind: 'expense', accountId: acc, currency: 'EUR', split: [(cat, 1200)], date: '2026-12-06');
    await login(a, setup: true);
    await a.sdb.enqueueAll();
    await a.sync();
    await login(b);
    await b.sdb.setMeta('replaceLocal', '1');
    await b.sync();
    // Sin conexión: A cambia la nota (y vuelve a guardar el resto igual); B, el importe.
    await a.repo.updateTxn(t, kind: 'expense', accountId: acc, categoryId: cat, amountMinor: 1200, currency: 'EUR', date: '2026-12-06', note: 'billete de metro');
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await b.repo.updateTxn(t, kind: 'expense', accountId: acc, categoryId: cat, amountMinor: 1500, currency: 'EUR', date: '2026-12-06');
    await a.sync();
    await b.sync();
    await a.sync();
    expect(await a.dump(), await b.dump());
    for (final d in [a, b]) {
      final lines = await d.db.customSelect(
          "SELECT amount_minor, category_id FROM transaction_lines WHERE transaction_id = '$t' AND deleted_at IS NULL ORDER BY sort").get();
      expect([for (final l in lines) l.read<int>('amount_minor')], [-1500, 1500], reason: 'una línea de cuenta y una de categoría');
      expect((await d.db.customSelect("SELECT note FROM transactions WHERE id = '$t'").getSingle()).read<String>('note'), 'billete de metro');
    }
  });

  /// A con datos y conectado; B conectado con lo del servidor.
  Future<(Device, Device, String, String, String)> twoDevices({int extraTxns = 0}) async {
    final a = Device(), b = Device();
    final jar = await a.repo.ensureDefaultJar('es');
    final acc = await a.repo.createAccount(jarId: jar, name: 'Banco', group: 'available', currency: 'EUR', locale: 'es');
    final cat = (await a.db.select(a.db.categories).get()).firstWhere((c) => c.kind == 'expense').id;
    for (var i = 0; i < extraTxns; i++) {
      await a.repo.addIncomeExpense(jarId: jar, kind: 'expense', accountId: acc, currency: 'EUR', split: [(cat, 100 + i)], date: '2026-11-01');
    }
    await login(a, setup: true);
    await a.sdb.enqueueAll();
    await a.sync();
    await login(b);
    await b.sdb.setMeta('replaceLocal', '1');
    await b.sync();
    return (a, b, jar, acc, cat);
  }

  test('hora adelantada: el servidor no deja que se imponga y el cambio no se pierde', () async {
    final (a, b, jar, acc, cat) = await twoDevices();
    final ahead = DateTime.now().add(const Duration(days: 365)).millisecondsSinceEpoch;
    // A tiene la fecha un año por delante: lo que apunta lleva esa hora.
    await a.db.customStatement('UPDATE accounts SET name = ?, updated_at = ? WHERE id = ?', ['Del futuro', ahead, acc]);
    var r = await a.sync(now: () => ahead);
    expect(r.clockAhead, true);
    expect(await a.sdb.pendingCount(), greaterThan(0), reason: 'se queda pendiente, no se descarta');
    expect(server.store.row(Scope.jar(jar), 'accounts', acc)!.data['name'], 'Banco');
    // B cambia el nombre después (con su hora buena)…
    await b.db.customStatement('UPDATE accounts SET name = ?, updated_at = ? WHERE id = ?', ['De B', DateTime.now().millisecondsSinceEpoch, acc]);
    await b.sync();
    // …y A corrige la hora: su cambio sube con la hora de ahora, no con la del futuro (que ganaría para siempre). Cuenta
    // como hecho ahora, después del de B, así que gana; pero un cambio posterior en B volverá a ganarle.
    r = await a.sync();
    expect(r.clockAhead, false);
    expect(await a.sdb.pendingCount(), 0);
    await b.sync();
    expect((await (b.db.select(b.db.accounts)..where((x) => x.id.equals(acc))).getSingle()).name, 'Del futuro');
    final clock = Hlc.parse(server.store.row(Scope.jar(jar), 'accounts', acc)!.clock['name']!);
    expect(clock.millis, lessThan(ahead - const Duration(days: 300).inMilliseconds), reason: 'el reloj guardado no es el del futuro');
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await b.db.customStatement('UPDATE accounts SET name = ?, updated_at = ? WHERE id = ?', ['Otra vez B', DateTime.now().millisecondsSinceEpoch, acc]);
    await b.sync();
    await a.sync();
    expect((await (a.db.select(a.db.accounts)..where((x) => x.id.equals(acc))).getSingle()).name, 'Otra vez B');
    expect(await a.dump(), await b.dump());
  });

  test('cortes a mitad de subida y de bajada: al volver sigue donde iba, sin duplicar ni perder', () async {
    final a = Device(), b = Device();
    final jar = await a.repo.ensureDefaultJar('es');
    final acc = await a.repo.createAccount(jarId: jar, name: 'Banco', group: 'available', currency: 'EUR', locale: 'es');
    final cat = (await a.db.select(a.db.categories).get()).firstWhere((c) => c.kind == 'expense').id;
    for (var i = 0; i < 700; i++) {
      await a.repo.addIncomeExpense(jarId: jar, kind: 'expense', accountId: acc, currency: 'EUR', split: [(cat, 100 + i)], date: '2026-11-01');
    }
    await login(a, setup: true);
    await a.sdb.enqueueAll();
    final total = await a.sdb.pendingCount();
    expect(total, greaterThan(SyncEngine.pushBatch * 2));
    // Se corta tras la primera tanda de subida.
    await expectLater(a.sync(api: FlakyApi(a.session.api(), failOn: 'push')), throwsA(isA<SyncError>()));
    final left = await a.sdb.pendingCount();
    expect(left, lessThan(total));
    expect(left, greaterThan(0));
    await a.sync();
    expect(await a.sdb.pendingCount(), 0);
    expect(server.store.rowCount(), total, reason: 'ni una fila de más ni de menos');

    // B baja todo y se corta tras la primera página.
    await login(b);
    await b.sdb.setMeta('replaceLocal', '1');
    await expectLater(b.sync(api: FlakyApi(b.session.api(), failOn: 'pull')), throwsA(isA<SyncError>()));
    await b.sync();
    expect(await a.dump(), await b.dump());
  });

  test('dos dispositivos sincronizando a la vez', () async {
    final (a, b, jar, acc, cat) = await twoDevices();
    for (var i = 0; i < 40; i++) {
      await a.repo.addIncomeExpense(jarId: jar, kind: 'expense', accountId: acc, currency: 'EUR', split: [(cat, i + 1)], date: '2026-12-01', note: 'A$i');
      await b.repo.addIncomeExpense(jarId: jar, kind: 'income', accountId: acc, currency: 'EUR', split: [(cat, i + 1)], date: '2026-12-02', note: 'B$i');
    }
    await Future.wait([a.sync(), b.sync()]);
    await Future.wait([a.sync(), b.sync()]);
    expect(await a.dump(), await b.dump());
    expect(await a.count("SELECT COUNT(*) FROM transactions WHERE note LIKE 'A%' OR note LIKE 'B%'"), 80);
  });

  test('sesión cerrada en el servidor: error claro y nada roto', () async {
    final (a, b, jar, acc, cat) = await twoDevices();
    server.store.setDisabled(a.session.userId, true);
    await a.repo.addIncomeExpense(jarId: jar, kind: 'expense', accountId: acc, currency: 'EUR', split: [(cat, 5)], date: '2026-12-01');
    await expectLater(a.sync(), throwsA(isA<SyncError>().having((e) => e.code, 'code', 'unauthorized')));
    expect(await a.sdb.pendingCount(), greaterThan(0), reason: 'lo apuntado sigue pendiente');
  });

  test('recuperar una copia con la sincronización activa: la copia pasa a ser lo de todos', () async {
    final (a, b, jar, acc, cat) = await twoDevices();
    final dir = Directory.systemTemp.createTempSync('tupu-bk');
    addTearDown(() => dir.deleteSync(recursive: true));
    final copy = await Backup(a.db).exportTo(dir);
    // Después de la copia: un gasto nuevo y un cambio de nombre, ya sincronizados en los dos.
    final t = await a.repo.addIncomeExpense(jarId: jar, kind: 'expense', accountId: acc, currency: 'EUR', split: [(cat, 999)], date: '2026-12-01');
    await a.db.customStatement('UPDATE accounts SET name = ?, updated_at = ? WHERE id = ?', ['Renombrada', DateTime.now().millisecondsSinceEpoch, acc]);
    await a.sync();
    await b.sync();
    // A recupera la copia: el gasto desaparece y el nombre vuelve… también en B.
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await Backup(a.db).restore(copy.path, dir);
    await a.sync();
    await b.sync();
    expect(await b.count("SELECT COUNT(*) FROM transactions WHERE id = '$t'"), 0);
    expect((await (b.db.select(b.db.accounts)..where((x) => x.id.equals(acc))).getSingle()).name, 'Banco');
    expect(await a.dump(), await b.dump());
  });

  test('el servidor recupera una copia antigua: los dispositivos le devuelven lo que perdió y siguen sincronizando', () async {
    final (a, b, jar, acc, cat) = await twoDevices(extraTxns: 3);
    final old = (await (a.db.select(a.db.txns)).get()).first.id; // de antes de la copia
    final copy = '${dir.path}/copia.sqlite';
    server.store.backupTo(copy);
    // Después de la copia: un gasto nuevo, un cambio de nombre y un borrado del todo, ya sincronizados en los dos.
    final t = await a.repo.addIncomeExpense(jarId: jar, kind: 'expense', accountId: acc, currency: 'EUR', split: [(cat, 777)], date: '2026-12-01');
    await a.db.customStatement('UPDATE accounts SET name = ?, updated_at = ? WHERE id = ?', ['Después de la copia', DateTime.now().millisecondsSinceEpoch, acc]);
    await TxnExtras(a.repo).purgeTxn(old);
    await a.sync();
    await b.sync();
    // El servidor se para y se recupera la copia (como «tupucash-server restore»).
    server.backups.cancel();
    final port = server.http.port;
    await server.http.close(force: true);
    server.store.close();
    srv.restoreBackup(dir.path, copy);
    server = await srv.startServer(srv.ServerConfig(dataDir: dir.path, port: port, bind: '127.0.0.1', adminAllow: 'off'));
    expect(server.store.row(Scope.jar(jar), 'transactions', t), isNull, reason: 'la copia es de antes del gasto');

    final r = await b.sync();
    expect(r.reseeded, true);
    await a.sync();
    await b.sync();
    expect(server.store.row(Scope.jar(jar), 'transactions', t), isNotNull, reason: 'vuelve desde los dispositivos');
    expect(server.store.row(Scope.jar(jar), 'accounts', acc)!.data['name'], 'Después de la copia');
    expect(server.store.row(Scope.jar(jar), 'transactions', old)!.data['_purged'], 1, reason: 'lo borrado sigue borrado');
    // Y lo nuevo vuelve a llegar al otro (los números de orden del servidor volvieron atrás).
    final t2 = await b.repo.addIncomeExpense(jarId: jar, kind: 'expense', accountId: acc, currency: 'EUR', split: [(cat, 1)], date: '2026-12-02');
    await b.sync();
    await a.sync();
    expect(await a.count("SELECT COUNT(*) FROM transactions WHERE id = '$t2'"), 1);
    expect(await a.dump(), await b.dump());
  });

  test('varias direcciones: usa la primera que responde y descarta otro servidor', () async {
    final (a, b, jar, acc, cat) = await twoDevices();
    // Otro servidor distinto (otros datos), también funcionando.
    final d2 = Directory.systemTemp.createTempSync('tupu-otro');
    final other = await srv.startServer(srv.ServerConfig(dataDir: d2.path, port: 0, bind: '127.0.0.1', adminAllow: 'off'));
    addTearDown(() async {
      other.backups.cancel();
      await other.http.close(force: true);
      other.store.close();
      d2.deleteSync(recursive: true);
    });
    final otherUrl = parseServerAddress('127.0.0.1:${other.http.port}');
    expect(a.session.serverId, isNotNull, reason: 'se apunta al conectar');
    final s = a.session.withAddresses([
      const ServerAddress('https://127.0.0.1:1', null), // no responde (como la de casa estando fuera)
      ServerAddress(otherUrl.toString(), other.fingerprint), // responde, pero es otro servidor
      ...a.session.addresses, // la buena
    ]);
    final r = await s.reachableApi();
    expect(r.url, a.session.url);
    a.session = s;
    final t = await a.repo.addIncomeExpense(jarId: jar, kind: 'expense', accountId: acc, currency: 'EUR', split: [(cat, 3)], date: '2026-12-03');
    await a.sync(api: r.api);
    await b.sync();
    expect(await b.count("SELECT COUNT(*) FROM transactions WHERE id = '$t'"), 1);
    expect(other.store.rowCount(), 0, reason: 'al otro servidor no se le ha mandado nada');

    // Ninguna responde: error de conexión (la app lo reintenta después).
    final none = a.session.withAddresses([const ServerAddress('https://127.0.0.1:1', null)]);
    await expectLater(none.withAddresses([...none.addresses, const ServerAddress('https://127.0.0.1:2', null)]).reachableApi(),
        throwsA(isA<SyncError>().having((e) => e.code, 'code', 'offline')));
  });

  test('las sesiones guardadas por la 0.9.1 (una sola dirección, sin identificador) se siguen leyendo', () {
    final old = SyncSession.fromJson({
      'url': 'https://casa.lan:8443',
      'pin': 'AB:CD',
      'token': 't',
      'userId': 'u',
      'username': 'ana',
      'deviceId': '0123456789abcdef',
      'isAdmin': true,
    });
    expect(old.addresses, [const ServerAddress('https://casa.lan:8443', 'AB:CD')]);
    expect(old.serverId, isNull);
    final again = SyncSession.fromJson(old.withAddresses([...old.addresses, const ServerAddress('https://vpn:8443', 'AB:CD')], serverId: 'S').toJson());
    expect(again.addresses.length, 2);
    expect(again.serverId, 'S');
    expect(again.url, 'https://casa.lan:8443');
  });

  test('volver a guardar una fila igual (solo cambia la fecha de modificación) no se sube', () async {
    final (a, b, jar, acc, cat) = await twoDevices();
    await a.db.customStatement('UPDATE accounts SET updated_at = ? WHERE id = ?', [DateTime.now().millisecondsSinceEpoch + 5, acc]);
    expect(await a.sdb.pendingCount(), greaterThan(0));
    final r = await a.sync();
    expect(r.pushed, 0);
    expect(await a.sdb.pendingCount(), 0);
    // Un cambio de verdad sí sube (con su fecha).
    await a.db.customStatement('UPDATE accounts SET name = ?, updated_at = ? WHERE id = ?', ['Otro nombre', DateTime.now().millisecondsSinceEpoch + 10, acc]);
    expect((await a.sync()).pushed, 1);
  });

  test('la hucha de prácticas no se sube y los demás usuarios no ven nada', () async {
    final a = Device();
    final jar = await a.repo.ensureDefaultJar('es');
    final practice = await a.repo.createJar('Prácticas', locale: 'es');
    a.practiceJar = practice;
    await login(a, setup: true);
    await a.sdb.enqueueAll();
    await a.sync();
    expect(server.store.db.select("SELECT COUNT(*) AS n FROM rows WHERE scope = 'j:$practice'").first['n'], 0);
    expect(server.store.db.select("SELECT COUNT(*) AS n FROM rows WHERE scope = 'j:$jar'").first['n'], greaterThan(5));
    await a.repo.purgeJar(practice);
    a.practiceJar = null;
    await a.sync();
    expect(await a.sdb.pendingCount(), 0);
    expect(server.store.db.select("SELECT COUNT(*) AS n FROM rows WHERE scope = 'j:$practice'").first['n'], 0);

    // Otro usuario del mismo servidor: no recibe nada.
    server.store.addUser(srv.newId(), 'luis', const srv.PasswordHasher(memoryKiB: 64, iterations: 1).hash('contraseña2'));
    final api = SyncApi(base, pin: server.fingerprint);
    final r = await api.login('luis', {'password': 'contraseña2'}, 'test');
    final page = await api.withToken(r['token'] as String).pull({});
    expect(page.changes, isEmpty);
  });

  test('combinar: los dos móviles conservan sus huchas', () async {
    final a = Device(), b = Device();
    final ja = await a.repo.ensureDefaultJar('es');
    await login(a, setup: true);
    await a.sdb.enqueueAll();
    await a.sync();
    final jb = await b.repo.createJar('Negocio', locale: 'es');
    await login(b);
    await b.sdb.enqueueAll();
    await b.sync();
    await a.sync();
    expect(await a.dump(), await b.dump());
    expect(await a.count("SELECT COUNT(*) FROM jars WHERE id IN ('$ja', '$jb')"), 2);
  });

  test('sin cifrar no: una dirección http se rechaza, y una sesión http guardada de antes no envía nada', () async {
    expect(() => parseServerAddress('http://192.168.1.10:8443'), throwsA(isA<InsecureAddress>()));
    expect(() => parseServerAddress('https://ana:clave@casa.lan'), throwsFormatException);
    expect(parseServerAddress('casa.lan').toString(), 'https://casa.lan:8443');
    await expectLater(SyncApi(Uri.parse('http://127.0.0.1:${server.http.port}')).call('GET', '/api/info'),
        throwsA(isA<SyncError>().having((e) => e.code, 'code', 'insecure')));
  });

  test('errores del registro al servidor: solo si hay alguno nuevo, y cada línea una vez', () async {
    final a = await login(Device(), setup: true);
    final prefs = <String, String>{};
    Future<void> setPref(String k, String v) async => prefs[k] = v;
    DebugLog.add('sync', 'bajadas 0');
    expect(await sendErrorReport(a.session.api(), {...prefs, logsSentPref: '9999'}, setPref), 0, reason: 'nada nuevo');
    DebugLog.error('sin capturar', StateError('x'));
    final sent = await sendErrorReport(a.session.api(), Map.of(prefs), setPref);
    expect(sent, greaterThan(0));
    expect(prefs[logsSentPref], isNotNull);
    final dev = server.store.clientLogDevices().single;
    expect(dev['errors'], greaterThanOrEqualTo(1));
    // Sin errores nuevos no se vuelve a enviar (la línea «registro enviado» no es un error).
    expect(await sendErrorReport(a.session.api(), Map.of(prefs), setPref), 0);
    // Desactivado: no se envía aunque haya errores; «enviar ya» sí.
    DebugLog.error('fondo', StateError('y'));
    expect(await sendErrorReport(a.session.api(), {...prefs, sendLogsPref: '0'}, setPref), 0);
    expect(await sendErrorReport(a.session.api(), {...prefs, sendLogsPref: '0'}, setPref, all: true), greaterThan(0));
    expect(server.store.clientLogDevices().single['reports'], 2);
    await a.db.close();
  });

  test('huchas compartidas: lector (lo que cambie se deshace), editor, y al sacarle desaparece solo esa hucha', () async {
    // Ana, con su hucha «Casa» subida.
    final a = Device();
    final casa = await a.repo.ensureDefaultJar('es');
    final acc = await a.repo.createAccount(jarId: casa, name: 'Banco', group: 'available', currency: 'EUR', openingMinor: 0, locale: 'es');
    final cat = (await a.db.select(a.db.categories).get()).firstWhere((c) => c.kind == 'expense').id;
    await a.repo.addIncomeExpense(jarId: casa, kind: 'expense', accountId: acc, currency: 'EUR', split: [(cat, 500)], date: '2026-12-01', note: 'pan');
    await login(a, setup: true);
    await a.sdb.enqueueAll();
    await a.sync();
    final anaApi = a.session.api();
    await anaApi.call('POST', '/api/admin/users', {'username': 'luis', 'password': 'contraseña2'});

    // Luis, con su propia hucha, entra como lector.
    final l = Device();
    final suya = await l.repo.ensureDefaultJar('es');
    final probe = await SyncApi.probe(base);
    final r = await SyncApi(base, pin: probe.fingerprint).login('luis', {'password': 'contraseña2'}, 'test');
    l.session = SyncSession.fromLogin(base, probe.fingerprint, r, serverId: probe.serverId);
    await l.sdb.install();
    await l.sdb.enqueueAll();
    await l.sync();
    final luisId = (await l.session.api().me())['user']['id'] as String;
    await anaApi.call('POST', '/api/jars/$casa/members', {'username': 'luis', 'role': 'viewer'});
    await l.sync();
    expect(await l.count("SELECT COUNT(*) FROM transactions WHERE jar_id = '$casa'"), 1, reason: 'le baja la hucha compartida');

    // Como lector, lo que apunte en esa hucha se rechaza y se deshace aquí (no se queda pendiente para siempre).
    final lCat = (await l.db.select(l.db.categories).get()).firstWhere((c) => c.kind == 'expense' && c.jarId == casa).id;
    await l.repo.addIncomeExpense(jarId: casa, kind: 'expense', accountId: acc, currency: 'EUR', split: [(lCat, 900)], date: '2026-12-02', note: 'no');
    var rep = await l.sync();
    expect(rep.reverted, greaterThan(0));
    expect(await l.count("SELECT COUNT(*) FROM transactions WHERE jar_id = '$casa'"), 1);
    expect(await l.sdb.pendingCount(), 0);

    // Editor: ya puede, y Ana lo ve.
    await anaApi.call('PATCH', '/api/jars/$casa/members/$luisId', {'role': 'editor'});
    await l.repo.addIncomeExpense(jarId: casa, kind: 'expense', accountId: acc, currency: 'EUR', split: [(lCat, 700)], date: '2026-12-03', note: 'luz');
    rep = await l.sync();
    expect(rep.rejected, 0);
    await a.sync();
    expect(await a.count("SELECT COUNT(*) FROM transactions WHERE jar_id = '$casa' AND note = 'luz'"), 1);

    // Ana le saca: en su móvil desaparece «Casa» entera y su propia hucha sigue intacta.
    await anaApi.call('DELETE', '/api/jars/$casa/members/$luisId');
    rep = await l.sync();
    expect(rep.lostJars, [casa]);
    expect(await l.count("SELECT COUNT(*) FROM jars WHERE id = '$casa'"), 0);
    for (final table in ['transactions', 'accounts', 'categories']) {
      expect(await l.count("SELECT COUNT(*) FROM $table WHERE jar_id = '$casa'"), 0, reason: table);
    }
    expect(await l.count("SELECT COUNT(*) FROM jars WHERE id = '$suya'"), 1);
    expect(await l.count("SELECT COUNT(*) FROM sync_shadow WHERE json_extract(data, '\$.jar_id') = '$casa'"), 0);
    expect(await l.sdb.pendingCount(), 0, reason: 'quitarla no sube borrados');
    await a.sync();
    expect(await a.count("SELECT COUNT(*) FROM transactions WHERE jar_id = '$casa'"), 2, reason: 'en el servidor y en Ana sigue todo');

    // Le vuelve a invitar (con un código): le baja la hucha entera otra vez, no solo lo nuevo.
    final code = (await anaApi.call('POST', '/api/invites', {'kind': 'jar', 'jarId': casa, 'role': 'editor'}))['code'] as String;
    await l.session.api().call('POST', '/api/invites/redeem', {'code': code});
    await l.sync();
    expect(await l.count("SELECT COUNT(*) FROM transactions WHERE jar_id = '$casa'"), 2, reason: 'vuelve a tenerlo todo');
    expect(await l.count("SELECT COUNT(*) FROM jars WHERE id = '$casa'"), 1);
    await a.db.close();
    await l.db.close();
  });

  test('una fila mal formada en una hucha compartida no atasca la sincronización de los demás', () async {
    final a = Device();
    final casa = await a.repo.ensureDefaultJar('es');
    final acc = await a.repo.createAccount(jarId: casa, name: 'Banco', group: 'available', currency: 'EUR', openingMinor: 0, locale: 'es');
    final cat = (await a.db.select(a.db.categories).get()).firstWhere((c) => c.kind == 'expense').id;
    await login(a, setup: true);
    await a.sdb.enqueueAll();
    await a.sync();
    final anaApi = a.session.api();
    await anaApi.call('POST', '/api/admin/users', {'username': 'luis', 'password': 'contraseña2'});
    await anaApi.call('POST', '/api/jars/$casa/members', {'username': 'luis', 'role': 'editor'});

    // Alguien (otra versión, un cliente roto o malintencionado) sube a «Casa» una fila a la que le faltan columnas
    // obligatorias y otra con un reloj ilegible; además, Ana apunta un gasto normal.
    final now = DateTime.now().millisecondsSinceEpoch;
    final clk = '$now-0000-roto';
    await anaApi.call('POST', '/api/sync/push', {
      'protocol': syncProtocolVersion,
      'changes': [
        SyncChange(scope: Scope.jar(casa), table: 'transactions', id: 'roto-1', row: SyncRow({'id': 'roto-1', 'jar_id': casa, 'note': 'x'}, {'id': clk, 'jar_id': clk, 'note': clk})).toJson(),
      ],
    });
    await a.repo.addIncomeExpense(jarId: casa, kind: 'expense', accountId: acc, currency: 'EUR', split: [(cat, 500)], date: '2026-12-01', note: 'pan');
    await a.sync();

    final l = Device();
    await l.repo.ensureDefaultJar('es');
    final probe = await SyncApi.probe(base);
    final r = await SyncApi(base, pin: probe.fingerprint).login('luis', {'password': 'contraseña2'}, 'test');
    l.session = SyncSession.fromLogin(base, probe.fingerprint, r, serverId: probe.serverId);
    await l.sdb.install();
    await l.sdb.enqueueAll();
    final rep = await l.sync();
    expect(rep.skipped, greaterThanOrEqualTo(1));
    expect(rep.skippedRows.join(), contains('roto-1'));
    expect(await l.count("SELECT COUNT(*) FROM transactions WHERE jar_id = '$casa' AND note = 'pan'"), 1, reason: 'lo bueno sí llega');
    expect(await l.count("SELECT COUNT(*) FROM transactions WHERE id = 'roto-1'"), 0);
    // Y la siguiente vez no vuelve a atascarse ni a fallar.
    final rep2 = await l.sync();
    expect(rep2.skipped, 0);
    await a.db.close();
    await l.db.close();
  });
}
