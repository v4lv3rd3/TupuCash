import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:drift/drift.dart' show TableUpdate, TableUpdateQuery;
import 'package:flutter/services.dart' show HardwareKeyboard, KeyDownEvent, KeyEvent, LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:home_widget/home_widget.dart';
import 'package:material_ui/material_ui.dart';

import '../core/debug_log.dart';
import '../data/loans.dart';
import '../l10n/strings.dart';
import '../state/notifications.dart';
import '../state/providers.dart';
import '../state/sharing.dart';
import '../state/sync_provider.dart';
import '../state/widget_sync.dart';
import 'backup_page.dart' show autoBackupFor;
import 'balance.dart';
import 'budget.dart';
import 'more.dart';
import 'quick_entry.dart';
import 'reports.dart';
import 'app_switch.dart';
import 'e2e_ui.dart';
import 'perf_scope.dart';
import 'theme.dart';
import 'guided_tours.dart';
import 'today.dart';
import 'wide.dart';
import 'txn_pages.dart' show SearchPage;
import 'widgets.dart';
import 'guide.dart';

/// Navegación inferior: Hoy · Saldo · Presupuesto · Informes · Más (el «+» está en Hoy).
class Shell extends ConsumerStatefulWidget {
  const Shell({super.key});

  @override
  ConsumerState<Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<Shell> with WidgetsBindingObserver {
  int index = 0;
  bool _e2eChecked = false, _e2eWarned = false;
  StreamSubscription<Uri?>? _widgetClicks;
  StreamSubscription<Set<TableUpdate>>? _dataChanges;
  Timer? _remindDebounce;

  /// Copias automáticas que toquen (interna y externa), sin estorbar.
  void _autoBackup() {
    if (kIsWeb || !Platform.isAndroid) return;
    autoBackupFor(ref.read(repositoryProvider)).then((ab) => ab.runIfDue()).catchError((Object _) => (false, false));
  }

  /// Vuelve a programar los avisos (cuando cambian movimientos, programados, cuentas o los ajustes).
  void _reschedule() {
    _remindDebounce?.cancel();
    _remindDebounce = Timer(const Duration(seconds: 2), () {
      if (!mounted) return;
      final lang = Localizations.localeOf(context).languageCode;
      Notifications.reschedule(ref.read(repositoryProvider), lang).catchError((Object _) => 0);
    });
  }

  @override
  void initState() {
    super.initState();
    // Widget de Android: el «+» abre la app con tupucash://quick (o tupucash://quick?cat=<id>).
    // Solo existe en Android (ni en web ni en los tests).
    if (!kIsWeb && Platform.isAndroid) {
      HomeWidget.initiallyLaunchedFromHomeWidget().then(_handleWidgetUri).catchError((Object _) {});
      _widgetClicks = HomeWidget.widgetClicked.listen(_handleWidgetUri, onError: (Object _) {});
    }
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      _syncWidgets();
      // Primera vez: la introducción guiada (el permiso de avisos se pide en uno de sus pasos, explicado).
      if (ref.read(showIntroProvider)) {
        await startFirstRunIntro(context, ref);
      } else {
        Notifications.askPermissionOnce(ref.read(repositoryProvider)).catchError((Object _) {});
        _checkUpdates();
      }
      _reschedule();
      _autoBackup();
      ref.read(syncProvider.notifier).start().catchError((Object e, StackTrace st) => DebugLog.error('sync', e, st, 'arranque'));
    });
    final db = ref.read(repositoryProvider).db;
    _dataChanges = db.tableUpdates(TableUpdateQuery.onAllTables([db.txns, db.schedules, db.accounts, db.prefs])).listen((_) => _reschedule());
    WidgetsBinding.instance.addObserver(this);
    HardwareKeyboard.instance.addHandler(_shortcut);
  }

  /// Atajos con teclado (ordenador): «n» apuntar, «/» buscar, «Esc» cerrar lo que esté abierto. No cuentan mientras se
  /// escribe en un campo de texto ni con la app bloqueada.
  bool _shortcut(KeyEvent e) {
    if (e is! KeyDownEvent || !mounted || appLocked.value) return false;
    final kb = HardwareKeyboard.instance;
    if (kb.isControlPressed || kb.isMetaPressed || kb.isAltPressed) return false;
    final onTop = ModalRoute.of(context)?.isCurrent ?? true;
    // «Esc» cierra la pantalla de encima aunque se esté escribiendo en ella (p. ej. el buscador).
    if (e.logicalKey == LogicalKeyboardKey.escape) {
      if (onTop) return false;
      Navigator.of(context).maybePop();
      return true;
    }
    final focused = FocusManager.instance.primaryFocus?.context;
    if (focused != null && (focused.widget is EditableText || focused.findAncestorWidgetOfExactType<EditableText>() != null)) return false;
    if (!onTop) return false;
    switch (e.character) {
      case 'n' || 'N':
        _openQuick();
        return true;
      case '/':
        Navigator.push(context, appPageRoute(name: 'SearchPage', builder: (_) => const SearchPage()));
        return true;
    }
    return false;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Al volver a la app: generar programados e intereses que hayan vencido mientras tanto.
    if (state == AppLifecycleState.resumed) {
      ref.read(repositoryProvider).recurring.runAll().then((_) => ref.read(investmentsProvider).refreshAll()).catchError((Object _) {});
      ref.read(investmentsProvider).refreshRates().catchError((Object _) => 0);
      LoansRepo(ref.read(repositoryProvider)).sync().catchError((Object _) {});
      _autoBackup();
      _checkUpdates();
      ref.read(syncProvider.notifier).onForeground();
    } else if (state == AppLifecycleState.paused) {
      ref.read(syncProvider.notifier).onBackground();
    }
  }

  /// Versión nueva (según la frecuencia elegida en Ajustes). Solo en Android (en los tests no hay red).
  void _checkUpdates() {
    if (kIsWeb || !Platform.isAndroid) return;
    ref.read(updateProvider.notifier).check().catchError((Object _) => false);
  }

  void _syncWidgets() {
    final st = ref.read(settingsProvider);
    WidgetSync.update(ref.read(repositoryProvider), jarId: st.jarId, accentKey: st.accent);
  }

  /// Apuntar. Con un borrador guardado, primero: ¿seguir con él o empezar de nuevo?
  Future<void> _openQuick({EntryKind kind = EntryKind.expense, String? categoryId}) async {
    final draft = ref.read(quickDraftProvider);
    if (draft != null) {
      final s = context.s;
      final r = await showOptionsSheet<bool>(context,
          title: s.draftAsk,
          options: [
            (label: s.draftContinue, sub: _draftText(draft), trailing: null, value: true, selected: false),
            (label: s.draftStartOver, sub: s.draftStartOverSub, trailing: null, value: false, selected: false),
          ],
          icons: {true: Icons.edit_note_rounded, false: Icons.restart_alt_rounded},
          danger: {false});
      if (r == null || !mounted) return;
      if (r) return _openDraft();
      await ref.read(quickDraftProvider.notifier).clear();
      if (!mounted) return;
    }
    await QuickEntryPage.open(context, kind: kind, categoryId: categoryId);
    _syncWidgets();
  }

  String _draftText(EntryDraft d) {
    final cats = ref.read(categoriesProvider).value ?? const [];
    final cur = ref.read(currentJarProvider)?.baseCurrency ?? 'EUR';
    return draftSummary(context.s, d, cats, cur, Localizations.localeOf(context).languageCode);
  }

  /// Seguir con el borrador (en su hucha, si se guardó en otra).
  Future<void> _openDraft() async {
    final d = ref.read(quickDraftProvider);
    if (d == null) return;
    final jars = ref.read(jarsProvider).value ?? const [];
    if (d.jarId != null && d.jarId != ref.read(settingsProvider).jarId && jars.any((j) => j.id == d.jarId)) {
      await ref.read(settingsProvider.notifier).setJar(d.jarId!);
    }
    if (!mounted) return;
    await QuickEntryPage.open(context, draft: d, fromSavedDraft: true);
    _syncWidgets();
  }

  void _discardDraft() {
    final d = ref.read(quickDraftProvider);
    if (d == null) return;
    final s = context.s;
    ref.read(quickDraftProvider.notifier).clear().catchError((Object e, StackTrace st) => DebugLog.error('borrador', e, st));
    ScaffoldMessenger.of(context).showSnackBar(notice(
      s.draftDiscarded,
      duration: const Duration(seconds: 5),
      action: SnackBarAction(label: s.undo, onPressed: () => ref.read(quickDraftProvider.notifier).save(d).catchError((Object e, StackTrace st) => DebugLog.error('borrador', e, st))),
    ));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    HardwareKeyboard.instance.removeHandler(_shortcut);
    _widgetClicks?.cancel();
    _dataChanges?.cancel();
    _remindDebounce?.cancel();
    super.dispose();
  }

  void _handleWidgetUri(Uri? uri) {
    if (uri == null || uri.host != 'quick' || !mounted) return;
    final kind = switch (uri.queryParameters['kind']) {
      'income' => EntryKind.income,
      'transfer' => EntryKind.transfer,
      _ => EntryKind.expense,
    };
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _openQuick(kind: kind, categoryId: uri.queryParameters['cat']);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final a = context.accent;
    ref.listen(settingsProvider, (prev, next) {
      if (prev?.jarId != next.jarId || prev?.accent != next.accent) _syncWidgets();
    });
    // Otras pantallas (los tutoriales) pueden pedir ir a una pestaña.
    // Cifrado de extremo a extremo, cuando el servidor ya ha dicho cómo está (una vez por arranque y nunca en mitad de
    // una guía): si aquí está cerrado, avisar; si no, ofrecer cifrar las huchas (una vez por cuenta).
    ref.listen(syncProvider.select((x) => x.lastSync), (prev, next) {
      final st = ref.read(e2eStatusProvider);
      if (_e2eChecked || next == null || !st.available || ref.read(guideProvider).active || appLocked.value) return;
      _e2eChecked = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!context.mounted) return;
        if (!_e2eWarned) {
          _e2eWarned = true;
          await maybeWarnE2eLocked(context, ref);
        }
        if (!context.mounted) return;
        // Si aún no había nada que ofrecer (la hucha todavía no estaba en el servidor), se mira tras la siguiente.
        if (!await maybeOfferE2e(context, ref)) _e2eChecked = false;
      });
    });
    ref.listen(shellTabProvider, (_, t) {
      if (t != index) setState(() => index = t);
    });
    final pages = [
      TodayPage(onAdded: _syncWidgets),
      const BalancePage(),
      const BudgetPage(),
      const ReportsPage(),
      const MorePage(),
    ];
    const icons = [Icons.today_rounded, Icons.account_balance_wallet_rounded, Icons.pie_chart_rounded, Icons.bar_chart_rounded, Icons.grid_view_rounded];
    final labels = [s.today_, s.balanceTab, s.budgetTab, s.reports, s.more];
    final overdue = ref.watch(overdueCountProvider).value ?? 0;
    // Modo sencillo: sin Informes.
    final simple = ref.watch(settingsProvider.select((x) => x.simple));
    final tabs = simple ? const [0, 1, 2, 4] : const [0, 1, 2, 3, 4];
    if (!tabs.contains(index)) index = 4;
    Widget item(int i, {required bool rail}) => Semantics(
          selected: i == index,
          button: true,
          label: labels[i],
          excludeSemantics: true,
          child: InkResponse(
            onTap: () {
              if (i != index) perfScreen('pestaña ${const ['Hoy', 'Saldo', 'Presupuesto', 'Informes', 'Más'][i]}');
              setState(() => index = i);
              ref.read(shellTabProvider.notifier).set(i);
            },
            radius: 40,
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: rail ? 10 : 0),
              child: Column(mainAxisSize: rail ? MainAxisSize.min : MainAxisSize.max, mainAxisAlignment: MainAxisAlignment.center, children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  width: 56,
                  height: 32,
                  decoration: BoxDecoration(color: i == index ? a.container : Colors.transparent, borderRadius: BorderRadius.circular(999)),
                  child: Badge(
                    isLabelVisible: i == 0 && overdue > 0,
                    label: Text('$overdue'),
                    backgroundColor: T.expense,
                    child: Icon(icons[i], size: 22, color: i == index ? a.light : T.textDim),
                  ),
                ),
                const SizedBox(height: 4),
                // Una sola línea: si no cabe, se reduce en vez de partirse.
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(labels[i], maxLines: 1,
                        style: T.tx(12, i == index ? FontWeight.w700 : FontWeight.w600, i == index ? T.text : T.textDim)),
                  ),
                ),
              ]),
            ),
          ),
        );
    // En tablet el contenido no se estira: cada pestaña con su ancho máximo, centrada.
    // Presupuesto, más ancho (caben más círculos por fila).
    final body = IndexedStack(index: index, children: [
      // En pantalla ancha, Hoy y Saldo van a dos columnas (lista y detalle): más ancho.
      for (var i = 0; i < pages.length; i++) MaxWidth(width: i == 2 ? 1040 : ((i == 0 || i == 1) && isWideLayout(context) ? 1400 : 760), child: pages[i]),
    ]);
    final size = MediaQuery.sizeOf(context);
    // Borrador de la entrada rápida: barra rojiza encima de la navegación, en todas las pestañas.
    final draft = ref.watch(quickDraftProvider);
    if (draft != null) ref.watch(categoriesProvider); // el nombre de la categoría del borrador, en cuanto se cargan
    final draftBar = draft == null
        ? null
        : _DraftBar(text: _draftText(draft), onOpen: _openDraft, onDiscard: _discardDraft);
    // «+» para apuntar: flotante abajo (al alcance del pulgar), solo en Hoy (en las demás taparía información).
    final fab = index == 0 && ref.watch(canEditJarProvider)
        ? GuideTarget('fab', child: FloatingActionButton(
            heroTag: 'add',
            tooltip: s.addMovement,
            backgroundColor: a.color,
            foregroundColor: a.ink,
            elevation: 3,
            shape: const CircleBorder(),
            onPressed: _openQuick,
            child: const Icon(Icons.add_rounded, size: 30),
          ))
        : null;
    // Navegación lateral: tablet en horizontal o móvil apaisado (la barra inferior quitaría demasiada altura).
    if (Breakpoints.isExpanded(context) || (size.width > size.height && size.height < 520)) {
      // Tablet en horizontal / escritorio: navegación lateral.
      return Scaffold(
        body: Row(children: [
          Material(
            color: T.surf1,
            child: SafeArea(
              right: false,
              child: SizedBox(
                width: 96,
                child: Column(children: [
                  Expanded(
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [for (final i in tabs) GuideTarget('tab$i', child: item(i, rail: true))]),
                  ),
                  // Un administrador, en tablet u ordenador: también aquí abajo el cambio al panel, solo con iconos (en un
                  // móvil apaisado no cabe y no se pone).
                  if (Breakpoints.isExpanded(context) && size.height >= 560)
                    if (ref.watch(adminPanelUrlProvider) case final url?)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: AppSwitch(inAdmin: false, compact: true, clientLabel: s.clientApp, adminLabel: s.adminApp, onSwitch: () => openAdminPanel(context, url)),
                      ),
                ]),
              ),
            ),
          ),
          Expanded(
            child: Column(children: [
              Expanded(child: body),
              if (draftBar != null) SafeArea(top: false, left: false, child: MaxWidth(width: 760, child: draftBar)),
            ]),
          ),
        ]),
        floatingActionButton: fab,
      );
    }
    return Scaffold(
      body: body,
      floatingActionButton: fab,
      bottomNavigationBar: Column(mainAxisSize: MainAxisSize.min, children: [
        if (draftBar != null) MaxWidth(width: 760, child: draftBar),
        Material(
          color: T.surf1,
          child: SafeArea(
            top: false,
            child: SizedBox(
              height: 76,
              child: Row(children: [for (final i in tabs) Expanded(child: GuideTarget('tab$i', child: item(i, rail: false)))]),
            ),
          ),
        ),
      ]),
    );
  }
}

/// «Borrador guardado» y debajo «Gasto · Supermercado · 12,50 €»: tocar lo abre; la ✕ lo descarta. En rojizo, para que se vea.
class _DraftBar extends StatelessWidget {
  final String text;
  final VoidCallback onOpen;
  final VoidCallback onDiscard;
  const _DraftBar({required this.text, required this.onOpen, required this.onDiscard});

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final c = T.expense;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Material(
        color: Color.alphaBlend(c.withValues(alpha: 0.2), T.surf1),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: c.withValues(alpha: 0.7))),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
            child: Row(children: [
              Icon(Icons.edit_note_rounded, color: c),
              const SizedBox(width: 10),
              Expanded(
                child: Semantics(
                  button: true,
                  hint: s.draftOpen,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      Text(s.draftSaved, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tx(14, FontWeight.w800, T.text)),
                      Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tx(12.5, FontWeight.w600, T.textDim)),
                    ]),
                  ),
                ),
              ),
              IconButton(tooltip: s.draftDiscard, onPressed: onDiscard, icon: Icon(Icons.close_rounded, color: T.text)),
            ]),
          ),
        ),
      ),
    );
  }
}
