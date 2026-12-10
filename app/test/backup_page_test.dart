import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tupucash/data/backup.dart';
import 'package:tupucash/data/db.dart';
import 'package:tupucash/data/repository.dart';
import 'package:tupucash/l10n/strings.dart';
import 'package:tupucash/state/providers.dart';
import 'package:tupucash/ui/backup_page.dart';
import 'package:tupucash/ui/theme.dart';

/// Recuperar una copia desde la pantalla: elegir «Datos y ajustes» y que se apliquen.
void main() {
  setUpAll(() async {
    await (FontLoader('PlusJakartaSans')..addFont(rootBundle.load('assets/fonts/PlusJakartaSans.ttf'))).load();
  });

  testWidgets('recuperar una copia con sus ajustes los aplica en la app', (tester) async {
    late Directory dir;
    late String path;
    late Uint8List bytes;
    late AppDatabase db;
    late Repository repo;
    late String jarId;
    await tester.runAsync(() async {
      dir = await Directory.systemTemp.createTemp('bkp');
      // La copia: hucha «Casa», tema claro y modo sencillo.
      final a = AppDatabase(NativeDatabase.memory());
      final ra = Repository(a);
      final ja = await ra.ensureDefaultJar('es');
      await ra.renameJar(ja, 'Casa');
      await ra.setPref('theme', 'light');
      await ra.setPref('simple', '1');
      await ra.setPref('jar', ja);
      path = (await Backup(a).exportTo(dir)).path;
      bytes = await File(path).readAsBytes();
      await a.close();
      db = AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
      repo = Repository(db);
      jarId = await repo.ensureDefaultJar('es');
    });
    // Carpeta temporal del sistema (en los tests no hay plugin): la de la prueba.
    tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (call) async => dir.path);
    late WidgetRef captured;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(repo),
        initialSettingsProvider.overrideWithValue(AppSettings(accent: 'green', theme: 'dark', locale: 'es', jarId: jarId)),
      ],
      child: Consumer(builder: (ctx, ref, _) {
        captured = ref;
        return MaterialApp(
          theme: buildTheme(Accent.all.first),
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          supportedLocales: const [Locale('es')],
          locale: const Locale('es'),
          home: BackupPage(pickBytes: () async => bytes),
        );
      }),
    ));
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await settle();
    await tester.tap(find.text(const S('es').backupRestore));
    await settle();
    expect(find.text('Datos y ajustes'), findsOneWidget);
    expect(find.text('Solo los datos'), findsOneWidget);
    await tester.tap(find.text('Datos y ajustes'));
    await settle();
    await tester.tap(find.widgetWithText(FilledButton, 'Recuperar'));
    await settle();
    await tester.tap(find.widgetWithText(FilledButton, 'Recuperar'));
    await settle();
    expect(find.textContaining('Copia recuperada'), findsOneWidget);
    final st = captured.read(settingsProvider);
    expect((st.theme, st.simple), ('light', true), reason: 'los ajustes de la copia se aplican ya');
    await tester.runAsync(() async {
      final jars = await (db.select(db.jars)..where((j) => j.deletedAt.isNull())).get();
      expect(jars.map((j) => j.name), ['Casa']);
      expect(st.jarId, jars.single.id);
    });
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() async {
      await db.close();
      await dir.delete(recursive: true);
    });
  });
}
