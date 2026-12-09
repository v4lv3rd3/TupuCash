import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tupucash/data/db.dart';
import 'package:tupucash/data/repository.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test('programado en día hábil: el día 6 de diciembre de 2026 (domingo, 7 trasladado en Madrid, 8 festivo) va al 9', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final repo = Repository(db);
    final jar = await repo.ensureDefaultJar('es');
    final accs = await db.select(db.accounts).get();
    final id = await repo.createSchedule(
        jarId: jar, kind: 'transfer', accountId: accs[0].id, toAccountId: accs[1].id, amountMinor: 30000,
        startDate: '2026-11-06', businessDay: true, arrivalDays: 2);
    await repo.recurring.runAll(now: DateTime(2026, 11, 20));
    Future<Map<String, String>> dates() async => {
          for (final t in await (db.select(db.txns)..where((t) => t.scheduleId.equals(id))).get()) t.occurrenceDate!: t.date,
        };
    var d = await dates();
    expect(d['2026-11-06'], '2026-11-06');
    expect(d['2026-12-06'], '2026-12-09');
    expect(d['2027-01-06'], '2027-01-07', reason: 'Reyes');
    // Si un festivo se quita a mano, lo que aún no se ha pagado se recoloca (lo pagado se queda como fue).
    await repo.setPref('bizRemoved', '2027-01-06');
    await repo.recurring.runAll(now: DateTime(2026, 11, 21));
    d = await dates();
    expect(d['2027-01-06'], '2027-01-06');
    expect(d['2026-12-06'], '2026-12-09');
    // Sin «día hábil», la fecha tal cual.
    await repo.updateSchedule(id, businessDay: false);
    final sc = (await db.select(db.schedules).get()).single;
    expect(sc.businessDay, isFalse);
    expect(sc.arrivalDays, 2);
    await db.close();
  });
}
