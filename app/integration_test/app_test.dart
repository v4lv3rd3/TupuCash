import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tupucash/main.dart' as app;

/// En un emulador o móvil de verdad (no en el host): la app arranca de cero, se cierra la guía de bienvenida, se recorren las
/// pestañas y se abre la entrada rápida. Con el emulador encendido (borra antes los datos de la app):
///   ~/.claude/skills/probar-en-emulador/emu.sh itest
/// En el emulador x86_64 con swiftshader hace falta Impeller apagado: el script lo apaga y lo restaura.
void main() {
  // Las capturas en el emulador se hacen con `ui.sh shot` (las de la prueba necesitan un driver aparte).
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  /// Hay animaciones continuas (la introducción), así que no se espera a que todo pare: se espera a lo que importa.
  Future<void> waitFor(WidgetTester t, Finder f, {Duration timeout = const Duration(seconds: 30)}) async {
    final end = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(end)) {
      await t.pump(const Duration(milliseconds: 200));
      if (f.evaluate().isNotEmpty) return;
    }
    throw TestFailure('No apareció: $f');
  }

  Future<void> pumpFor(WidgetTester t, [int ms = 800]) async {
    for (var i = 0; i < ms ~/ 100; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('arranca, recorre las pestañas y abre la entrada rápida', (tester) async {
    await app.main();
    // Primera vez: la guía de bienvenida, por encima de todo; se sale con «Salir».
    await waitFor(tester, find.text('Salir'));
    await tester.tap(find.text('Salir').first);
    await pumpFor(tester, 1500);
    expect(find.text('Salir'), findsNothing, reason: 'la guía se ha cerrado');
    for (final (tab, shows) in [('Saldo', 'Patrimonio neto'), ('Presupuesto', 'Presupuesto'), ('Informes', 'Informes'), ('Más', 'Ajustes'), ('Hoy', 'Hoy')]) {
      await tester.tap(find.text(tab).last);
      await waitFor(tester, find.text(shows));
      await pumpFor(tester);
    }
    await tester.tap(find.byType(FloatingActionButton).first);
    await waitFor(tester, find.text('Gasto'));
    await pumpFor(tester);
    expect(find.text('Gasto'), findsWidgets);
  });
}
