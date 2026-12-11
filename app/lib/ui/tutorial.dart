import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/strings.dart';
import '../l10n/tutorial_strings.dart';
import '../state/providers.dart';
import 'backup_page.dart';
import 'csv_import_page.dart';
import 'debts.dart';
import 'guide.dart';
import 'guided_tours.dart';
import 'jar_picker.dart';
import 'quick_entry.dart';
import 'reminders_page.dart';
import 'schedules.dart';
import 'theme.dart';
import 'widgets.dart';

/// Un botón dentro de un paso del tutorial (crear cuenta, activar avisos…).
class TutAction {
  final String label;
  final IconData icon;
  final Future<void> Function(BuildContext context, WidgetRef ref) run;

  /// Texto cuando ya se hizo (el botón queda marcado).
  final String? doneLabel;
  const TutAction(this.label, this.icon, this.run, {this.doneLabel});
}

/// Un paso: dibujo arriba, título, texto y, si hace falta, botones.
class TutStep {
  final String title;
  final String body;
  final WidgetBuilder art;
  final List<TutAction> actions;
  const TutStep({required this.title, required this.body, required this.art, this.actions = const []});
}

/// Una guía de Más → Tutoriales.
class Guide {
  final String title;
  final String sub;
  final IconData icon;
  final List<TutStep> steps;

  /// Solo fuera del modo sencillo (inversiones, préstamos…).
  final bool advanced;
  const Guide(this.title, this.sub, this.icon, this.steps, {this.advanced = false});
}

/// Pasos con saltar, puntos de progreso y siguiente/atrás. Se usa para la introducción y para cada guía.
class TutorialPage extends ConsumerStatefulWidget {
  final List<TutStep> steps;
  final String finishLabel;
  final String? title;
  final bool intro;
  const TutorialPage({super.key, required this.steps, required this.finishLabel, this.title, this.intro = false});

  @override
  ConsumerState<TutorialPage> createState() => _TutorialPageState();
}

class _TutorialPageState extends ConsumerState<TutorialPage> {
  final pages = PageController();
  int page = 0;
  final done = <String>{};

  @override
  void dispose() {
    pages.dispose();
    super.dispose();
  }

  void _go(int i) => pages.animateToPage(i, duration: const Duration(milliseconds: 320), curve: Curves.easeOutCubic);

  @override
  Widget build(BuildContext context) {
    final t = TutS.of(context);
    final a = context.accent;
    final last = page == widget.steps.length - 1;
    return Scaffold(
      backgroundColor: T.bg,
      body: SafeArea(
        child: Column(children: [
          // Cabecera: título de la guía (o nada) y «Saltar».
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
            child: Row(children: [
              if (!widget.intro)
                IconButton(tooltip: MaterialLocalizations.of(context).closeButtonTooltip, onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded)),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(widget.title ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tx(15, FontWeight.w700, T.textDim)),
                ),
              ),
              if (widget.intro && !last) TextButton(onPressed: () => Navigator.pop(context), child: Text(t.skip)),
            ]),
          ),
          Expanded(
            child: PageView.builder(
              controller: pages,
              itemCount: widget.steps.length,
              onPageChanged: (i) => setState(() => page = i),
              itemBuilder: (ctx, i) => _StepView(
                step: widget.steps[i],
                active: i == page,
                done: done,
                onDone: (label) => setState(() => done.add(label)),
              ),
            ),
          ),
          // Puntos y botones.
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: Row(children: [
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 96),
                child: page == 0 ? const SizedBox.shrink() : Align(alignment: Alignment.centerLeft, child: TextButton(onPressed: () => _go(page - 1), child: Text(t.back))),
              ),
              Expanded(
                child: Semantics(
                  label: t.stepOf(page + 1, widget.steps.length),
                  child: ExcludeSemantics(
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      for (var i = 0; i < widget.steps.length; i++)
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          margin: const EdgeInsets.symmetric(horizontal: 3),
                          width: i == page ? 22 : 8,
                          height: 8,
                          decoration: BoxDecoration(color: i == page ? a.color : T.surf3, borderRadius: BorderRadius.circular(99)),
                        ),
                    ]),
                  ),
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 96),
                child: FilledButton(
                  onPressed: () => last ? Navigator.pop(context) : _go(page + 1),
                  child: Text(last ? widget.finishLabel : t.next, maxLines: 1),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _StepView extends ConsumerWidget {
  final TutStep step;
  final bool active;
  final Set<String> done;
  final ValueChanged<String> onDone;
  const _StepView({required this.step, required this.active, required this.done, required this.onDone});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = context.accent;
    final text = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text(step.title, style: T.tx(26, FontWeight.w800, T.text).copyWith(letterSpacing: -0.5, height: 1.15)),
      const SizedBox(height: 12),
      Text(step.body, style: T.tx(15, FontWeight.w500, T.textDim).copyWith(height: 1.45)),
      if (step.actions.isNotEmpty) ...[
        const SizedBox(height: 18),
        Wrap(spacing: 10, runSpacing: 10, children: [
          for (final act in step.actions)
            done.contains(act.label) && act.doneLabel != null
                ? Chip(
                    avatar: Icon(Icons.check_rounded, size: 18, color: a.light),
                    label: Text(act.doneLabel!),
                    backgroundColor: a.container,
                    side: BorderSide.none,
                    labelStyle: T.tx(14, FontWeight.w700, a.light),
                  )
                : OutlinedButton.icon(
                    onPressed: () async {
                      await act.run(context, ref);
                      onDone(act.label);
                    },
                    icon: Icon(act.icon, size: 18),
                    label: Text(act.label),
                  ),
        ]),
      ],
    ]);
    // Si los pasos cambian (al deslizar), el dibujo vuelve a empezar su animación.
    final art = KeyedSubtree(key: ValueKey(active), child: active ? step.art(context) : const SizedBox.shrink());
    return LayoutBuilder(builder: (ctx, c) {
      final wide = c.maxWidth > c.maxHeight && c.maxHeight < 560;
      if (wide) {
        // Móvil en horizontal: dibujo a la izquierda, texto a la derecha.
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Row(children: [
            Expanded(child: Center(child: FittedBox(fit: BoxFit.scaleDown, child: SizedBox(width: 320, height: 350, child: art)))),
            const SizedBox(width: 24),
            Expanded(child: SingleChildScrollView(child: text)),
          ]),
        );
      }
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: c.maxHeight - 16),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                SizedBox(height: (c.maxHeight * 0.42).clamp(200, 320), child: Center(child: FittedBox(fit: BoxFit.scaleDown, child: SizedBox(width: 320, height: 350, child: art)))),
                const SizedBox(height: 20),
                text,
              ]),
            ),
          ),
        ),
      );
    });
  }
}

// ───────────────────────── Dibujos ─────────────────────────

/// Aparece con un pequeño desplazamiento hacia arriba (con retraso [delay] en ms).
class _Rise extends StatelessWidget {
  final Widget child;
  final int delay;
  const _Rise({required this.child, this.delay = 0});

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: Duration(milliseconds: 420 + delay),
        curve: Interval(delay / (420 + delay), 1, curve: Curves.easeOutBack),
        builder: (_, v, child) => Opacity(opacity: v.clamp(0, 1), child: Transform.translate(offset: Offset(0, 18 * (1 - v)), child: child)),
        child: child,
      );
}

class _JarsArt extends StatelessWidget {
  const _JarsArt();

  @override
  Widget build(BuildContext context) {
    final t = TutS.of(context);
    Accent acc(String key) {
      final x = Accent.byKey(key);
      return T.light ? x.forLight() : x;
    }

    Widget jar(String name, String key, int delay, double tilt) {
      final x = acc(key);
      return _Rise(
        delay: delay,
        child: Transform.rotate(
          angle: tilt,
          child: Container(
            width: 220,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            margin: const EdgeInsets.symmetric(vertical: 6),
            decoration: BoxDecoration(color: T.surf1, borderRadius: BorderRadius.circular(22), border: Border.all(color: x.color.withValues(alpha: 0.6), width: 1.5)),
            child: Row(children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(color: x.container, shape: BoxShape.circle),
                child: Icon(Icons.savings_rounded, size: 20, color: x.color),
              ),
              const SizedBox(width: 12),
              Expanded(child: Text(name, style: T.tx(16, FontWeight.w800, T.text))),
              Container(width: 12, height: 12, decoration: BoxDecoration(color: x.color, shape: BoxShape.circle)),
            ]),
          ),
        ),
      );
    }

    return Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      jar(t.jarPersonal, 'green', 0, -0.03),
      jar(t.jarCouple, 'pink', 140, 0.02),
      jar(t.jarBusiness, 'blue', 280, -0.015),
    ]);
  }
}

/// Entrada rápida en miniatura: el importe se escribe solo y se resaltan las teclas.
class _KeypadArt extends StatefulWidget {
  const _KeypadArt();

  @override
  State<_KeypadArt> createState() => _KeypadArtState();
}

class _KeypadArtState extends State<_KeypadArt> {
  static const _seq = ['1', '2', ',', '5', '0', 'cat'];
  int step = -1;
  Timer? timer;

  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(milliseconds: 650), (_) {
      if (mounted) setState(() => step = step >= _seq.length + 2 ? -1 : step + 1);
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final en = Localizations.localeOf(context).languageCode == 'en';
    final typed = [for (var i = 0; i <= step && i < _seq.length; i++) _seq[i]].where((k) => k != 'cat').join();
    final shown = typed.isEmpty ? '0' : (en ? typed.replaceAll(',', '.') : typed);
    final pressed = step >= 0 && step < _seq.length ? _seq[step] : null;
    final saved = step >= _seq.length - 1;
    Widget key(String k) {
      final on = pressed == k;
      return AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        width: 56,
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: on ? context.accent.container : T.surf2, borderRadius: BorderRadius.circular(14)),
        child: k == '⌫'
            ? Icon(Icons.backspace_rounded, size: 18, color: T.textDim)
            : Text(en && k == ',' ? '.' : k, style: T.tx(17, FontWeight.w700, on ? context.accent.light : T.text)),
      );
    }

    return Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      AnimatedSwitcher(
        duration: const Duration(milliseconds: 160),
        child: Text(en ? '−€$shown' : '−$shown €', key: ValueKey(shown), style: T.tx(36, FontWeight.w800, T.expense).copyWith(letterSpacing: -1)),
      ),
      const SizedBox(height: 12),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (final (icon, color) in const [('food', 0), ('car', 1), ('home', 3)])
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: AnimatedScale(
              scale: pressed == 'cat' && icon == 'food' ? 1.18 : 1,
              duration: const Duration(milliseconds: 160),
              child: TonalIcon(icon, T.categoryColor(color), size: 44, radius: 16),
            ),
          ),
      ]),
      const SizedBox(height: 12),
      for (final row in const [['7', '8', '9'], ['4', '5', '6'], ['1', '2', '3'], [',', '0', '⌫']])
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            for (final k in row) Padding(padding: const EdgeInsets.symmetric(horizontal: 3), child: key(k)),
          ]),
        ),
      SizedBox(
        height: 22,
        child: AnimatedOpacity(
          opacity: saved ? 1 : 0,
          duration: const Duration(milliseconds: 200),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.check_circle_rounded, size: 18, color: T.income),
            const SizedBox(width: 6),
            Text(context.s.saved, style: T.tx(13, FontWeight.w700, T.income)),
          ]),
        ),
      ),
    ]);
  }
}

class _NotificationArt extends StatelessWidget {
  const _NotificationArt();

  @override
  Widget build(BuildContext context) {
    final t = TutS.of(context);
    final a = context.accent;
    final en = Localizations.localeOf(context).languageCode == 'en';
    return Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      _Rise(
        child: Container(
          width: 300,
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
          decoration: BoxDecoration(color: T.surf2, borderRadius: BorderRadius.circular(24)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(color: a.color, shape: BoxShape.circle),
                child: Icon(Icons.savings_rounded, size: 14, color: a.ink),
              ),
              const SizedBox(width: 8),
              Text('TupuCash · 09:00', style: T.tx(12, FontWeight.w600, T.textDim)),
            ]),
            const SizedBox(height: 10),
            Text('${t.sampleToday} · ${t.sampleRent}', style: T.tx(15, FontWeight.w800, T.text)),
            const SizedBox(height: 2),
            Text(en ? '€650.00 · ${t.jarPersonal}' : '650,00 € · ${t.jarPersonal}', style: T.tx(13, FontWeight.w500, T.textDim)),
            const SizedBox(height: 6),
            Row(children: [
              TextButton(onPressed: null, child: Text(t.samplePaid, style: T.tx(13, FontWeight.w800, a.color))),
              TextButton(onPressed: null, child: Text(t.sampleTomorrow, style: T.tx(13, FontWeight.w800, a.color))),
            ]),
          ]),
        ),
      ),
      const SizedBox(height: 18),
      _Rise(
        delay: 200,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          TonalIcon('key', T.categoryColor(3), size: 44, radius: 16),
          const SizedBox(width: 10),
          TonalIcon('briefcase', T.categoryColor(3), size: 44, radius: 16),
          const SizedBox(width: 10),
          TonalIcon('savings', T.categoryColor(1), size: 44, radius: 16),
          const SizedBox(width: 10),
          TonalIcon('bolt', T.categoryColor(2), size: 44, radius: 16),
        ]),
      ),
    ]);
  }
}

class _ProtectArt extends StatelessWidget {
  const _ProtectArt();

  @override
  Widget build(BuildContext context) {
    final t = TutS.of(context);
    final a = context.accent;
    Widget row(IconData icon, String label, int delay) => _Rise(
          delay: delay,
          child: Container(
            width: 280,
            margin: const EdgeInsets.symmetric(vertical: 6),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(color: T.surf1, borderRadius: BorderRadius.circular(20)),
            child: Row(children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: a.container, borderRadius: BorderRadius.circular(14)),
                child: Icon(icon, color: a.color, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(child: Text(label, style: T.tx(14, FontWeight.w700, T.text))),
              Icon(Icons.check_circle_rounded, color: a.color, size: 20),
            ]),
          ),
        );
    return Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      row(Icons.backup_rounded, t.protectBackup, 0),
      row(Icons.lock_rounded, t.protectLock, 140),
      row(Icons.visibility_off_rounded, t.protectPrivacy, 280),
    ]);
  }
}

/// Dibujo genérico de una guía: un icono grande con otros pequeños alrededor.
class _IconArt extends StatelessWidget {
  final IconData icon;
  final List<(String, int)> around;
  const _IconArt(this.icon, [this.around = const []]);

  @override
  Widget build(BuildContext context) {
    final a = context.accent;
    const spots = [Alignment(-0.8, -0.7), Alignment(0.8, -0.65), Alignment(-0.75, 0.75), Alignment(0.8, 0.75)];
    return Stack(children: [
      Center(
        child: _Rise(
          child: Container(
            width: 120,
            height: 120,
            decoration: BoxDecoration(color: a.container, borderRadius: BorderRadius.circular(36)),
            child: Icon(icon, size: 60, color: a.color),
          ),
        ),
      ),
      for (var i = 0; i < around.length && i < spots.length; i++)
        Align(
          alignment: spots[i],
          child: _Rise(delay: 100 + i * 100, child: TonalIcon(around[i].$1, T.categoryColor(around[i].$2), size: 48, radius: 18)),
        ),
    ]);
  }
}

// ───────────────────────── Guías ─────────────────────────

/// Va a una pestaña del menú principal (cerrando lo que haya encima).
Future<void> _goTab(BuildContext context, WidgetRef ref, int tab) async {
  Navigator.of(context).popUntil((r) => r.isFirst);
  ref.read(shellTabProvider.notifier).set(tab);
}

List<Guide> guides(BuildContext context) {
  final t = TutS.of(context);
  WidgetBuilder art(IconData icon, [List<(String, int)> around = const []]) => (_) => _IconArt(icon, around);
  TutAction open(String label, IconData icon, Widget Function() page) =>
      TutAction(label, icon, (c, ref) => Navigator.push(c, appPageRoute(builder: (_) => page())));
  return [
    Guide(t.gEntry, t.gEntrySub, Icons.add_circle_rounded, [
      TutStep(title: t.gEntry1T, body: t.gEntry1, art: art(Icons.add_rounded, [('cart', 0), ('briefcase', 3), ('swap', 1)])),
      TutStep(title: t.gEntry2T, body: t.gEntry2, art: (_) => const _KeypadArt()),
      TutStep(title: t.gEntry3T, body: t.gEntry3, art: art(Icons.category_rounded, [('food', 0), ('cart', 0), ('restaurant', 0), ('coffee', 0)])),
      TutStep(title: t.gEntry4T, body: t.gEntry4, art: art(Icons.receipt_long_rounded, [('calendar', 1), ('notes', 2), ('camera', 4), ('label', 5)])),
      TutStep(title: t.gEntry5T, body: t.gEntry5, art: art(Icons.call_split_rounded, [('food', 0), ('home', 3)])),
      TutStep(title: t.gEntry7T, body: t.gEntry7, art: art(Icons.edit_note_rounded, [('notes', 2), ('undo', 5)])),
      TutStep(
        title: t.gEntry6T,
        body: t.gEntry6,
        art: art(Icons.edit_rounded, [('trash', 6), ('undo', 5)]),
        actions: [TutAction(t.tryIt, Icons.add_rounded, (c, ref) => QuickEntryPage.open(c))],
      ),
    ]),
    Guide(t.gSched, t.gSchedSub, Icons.event_repeat_rounded, [
      TutStep(title: t.gSched1T, body: t.gSched1, art: art(Icons.event_repeat_rounded, [('key', 3), ('briefcase', 3), ('bolt', 2), ('wifi', 1)])),
      TutStep(title: t.gSched2T, body: t.gSched2, art: art(Icons.schedule_rounded, [('alarmclock', 2), ('calendar', 1)])),
      TutStep(title: t.gSched3T, body: t.gSched3, art: art(Icons.pending_actions_rounded, [('clock', 6)])),
      TutStep(
        title: t.gSched4T,
        body: t.gSched4,
        art: art(Icons.tune_rounded, [('cart', 0), ('briefcase', 3), ('savings', 1), ('handshake', 4)]),
        actions: [open(t.openReminders, Icons.notifications_active_rounded, () => const RemindersPage())],
      ),
      TutStep(
        title: t.gSched5T,
        body: t.gSched5,
        art: (_) => const _NotificationArt(),
        actions: [open(t.openSchedules, Icons.event_repeat_rounded, () => const SchedulesPage())],
      ),
    ], advanced: true),
    Guide(t.gBudget, t.gBudgetSub, Icons.pie_chart_rounded, [
      TutStep(title: t.gBudget1T, body: t.gBudget1, art: art(Icons.pie_chart_rounded, [('food', 0), ('home', 3), ('ticket', 4)])),
      TutStep(title: t.gBudget2T, body: t.gBudget2, art: art(Icons.edit_rounded, [('cart', 0)])),
      TutStep(
        title: t.gBudget3T,
        body: t.gBudget3,
        art: art(Icons.trending_up_rounded, [('warning', 2)]),
        actions: [TutAction(t.openBudget, Icons.pie_chart_rounded, (c, ref) => _goTab(c, ref, 2))],
      ),
    ]),
    Guide(t.gReports, t.gReportsSub, Icons.bar_chart_rounded, [
      TutStep(title: t.gReports1T, body: t.gReports1, art: art(Icons.bar_chart_rounded, [('piechart', 1), ('trend', 3), ('candles', 4)])),
      TutStep(title: t.gReports2T, body: t.gReports2, art: art(Icons.help_rounded)),
      TutStep(
        title: t.gReports3T,
        body: t.gReports3,
        art: art(Icons.ios_share_rounded, [('calendar', 1), ('receipt', 6)]),
        actions: [TutAction(t.openReports, Icons.bar_chart_rounded, (c, ref) => _goTab(c, ref, 3))],
      ),
    ], advanced: true),
    Guide(t.gInvest, t.gInvestSub, Icons.trending_up_rounded, [
      TutStep(title: t.gInvest1T, body: t.gInvest1, art: art(Icons.show_chart_rounded, [('stacked', 1), ('bitcoin', 2)])),
      TutStep(title: t.gInvest2T, body: t.gInvest2, art: art(Icons.pie_chart_rounded, [('chart', 1), ('world', 3)])),
      TutStep(title: t.gInvest3T, body: t.gInvest3, art: art(Icons.event_repeat_rounded, [('bank', 1), ('swap', 3)])),
      TutStep(
        title: t.gInvest4T,
        body: t.gInvest4,
        art: art(Icons.trending_up_rounded, [('coins', 2)]),
        actions: [TutAction(t.openBalance, Icons.account_balance_wallet_rounded, (c, ref) => _goTab(c, ref, 1))],
      ),
    ], advanced: true),
    Guide(t.gLoans, t.gLoansSub, Icons.request_page_rounded, [
      TutStep(title: t.gLoans1T, body: t.gLoans1, art: art(Icons.home_rounded, [('key', 3), ('loan', 6)])),
      TutStep(title: t.gLoans2T, body: t.gLoans2, art: art(Icons.percent_rounded, [('calendar', 1)])),
      TutStep(
        title: t.gLoans3T,
        body: t.gLoans3,
        art: art(Icons.trending_down_rounded, [('bank', 1)]),
        actions: [TutAction(t.openBalance, Icons.account_balance_wallet_rounded, (c, ref) => _goTab(c, ref, 1))],
      ),
    ], advanced: true),
    Guide(t.gDebts, t.gDebtsSub, Icons.handshake_rounded, [
      TutStep(title: t.gDebts1T, body: t.gDebts1, art: art(Icons.handshake_rounded, [('friends', 4), ('family', 5)])),
      TutStep(title: t.gDebts2T, body: t.gDebts2, art: art(Icons.payments_rounded, [('cash', 3)])),
      TutStep(
        title: t.gDebts3T,
        body: t.gDebts3,
        art: art(Icons.notifications_active_rounded, [('calendar', 1)]),
        actions: [open(t.openDebts, Icons.handshake_rounded, () => const DebtsPage())],
      ),
    ], advanced: true),
    Guide(t.gReconcile, t.gReconcileSub, Icons.verified_rounded, [
      TutStep(title: t.gReconcile1T, body: t.gReconcile1, art: art(Icons.compare_arrows_rounded, [('bank', 1), ('receipt', 6)])),
      TutStep(title: t.gReconcile2T, body: t.gReconcile2, art: art(Icons.checklist_rounded)),
      TutStep(
        title: t.gReconcile3T,
        body: t.gReconcile3,
        art: art(Icons.verified_rounded, [('scale', 6)]),
        actions: [TutAction(t.openBalance, Icons.account_balance_wallet_rounded, (c, ref) => _goTab(c, ref, 1))],
      ),
    ], advanced: true),
    Guide(t.gImport, t.gImportSub, Icons.download_rounded, [
      TutStep(title: t.gImport1T, body: t.gImport1, art: art(Icons.phone_android_rounded, [('swap', 1)])),
      TutStep(title: t.gImport2T, body: t.gImport2, art: art(Icons.account_balance_rounded, [('receipt', 6)])),
      TutStep(
        title: t.gImport3T,
        body: t.gImport3,
        art: art(Icons.fact_check_rounded, [('handyman', 2)]),
        actions: [open(t.openImport, Icons.download_rounded, () => const ImportPage())],
      ),
    ], advanced: true),
    Guide(t.gSafety, t.gSafetySub, Icons.shield_rounded, [
      TutStep(title: t.gSafety1T, body: t.gSafety1, art: art(Icons.backup_rounded, [('clock', 6)])),
      TutStep(title: t.gSafety2T, body: t.gSafety2, art: art(Icons.cloud_upload_rounded, [('cloud', 1)])),
      TutStep(title: t.gSafety3T, body: t.gSafety3, art: art(Icons.lock_rounded, [('fingerprint', 4)])),
      TutStep(
        title: t.gSafety4T,
        body: t.gSafety4,
        art: (_) => const _ProtectArt(),
        actions: [open(t.openBackup, Icons.backup_rounded, () => const BackupPage())],
      ),
    ]),
    Guide(t.gJars, t.gJarsSub, Icons.savings_rounded, [
      TutStep(title: t.gJars1T, body: t.gJars1, art: (_) => const _JarsArt()),
      TutStep(title: t.gJars2T, body: t.gJars2, art: art(Icons.swap_horiz_rounded)),
      TutStep(
        title: t.gJars3T,
        body: t.gJars3,
        art: art(Icons.palette_rounded),
        actions: [TutAction(t.openJars, Icons.savings_rounded, (c, ref) => showJarPicker(c, ref))],
      ),
    ]),
  ];
}

/// Recorrido guiado de cada guía (por su título).
GuidedTour? tourFor(BuildContext context, Guide g, {required bool simple}) {
  final t = TutS.of(context);
  final title = g.title;
  if (title == t.gEntry) return entryTour(context, simple: simple);
  if (title == t.gSched) return schedulesTour(context, simple: simple);
  if (title == t.gBudget) return budgetTour(context, simple: simple);
  if (title == t.gReports) return reportsTour(context, simple: simple);
  if (title == t.gInvest || title == t.gLoans) return newAccountTour(context, title, simple: simple);
  if (title == t.gDebts) return debtsTour(context, simple: simple);
  if (title == t.gReconcile) return reconcileTour(context, simple: simple);
  if (title == t.gImport) return importTour(context, simple: simple);
  if (title == t.gSafety) return safetyTour(context, simple: simple);
  if (title == t.gJars) return jarsTour(context, simple: simple);
  return null;
}

/// Más → Tutoriales: la introducción (guiada) y cada guía, guiada o para leer (en modo sencillo, solo guiada).
class TutorialsPage extends ConsumerWidget {
  const TutorialsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = TutS.of(context);
    final a = context.accent;
    final simple = ref.watch(settingsProvider.select((x) => x.simple));
    final list = [for (final g in guides(context)) if (!simple || !g.advanced) g];
    Widget tile(IconData icon, String title, String sub, VoidCallback onTap) => ListTile(
          minTileHeight: 64,
          leading: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: a.container, borderRadius: BorderRadius.circular(14)),
            child: Icon(icon, color: a.color, size: 22),
          ),
          title: Text(title, style: T.tx(15, FontWeight.w700, T.text)),
          subtitle: Text(sub, style: T.tx(12, FontWeight.w500, T.textDim)),
          trailing: Icon(Icons.chevron_right_rounded, color: T.textFaint),
          onTap: onTap,
        );
    void read(Guide g) =>
        Navigator.push(context, appPageRoute(name: 'TutorialPage', builder: (_) => TutorialPage(steps: g.steps, finishLabel: t.done, title: g.title)));
    Future<void> open(Guide g) async {
      final tour = tourFor(context, g, simple: simple);
      if (tour == null) return read(g);
      if (simple) return startGuide(context, ref, tour);
      final r = await showOptionsSheet<String>(context, title: g.title, options: [
        (label: t.guideMe, sub: t.guideMeSub, trailing: null, value: 'guide', selected: false),
        (label: t.readIt, sub: t.readItSub, trailing: null, value: 'read', selected: false),
      ]);
      if (!context.mounted) return;
      if (r == 'guide') await startGuide(context, ref, tour);
      if (r == 'read') read(g);
    }

    return Scaffold(
      appBar: AppBar(title: Text(t.tutorials, style: T.tx(20, FontWeight.w800, T.text)), backgroundColor: T.bg),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
        Panel(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: tile(Icons.waving_hand_rounded, t.introTitle, t.introSub, () => startGuide(context, ref, introTour(context, simple: simple))),
        ),
        SectionLabel(t.guides),
        Panel(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(children: [
            for (final g in list) tile(g.icon, g.title, '${g.sub} · ${t.stepsCount(g.steps.length)}', () => open(g)),
          ]),
        ),
      ]),
    );
  }
}
