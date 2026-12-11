import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/tutorial_strings.dart';
import '../state/notifications.dart';
import '../state/providers.dart';
import 'account_page.dart' show showNewAccountSheet;
import 'csv_import_page.dart';
import 'guide.dart';
import 'widgets.dart';

/// Recorridos guiados sobre la app de verdad: resaltan el elemento que toca usar y avanzan al tocarlo.
/// Los que crean datos (apuntar, programar…) se hacen en una hucha de prácticas que se borra al terminar.

GuideStep _start(String text) => GuideStep(null, text, before: (c, r) => guideTab(c, r, 0));
GuideStep _tab(int i, String text, {String? waitFor}) => GuideStep('tab$i', text, tap: true, waitFor: waitFor);
GuideStep _end(TutS t, {bool practice = true}) => GuideStep(null, practice ? t.iEndShort : t.guideDone);

/// Apuntar un gasto de principio a fin (+ → categoría → subcategoría → importe → guardar).
List<GuideStep> _entry(TutS t, {required bool simple, bool account = true, bool extras = false, String? saveWaitFor}) => [
      GuideStep('fab', t.iFab, tap: true),
      GuideStep('qe.kind', t.iKind),
      GuideStep('qe.cat0', t.iCat, tap: true),
      GuideStep('qe.sub0', t.iSub, tap: true, waitFor: 'qe.keypad'),
      GuideStep('qe.keypad', t.iKeypad),
      if (account) GuideStep('qe.account', t.iAccount),
      if (extras) GuideStep('qe.date', t.eDate),
      if (extras && !simple) GuideStep('qe.details', t.eDetails),
      if (extras && !simple) GuideStep('qe.split', t.eSplit),
      GuideStep('qe.save', t.iSave, tap: true, waitFor: saveWaitFor),
    ];

/// La introducción: lo principal, practicando en la hucha de prácticas.
GuidedTour introTour(BuildContext context, {required bool simple}) {
  final t = TutS.of(context);
  return GuidedTour('intro', [
    _start('${t.iWelcome}${t.practiceNote}'),
    GuideStep('today.jar', t.iJar),
    ..._entry(t, simple: simple, saveWaitFor: 'tab1'),
    _tab(1, t.iSaved, waitFor: 'bal.net'),
    GuideStep('bal.net', t.iNet),
    GuideStep('bal.newAccount', t.iNewAccount),
    _tab(2, t.iBudgetTab, waitFor: 'bud.edit'),
    GuideStep('bud.edit', t.iBudget),
    if (!simple) ...[
      _tab(3, t.iReportsTab, waitFor: 'rpt.card0'),
      GuideStep('rpt.card0', t.iReports),
    ],
    _tab(4, t.iMoreTab, waitFor: 'more.backup'),
    GuideStep('more.backup', t.iBackup),
    GuideStep('more.settings', t.iSettings, actions: [
      GuideAction(t.enableReminders, (c, r) => Notifications.askPermissionOnce(r.read(repositoryProvider), force: true),
          icon: Icons.notifications_active_rounded, doneLabel: t.remindersOn),
    ]),
    GuideStep('more.tutorials', t.iTutorials),
    GuideStep(null, t.iEnd, actions: [
      GuideAction(t.createAccount, (c, r) async {
        await guideTab(c, r, 1);
        if (c.mounted) await showNewAccountSheet(c, r);
      }, icon: Icons.add_card_rounded, ends: true),
      if (!simple)
        GuideAction(t.importData, (c, r) => Navigator.push(c, appPageRoute(name: 'ImportPage', builder: (_) => const ImportPage())), icon: Icons.download_rounded, ends: true),
    ]),
  ]);
}

GuidedTour entryTour(BuildContext context, {required bool simple}) {
  final t = TutS.of(context);
  return GuidedTour('entry', [
    _start('${t.gEntry}. ${t.practiceNote}'),
    ..._entry(t, simple: simple, account: true, extras: true, saveWaitFor: 'today.first'),
    GuideStep('today.first', t.eTile),
    _end(t),
  ]);
}

GuidedTour schedulesTour(BuildContext context, {required bool simple}) {
  final t = TutS.of(context);
  return GuidedTour('schedules', [
    _start('${t.gSched}. ${t.practiceNote}'),
    GuideStep('fab', t.iFab, tap: true),
    GuideStep('qe.cat0', t.iCat, tap: true),
    GuideStep('qe.sub0', t.iSub, tap: true, waitFor: 'qe.keypad'),
    GuideStep('qe.keypad', t.iKeypad),
    GuideStep('qe.repeat', t.sRepeat, tap: true, waitFor: 'rep.month'),
    GuideStep('rep.month', t.sMonthly, tap: true, waitFor: 'rep.time'),
    GuideStep('rep.time', t.sTime),
    GuideStep('rep.auto', t.sAuto),
    GuideStep('rep.save', t.sSaveSheet, tap: true, waitFor: 'qe.save'),
    GuideStep('qe.save', t.sSaveEntry, tap: true, waitFor: 'tab4'),
    _tab(4, t.sMore, waitFor: 'more.schedules'),
    GuideStep('more.schedules', t.sSchedules, tap: true, waitFor: 'sch.list'),
    GuideStep('sch.list', t.sList),
    _end(t),
  ]);
}

GuidedTour budgetTour(BuildContext context, {required bool simple}) {
  final t = TutS.of(context);
  return GuidedTour('budget', [
    _start('${t.gBudget}. ${t.practiceNote}'),
    _tab(2, t.bTab, waitFor: 'bud.periods'),
    GuideStep('bud.periods', t.bPeriods),
    GuideStep('bud.edit', t.bEdit, tap: true, waitFor: 'bud.editList'),
    GuideStep('bud.editList', t.bList),
    _end(t),
  ]);
}

GuidedTour reportsTour(BuildContext context, {required bool simple}) {
  final t = TutS.of(context);
  return GuidedTour('reports', [
    _start('${t.gReports}. ${t.gReportsSub}.'),
    _tab(3, t.rTab, waitFor: 'rpt.card0'),
    GuideStep('rpt.card0', t.rCard, tap: true, waitFor: 'rpt.help'),
    GuideStep('rpt.help', t.rHelp),
    GuideStep('rpt.export', t.rExport),
    _end(t, practice: false),
  ], practice: false);
}

GuidedTour safetyTour(BuildContext context, {required bool simple}) {
  final t = TutS.of(context);
  return GuidedTour('safety', [
    _start('${t.gSafety}. ${t.gSafetySub}.'),
    _tab(4, t.kMore, waitFor: 'more.backup'),
    GuideStep('more.backup', t.kBackup, tap: true, waitFor: 'bk.auto'),
    GuideStep('bk.auto', t.kAuto),
    GuideStep('bk.external', t.kExternal),
    GuideStep('more.settings', t.kSettings, tap: true, waitFor: 'set.security', before: (c, r) => guideTab(c, r, 4)),
    GuideStep('set.security', t.kLock),
    GuideStep('set.privacy', t.kPrivacy),
    _end(t, practice: false),
  ], practice: false);
}

GuidedTour jarsTour(BuildContext context, {required bool simple}) {
  final t = TutS.of(context);
  return GuidedTour('jars', [
    _start('${t.gJars}. ${t.gJarsSub}.'),
    GuideStep('today.jar', t.jJar, tap: true, waitFor: 'jars.list'),
    GuideStep('jars.list', t.jList),
    _end(t, practice: false),
  ], practice: false);
}

GuidedTour debtsTour(BuildContext context, {required bool simple}) {
  final t = TutS.of(context);
  return GuidedTour('debts', [
    _start('${t.gDebts}. ${t.practiceNote}'),
    _tab(4, t.dMore, waitFor: 'more.debts'),
    GuideStep('more.debts', t.dDebts, tap: true, waitFor: 'debts.add'),
    GuideStep('debts.add', t.dAdd),
    _end(t),
  ]);
}

GuidedTour importTour(BuildContext context, {required bool simple}) {
  final t = TutS.of(context);
  return GuidedTour('import', [
    _start('${t.gImport}. ${t.gImportSub}.'),
    _tab(4, t.mMore, waitFor: 'more.import'),
    GuideStep('more.import', t.mImport, tap: true, waitFor: 'imp.list'),
    GuideStep('imp.list', t.mList),
    _end(t, practice: false),
  ], practice: false);
}

GuidedTour reconcileTour(BuildContext context, {required bool simple}) {
  final t = TutS.of(context);
  return GuidedTour('reconcile', [
    _start('${t.gReconcile}. ${t.practiceNote}'),
    _tab(1, t.aTab, waitFor: 'bal.account0'),
    GuideStep('bal.account0', t.aAccount, tap: true, waitFor: 'acc.settings'),
    GuideStep('acc.settings', t.aSettings, tap: true, waitFor: 'acc.reconcile'),
    GuideStep('acc.reconcile', t.aReconcile),
    _end(t),
  ]);
}

GuidedTour newAccountTour(BuildContext context, String title, {required bool simple}) {
  final t = TutS.of(context);
  return GuidedTour('newaccount', [
    _start('$title. ${t.practiceNote}'),
    _tab(1, t.vTab, waitFor: 'bal.newAccount'),
    GuideStep('bal.newAccount', t.vNew, tap: true, waitFor: 'newacc.type'),
    GuideStep('newacc.type', t.vType),
    _end(t),
  ]);
}

/// Primera vez que se abre la app: la introducción guiada (y no vuelve a salir sola).
Future<void> startFirstRunIntro(BuildContext context, WidgetRef ref) async {
  await ref.read(repositoryProvider).setPref('tutorialDone', '1');
  if (!context.mounted) return;
  await startGuide(context, ref, introTour(context, simple: ref.read(settingsProvider).simple));
}
