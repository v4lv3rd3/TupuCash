import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tupucash/core/debug_log.dart';
import 'package:tupucash/core/perf.dart';
import 'package:tupucash/data/db.dart';
import 'package:tupucash/data/repository.dart';
import 'package:tupucash/state/providers.dart';
import 'package:tupucash/ui/debug_log_ui.dart';
import 'package:tupucash/ui/theme.dart';

void main() {
  tearDown(Perf.resetForTests);

  testWidgets('«Medir el rendimiento»: se enciende para 24 h y al pararlo apunta lo medido en el registro', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    DebugLog.clearForTests();
    await tester.pumpWidget(ProviderScope(
      overrides: [repositoryProvider.overrideWithValue(Repository(db))],
      child: MaterialApp(locale: const Locale('es'), supportedLocales: const [Locale('es')], localizationsDelegates: GlobalMaterialLocalizations.delegates, theme: buildTheme(Accent.byKey('green')), home: const Scaffold(body: PerfSwitch())),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Medir el rendimiento'), findsOneWidget);
    expect(find.textContaining('Durante 24 h mide'), findsOneWidget);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(Perf.active, isTrue);
    expect(Perf.until!.difference(DateTime.now()).inHours, 23);
    expect(find.textContaining('Midiendo hasta'), findsOneWidget);
    Perf.time('pantalla:Saldo', 120);
    await tester.tap(find.byType(Switch));
    // Parar cierra el resumen (lee el espacio usado y guarda el estado en un fichero): con tiempo real.
    for (var i = 0; i < 10 && Perf.active; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(Perf.active, isFalse);
    expect(find.textContaining('Durante 24 h mide'), findsOneWidget);
    expect(DebugLog.lines.where((l) => l.contains(' perf ')).length, greaterThanOrEqualTo(3),
        reason: 'empieza, el resumen y termina');
    await tester.pumpWidget(const SizedBox());
  });
}
