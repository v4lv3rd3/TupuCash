import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tupucash/data/db.dart';
import 'package:tupucash/data/inflation.dart';
import 'package:tupucash/data/repository.dart';
import 'package:tupucash/state/providers.dart';
import 'package:tupucash_core/tupucash_core.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('fuente: automática según haya servidor; en el móvil, este dispositivo', () {
    final s = InflationState(series: InflationSeries(const []));
    expect(s.source, InflationSource.device);
    expect(s.copyWith(connected: true).source, InflationSource.server);
    expect(s.copyWith(chosen: () => InflationSource.server).source, InflationSource.off, reason: 'sin servidor no hay de dónde');
    expect(s.copyWith(connected: true, chosen: () => InflationSource.off).source, InflationSource.off);
    expect(s.copyWith(connected: true, chosen: () => InflationSource.device).source, InflationSource.device);
  });

  test('desactivada: aunque se pida al arrancar (tras la primera sincronización), no se pide nada', () async {
    final db = AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
    final repo = Repository(db);
    await repo.setPref('inflation.source', 'off');
    final c = ProviderContainer(overrides: [repositoryProvider.overrideWithValue(repo)]);
    addTearDown(c.dispose);
    // Como hace la sincronización: leer el notifier y pedir enseguida, antes de que haya leído los ajustes.
    await c.read(inflationProvider.notifier).refresh();
    expect(c.read(inflationProvider).chosen, InflationSource.off);
    expect((await repo.readPrefs())['inflation.asked'], isNull, reason: 'no se ha intentado pedir');
    await db.close();
  });
}
