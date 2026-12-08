import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tupucash/data/db.dart';
import 'package:tupucash/data/repository.dart';
import 'package:tupucash/sync/sync_db.dart';

/// Registro de un móvil: «borrador ERROR SqliteException 2067 · INSERT prefs». Cambiar dos veces el mismo ajuste antes
/// de sincronizar fallaba: dentro de un «upsert», SQLite quita el «OR REPLACE» al disparador que apunta el cambio.
void main() {
  late AppDatabase db;
  late Repository repo;
  late SyncDb sdb;
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    repo = Repository(db);
    await repo.ensureDefaultJar('es');
    sdb = SyncDb(db);
    await sdb.install();
  });
  tearDown(() => db.close());

  test('el mismo ajuste dos veces (y tres) antes de sincronizar', () async {
    await repo.setPref('qeDraft', '{"a":1}');
    await repo.setPref('qeDraft', '{"a":2}');
    await repo.setPref('qeDraft', '');
    expect((await repo.readPrefs())['qeDraft'], '');
    final q = await db.customSelect("SELECT COUNT(*) AS n FROM sync_queue WHERE tbl = 'prefs' AND id = 'qeDraft'").getSingle();
    expect(q.read<int>('n'), 1, reason: 'una sola entrada en la cola');
  });

  test('un móvil con los disparadores de antes los rehace al arrancar', () async {
    // Como estaban hasta la 0.9.9.1: «INSERT OR REPLACE» en la cola y sin versión.
    await db.customStatement('DROP TRIGGER sync_prefs_au');
    await db.customStatement('CREATE TRIGGER sync_prefs_au AFTER UPDATE ON "prefs" BEGIN '
        "INSERT OR REPLACE INTO sync_queue (tbl, id, jar) VALUES ('prefs', NEW.key, NULL); END");
    await db.customStatement("DELETE FROM sync_meta WHERE key = 'triggers'");
    await repo.setPref('x', '1');
    await expectLater(repo.setPref('x', '2'), throwsA(anything), reason: 'el fallo de antes');
    await sdb.install();
    await repo.setPref('x', '3');
    await repo.setPref('x', '4');
    expect((await repo.readPrefs())['x'], '4');
  });

  test('también en otras tablas que se guardan con «upsert» (precios, movimientos de inversión)', () async {
    await db.customStatement("INSERT INTO prices (id, created_at, updated_at, jar_id, asset_id, date, price) VALUES ('p1', 1, 1, 'j', 'a', '2026-12-01', '1')");
    for (var i = 2; i < 5; i++) {
      await db.customStatement(
          "INSERT INTO prices (id, created_at, updated_at, jar_id, asset_id, date, price) VALUES ('p1', 1, $i, 'j', 'a', '2026-12-01', '$i') "
          'ON CONFLICT(id) DO UPDATE SET price = excluded.price, updated_at = excluded.updated_at');
    }
    final q = await db.customSelect("SELECT COUNT(*) AS n FROM sync_queue WHERE tbl = 'prices'").getSingle();
    expect(q.read<int>('n'), 1);
  });
}
