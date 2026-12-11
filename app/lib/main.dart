import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart' show kIsWeb, kReleaseMode, debugPrint;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:workmanager/workmanager.dart';

import 'core/debug_log.dart';
import 'core/money.dart';
import 'data/db.dart';
import 'data/debts.dart';
import 'data/updates.dart' show appVersion;
import 'data/investments.dart';
import 'data/loans.dart';
import 'data/price_source.dart';
import 'data/repository.dart';
import 'data/txn_extras.dart';
import 'state/notifications.dart';
import 'state/perf_provider.dart';
import 'core/perf.dart';
import 'platform/perf_probe.dart';
import 'state/providers.dart';
import 'sync/background.dart';
import 'ui/lock.dart';
import 'ui/web_lock.dart';
import 'ui/guide.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';
import 'data/inflation.dart';
import 'platform/info.dart';
import 'platform/web_entry.dart';

/// Paso del arranque que no es imprescindible: si falla, la app abre igual (y se reintenta en el siguiente arranque).
Future<R?> _safe<R>(String what, Future<R> Function() f) async {
  try {
    return await f();
  } catch (e, st) {
    debugPrint('TupuCash: falló «$what» al arrancar: $e\n$st');
    DebugLog.error('inicio', e, st, what);
    return null;
  }
}

Future<void> main() async {
  final boot = Stopwatch()..start(); // el arranque, para «Medir el rendimiento»
  WidgetsFlutterBinding.ensureInitialized();
  // Cliente web: sin sesión, primero la página de entrada.
  if (await webNeedsSignIn()) return;
  // Registro de depuración anónimo (Sincronizar → Exportar registro): errores de pantalla y de fondo, sin su texto.
  try {
    await DebugLog.init(await getApplicationSupportDirectory());
  } catch (_) {}
  DebugLog.add('app', 'inicio $appVersion · $osName $osVersion');
  final flutterOnError = FlutterError.onError;
  FlutterError.onError = (details) {
    DebugLog.error('pantalla', details.exception, details.stack);
    flutterOnError?.call(details);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    // «sin capturar»: un fallo de la app no atendido (no la sincronización en segundo plano, que es «fondo»).
    DebugLog.error('sin capturar', error, stack);
    debugPrint('TupuCash: error no capturado: $error\n$stack');
    return true;
  };
  // Si una pantalla falla al dibujarse, en vez del recuadro gris un aviso discreto (el resto de la app sigue).
  if (kReleaseMode) {
    ErrorWidget.builder = (details) => Material(
          color: Colors.transparent,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text('⚠︎ No se ha podido mostrar esta parte.', textAlign: TextAlign.center, style: T.tx(13, FontWeight.w600, T.textDim)),
            ),
          ),
        );
  }
  // Sincronizar con la app cerrada (si se activa en Sincronizar): WorkManager de Android.
  if (isAndroid) await _safe('segundo plano', () => Workmanager().initialize(syncCallbackDispatcher));
  await initializeDateFormatting();
  SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    systemNavigationBarColor: T.surf1,
    statusBarIconBrightness: Brightness.light,
  ));

  final repo = Repository(AppDatabase());
  final prefs = await repo.readPrefs();
  final systemLang = PlatformDispatcher.instance.locale.languageCode == 'en' ? 'en' : 'es';
  final locale = prefs['locale'] ?? 'auto';
  final lang = locale == 'auto' ? systemLang : locale;
  final jarId = await repo.ensureDefaultJar(lang);
  // Una guía se quedó a medias (la app se cerró): se borra su hucha de prácticas y se vuelve a la de antes.
  final back = await _safe('limpiar la hucha de prácticas', () => PracticeJar.cleanup(repo));
  if (back != null && back.isNotEmpty) await repo.setPref('jar', back);
  for (final j in await repo.watchJars().first) {
    await _safe('secciones', () => repo.ensureSections(j.id, lang)); // huchas creadas antes de la 0.3
  }
  // 0.7.3: el acento pasa a ser el color de cada hucha. La primera vez, la hucha en uso se queda con el acento
  // que ya tenía la app (para que no cambie de color al actualizar).
  final jars = await repo.watchJars().first;
  final wanted = (back != null && back.isNotEmpty) ? back : prefs['jar'];
  final current = jars.where((j) => j.id == wanted).firstOrNull ?? jars.where((j) => j.id == jarId).firstOrNull ?? jars.first;
  if (prefs['accentPerJar'] == null) {
    await repo.setJarColor(current.id, jarColorIndexOf(prefs['accent'] ?? 'green'));
    await repo.setPref('accentPerJar', '1');
  }
  final accent = jarAccentKeyOf((await repo.jarColor(current.id)) ?? 0);
  // Introducción: solo la primera vez y sin datos (quien actualiza con movimientos no la ve; está en Más → Tutoriales).
  var showIntro = false;
  // (En el navegador no: se entra con una cuenta que ya tiene sus datos; los tutoriales siguen en Más.)
  if (prefs['tutorialDone'] != '1' && !kIsWeb) {
    final used = await repo.db.customSelect("SELECT 1 FROM transactions WHERE kind NOT IN ('opening', 'revaluation') LIMIT 1").get();
    if (used.isEmpty) {
      showIntro = true;
    } else {
      await repo.setPref('tutorialDone', '1');
    }
  }
  await _safe('programados', () => repo.recurring.runAll()); // programados e intereses pendientes
  await _safe('préstamos', () => LoansRepo(repo).sync()); // cuotas de préstamos
  await _safe('nombres de deudas', () => Debts(repo).migrateLegacyNames(lang)); // de la 0.9.2: una deuda por concepto
  await _safe('avisos', () => Notifications.init(repo));
  // Papelera: lo que lleva más de 30 días se borra para siempre.
  try {
    // (En el navegador no hay fotos adjuntas: solo los movimientos.)
    final base = kIsWeb ? null : await getApplicationDocumentsDirectory();
    for (final j in jars) {
      await repo.purgeOldTrash(j.id, attachmentsBase: base);
    }
  } catch (_) {}
  // Precios de los fondos en segundo plano: sin red, la app arranca igual.
  final investments = Investments(repo, source: CombinedPriceSource());
  await _safe('valoraciones huérfanas', () => investments.cleanupOrphans()); // de la 0.6
  // En el navegador no se habla con nadie más que con el servidor (los precios llegan de los móviles al sincronizar).
  if (!kIsWeb) {
    unawaited(investments.refreshAll().catchError((Object _) {}));
    unawaited(investments.refreshRates().catchError((Object _) => 0));
  }

  runApp(ProviderScope(
    overrides: [
      repositoryProvider.overrideWithValue(repo),
      showIntroProvider.overrideWithValue(showIntro),
      initialSettingsProvider.overrideWithValue(AppSettings(
        accent: accent,
        theme: prefs['theme'] ?? 'dark',
        locale: locale,
        jarId: current.id,
        todaySummary: prefs['todaySummary'] == '1',
        privacy: prefs['privacy'] == '1',
        simple: prefs['simple'] == '1',
        lock: prefs['lock'] == '1' && prefs['lockPin'] != null,
      )),
    ],
    child: const TupuCashApp(),
  ));
  // Arranque: hasta el primer fotograma pintado (y, en el navegador, desde que empezó a cargarse la página).
  unawaited(WidgetsBinding.instance.waitUntilFirstFrameRasterized.then((_) {
    PerfStartup.fromMain = boot.elapsedMilliseconds.toDouble();
    PerfStartup.fromLoad = msSinceLoad();
    if (Perf.active) {
      Perf.time('arranque', PerfStartup.fromMain!);
      if (PerfStartup.fromLoad != null) Perf.time('arranque desde la carga', PerfStartup.fromLoad!);
      PerfStartup.fromMain = PerfStartup.fromLoad = null;
    }
  }));
}

class TupuCashApp extends ConsumerStatefulWidget {
  const TupuCashApp({super.key});

  @override
  ConsumerState<TupuCashApp> createState() => _TupuCashAppState();
}

class _TupuCashAppState extends ConsumerState<TupuCashApp> with WidgetsBindingObserver {
  final _navKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Tema «Auto»: sigue al del móvil.
  @override
  void didChangePlatformBrightness() => setState(() {});

  /// Repinta todo (sin perder dónde estabas): al cambiar el modo privado o el tema claro/oscuro.
  void _rebuildAll() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      void rebuild(Element e) {
        e.markNeedsBuild();
        e.visitChildren(rebuild);
      }

      WidgetsBinding.instance.rootElement?.visitChildren(rebuild);
    });
  }

  @override
  Widget build(BuildContext context) {
    // La inflación vive desde el arranque: así oye cada sincronización y trae los datos nuevos cuando tocan.
    ref.listen(inflationProvider, (_, _) {});
    // «Medir el rendimiento» (si está activo, sigue al abrir la app hasta que pasan sus 24 h).
    ref.listen(perfProvider, (_, _) {});
    final settings = ref.watch(settingsProvider);
    if (Money.hidden != settings.privacy) {
      Money.hidden = settings.privacy;
      _rebuildAll();
    }
    final light = settings.theme == 'light' ||
        (settings.theme == 'auto' && WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.light);
    if (T.light != light) {
      T.light = light;
      _rebuildAll();
    }
    SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: T.surf1,
      statusBarIconBrightness: light ? Brightness.dark : Brightness.light,
      systemNavigationBarIconBrightness: light ? Brightness.dark : Brightness.light,
    ));
    final accent = Accent.byKey(settings.accent);
    final theme = buildTheme(accent);
    return MaterialApp(
      title: 'TupuCash',
      debugShowCheckedModeBanner: false,
      theme: theme,
      darkTheme: theme,
      themeMode: light ? ThemeMode.light : ThemeMode.dark,
      locale: settings.locale == 'auto' ? null : Locale(settings.locale),
      supportedLocales: const [Locale('es'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      navigatorKey: appNavigatorKey = _navKey,
      // La guía va por encima de todas las pantallas (resalta lo que toca y deja tocarlo). El bloqueo, por encima de
      // todo: si estuviera solo en `home`, las pantallas abiertas encima de Inicio quedarían a la vista.
      builder: (context, child) {
        final app = Stack(children: [child!, const Positioned.fill(child: GuideOverlay())]);
        // En el navegador, bloqueo por inactividad (contraseña o PIN del navegador); en el móvil, el de siempre.
        return kIsWeb ? WebLockGate(child: app) : LockGate(child: app);
      },
      home: const Shell(),
    );
  }
}
