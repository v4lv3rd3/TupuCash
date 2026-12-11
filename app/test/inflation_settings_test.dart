import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tupucash/data/db.dart';
import 'package:tupucash/data/inflation.dart';
import 'package:tupucash/data/repository.dart';
import 'package:tupucash/state/providers.dart';
import 'package:tupucash/state/sync_provider.dart';
import 'package:tupucash/sync/sync_api.dart';
import 'package:tupucash/sync/sync_engine.dart';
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

  test('servidor de antes de la 0.9.16 (404): en automático la pide el dispositivo; si se eligió el servidor, avisa', () async {
    final fromIne = InflationSeries([('2026-10', 105.6)], source: 'device');
    Future<Map<String, dynamic>> old() async => throw const SyncError(404, 'not_found');
    final auto = await inflationFromServer(old, device: () async => fromIne, fallback: true);
    expect(auto.serverOld, isTrue);
    expect(auto.series!.source, 'device');
    expect(() => inflationFromServer(old, device: () async => fromIne, fallback: false), throwsA(isA<StateError>()));
    // Un servidor nuevo: la suya.
    final fresh = await inflationFromServer(() async => {'series': InflationSeries([('2026-11', 106.0)]).toJson()},
        device: () async => fromIne, fallback: true);
    expect(fresh.serverOld, isFalse);
    expect(fresh.series!.latest, '2026-11');
    // Otros errores (sin conexión) no se tapan pidiendo al INE.
    expect(() => inflationFromServer(() async => throw const SyncError(0, 'offline'), device: () async => fromIne, fallback: true),
        throwsA(isA<SyncError>()));
  });

  test('tras cada sincronización la inflación se entera sola (la sincronización no la llama: sin círculo de Riverpod)', () async {
    final db = AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
    final repo = Repository(db);
    await repo.setPref('inflation.source', 'server');
    final fake = _Sync();
    final c = ProviderContainer(overrides: [repositoryProvider.overrideWithValue(repo), syncProvider.overrideWith(() => fake)]);
    addTearDown(c.dispose);
    c.read(inflationProvider); // vive desde el arranque, como en la app
    await Future<void>.delayed(const Duration(milliseconds: 50));
    // Termina una sincronización: la inflación intenta pedir a su servidor (aquí no hay: falla sin romper nada).
    fake.finished();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect((await repo.readPrefs())['inflation.asked'], isNotNull, reason: 'lo ha intentado tras la sincronización');
    expect(c.read(syncProvider).error, isNull, reason: 'la sincronización no se entera de nada de la inflación');
    await db.close();
  });
}

class _Sync extends SyncController {
  @override
  SyncStatus build() => SyncStatus(
        session: SyncSession(url: 'https://127.0.0.1:1', pin: null, more: const [], token: 't', userId: 'u', username: 'ana', deviceId: 'd'),
      );
  void finished() => state = state.copyWith(lastSync: DateTime.now());
}
