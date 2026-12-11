import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tupucash/data/db.dart';
import 'package:tupucash/data/investments.dart';
import 'package:tupucash/data/repository.dart';
import 'package:tupucash/state/providers.dart';
import 'package:tupucash/state/sync_provider.dart';
import 'package:tupucash/sync/sync_engine.dart';
import 'package:tupucash/ui/sync_refresh.dart';

/// Precios de mentira: cuántas veces se piden y cuántos fallan.
class _Inv extends Investments {
  final int fail;
  int refreshes = 0, rates = 0;
  _Inv(super.repo, {this.fail = 0});
  @override
  Future<bool> hasTrackedPrices() async => true;
  @override
  Future<int> refreshAllCounting({bool force = false}) async {
    expect(force, isTrue, reason: 'lo pide la persona: sin esperar las 12 h');
    refreshes++;
    return fail;
  }

  @override
  Future<int> refreshRates({bool force = false}) async {
    rates++;
    return 0;
  }
}

class _Sync extends SyncController {
  final bool connected;
  int syncs = 0;
  _Sync(this.connected);
  @override
  SyncStatus build() => SyncStatus(
        session: connected
            ? SyncSession(url: 'https://127.0.0.1:1', pin: null, more: const [], token: 't', userId: 'u', username: 'ana', deviceId: 'd')
            : null,
      );
  @override
  Future<SyncReport?> syncNow() async {
    syncs++;
    return null;
  }
}

void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<void> pull(WidgetTester tester, Investments inv, _Sync sync, {bool prices = true}) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(Repository(db)),
        investmentsProvider.overrideWithValue(inv),
        syncProvider.overrideWith(() => sync),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: SyncRefresh(
            prices: prices,
            child: ListView(physics: const AlwaysScrollableScrollPhysics(), children: const [SizedBox(height: 80, child: Text('Saldo'))]),
          ),
        ),
      ),
    ));
    await tester.fling(find.text('Saldo'), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
  }

  testWidgets('Saldo sin servidor: deslizar actualiza los precios de fondos y criptos', (tester) async {
    final inv = _Inv(Repository(db));
    final sync = _Sync(false);
    await pull(tester, inv, sync);
    expect(inv.refreshes, 1);
    expect(inv.rates, 1);
    expect(sync.syncs, 0);
    expect(find.text('Prices updated.'), findsOneWidget);
  });

  testWidgets('Saldo con servidor: primero los precios y luego sincroniza; avisa si alguno falla', (tester) async {
    final inv = _Inv(Repository(db), fail: 2);
    final sync = _Sync(true);
    await pull(tester, inv, sync);
    expect(inv.refreshes, 1);
    expect(sync.syncs, 1);
    expect(find.textContaining('2 prices could not be updated'), findsOneWidget);
  });

  testWidgets('Hoy (sin precios) solo sincroniza; sin servidor ni precios, deslizar no hace nada', (tester) async {
    final inv = _Inv(Repository(db));
    final sync = _Sync(true);
    await pull(tester, inv, sync, prices: false);
    expect(inv.refreshes, 0);
    expect(sync.syncs, 1);
    await tester.pumpWidget(const SizedBox()); // otro ProviderScope (los overrides no cambian en uno vivo)
    final sync2 = _Sync(false);
    await pull(tester, inv, sync2, prices: false);
    expect(find.byType(RefreshIndicator), findsNothing);
  });
}
