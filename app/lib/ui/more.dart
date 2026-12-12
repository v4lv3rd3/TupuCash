import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/debug_log.dart';
import '../data/db.dart' show Jar;
import '../data/inflation.dart' show inflationProvider;
import '../data/updates.dart' show appVersion;
import '../l10n/strings.dart';
import '../l10n/sync_strings.dart';
import '../l10n/tutorial_strings.dart';
import '../state/perf_provider.dart';
import '../state/providers.dart';
import '../state/sharing.dart';
import '../state/sync_provider.dart';
import 'app_switch.dart';
import 'backup_page.dart';
import 'categories.dart';
import 'csv_import_page.dart';
import 'debug_log_ui.dart';
import 'inflation_page.dart';
import 'balance.dart' show showAccountPicker;
import '../data/repository.dart' show AccountBalance;
import 'debts.dart';
import '../data/debts.dart' show Debts;
import 'jar_picker.dart';
import 'options_search.dart';
import 'quick_entry.dart' show quickEntryOptionsProvider;
import 'lock.dart';
import 'members_page.dart';
import 'reminders_page.dart';
import 'schedules.dart';
import 'sync_page.dart';
import 'theme.dart';
import 'tutorial.dart';
import 'txn_pages.dart';
import 'e2e_ui.dart';
import 'two_factor_ui.dart';
import 'update_ui.dart';
import 'web_lock.dart';
import 'widgets.dart';
import 'guide.dart';

/// Fila de las listas de Más y Ajustes.
Widget moreRow(IconData icon, String label, String? sub, VoidCallback? onTap, {Widget? trailing}) => ListTile(
      minTileHeight: 56,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18),
      leading: Icon(icon, color: T.textDim),
      title: Text(label, style: T.tx(15, FontWeight.w600, T.text)),
      subtitle: sub == null ? null : Text(sub, style: T.tx(12, FontWeight.w500, T.textDim)),
      trailing: trailing ?? (onTap == null ? null : Icon(Icons.chevron_right_rounded, color: T.textFaint)),
      onTap: onTap,
    );

/// «Miembros» de la hucha (con servidor): quién está y con qué rol; ahí se comparte.
class MembersRow extends ConsumerWidget {
  final Jar jar;
  const MembersRow({super.key, required this.jar});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final access = ref.watch(jarAccessProvider)[jar.id];
    return moreRow(Icons.group_rounded, s.members, s.membersSub(access?.members.length ?? 1),
        () => Navigator.push(context, appPageRoute(name: 'MembersPage', builder: (_) => MembersPage(jar: jar))));
  }
}

/// «Cuenta predeterminada» de la hucha (en Más y en Ajustes): la que se pone cuando nada indica otra.
class DefaultAccountRow extends ConsumerWidget {
  const DefaultAccountRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final jar = ref.watch(currentJarProvider);
    final id = ref.watch(defaultAccountIdProvider);
    final accounts = ref.watch(accountsProvider).value ?? const <AccountBalance>[];
    final name = accounts.where((b) => b.account.id == id).firstOrNull?.account.name;
    return moreRow(Icons.account_balance_wallet_rounded, s.jarDefaultAccount, name == null ? s.jarDefaultAccountNone : s.jarDefaultAccountSub(name),
        jar == null || name == null
            ? null
            : () async {
                final r = await showAccountPicker(context, ref,
                    title: s.jarDefaultAccount, selected: id, include: (a) => !Debts.isDebt(a));
                if (r == null || r.isEmpty) return;
                await ref
                    .read(chosenDefaultAccountProvider.notifier)
                    .set(r)
                    .catchError((Object e, StackTrace st) => DebugLog.error('ajustes', e, st));
              });
  }
}

/// Pestaña Más: accesos directos arriba, lo de la hucha y la app debajo. Los ajustes, en su propia pantalla.
class MorePage extends ConsumerWidget {
  const MorePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final t = TutS.of(context);
    final simple = ref.watch(settingsProvider.select((x) => x.simple));
    final jar = ref.watch(currentJarProvider);
    final jars = ref.watch(jarsProvider).value ?? const [];
    void push(Widget Function() page) => Navigator.push(context, appPageRoute(builder: (_) => page()));

    final shortcuts = <(String, IconData, String, VoidCallback)>[
      // De lo que más se usa a lo que menos; la Papelera, al final.
      ('more.search', Icons.search_rounded, s.searchShort, () => push(() => const SearchPage())),
      if (!simple) ('more.schedules', Icons.event_repeat_rounded, s.schedules, () => push(() => const SchedulesPage())),
      if (!simple) ('more.debts', Icons.handshake_rounded, s.debtsShort, () => push(() => const DebtsPage())),
      ('more.categories', Icons.category_rounded, s.categories, () => push(() => const CategoriesPage())),
      ('more.backup', Icons.backup_rounded, s.backupShort, () => push(() => const BackupPage())),
      ('more.trash', Icons.delete_sweep_rounded, s.trash, () => push(() => const TrashPage())),
    ];

    return SafeArea(
      bottom: false,
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 14, 16, 24), children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 0, 14),
          child: Row(children: [
            Expanded(child: Text(s.more, style: T.tx(26, FontWeight.w800, T.text).copyWith(letterSpacing: -0.5))),
            GuideTarget('more.search.options', child: IconButton(
              tooltip: s.optionsSearch,
              icon: Icon(Icons.search_rounded, color: T.textDim),
              onPressed: () => push(() => const OptionsSearchPage()),
            )),
          ]),
        ),
        LayoutBuilder(builder: (ctx, c) {
          final cols = c.maxWidth > 560 ? 6 : 3;
          const gap = 10.0;
          final w = (c.maxWidth - gap * (cols - 1)) / cols;
          return Wrap(spacing: gap, runSpacing: gap, children: [
            for (final (id, icon, label, onTap) in shortcuts)
              SizedBox(width: w, child: GuideTarget(id, child: _Shortcut(icon: icon, label: label, onTap: onTap))),
          ]);
        }),
        const SizedBox(height: 10),
        GuideTarget('more.sync', child: _SyncCard(onTap: () => push(() => const SyncPage()))),
        if (jar != null) ...[
          SectionLabel('${s.jar} · ${jar.name}'),
          Panel(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(children: [
              moreRow(Icons.swap_horiz_rounded, s.changeJar, s.yourJars, () => showJarPicker(context, ref)),
              if (ref.watch(syncProvider).connected) MembersRow(jar: jar),
              const GuideTarget('more.defaultAccount', child: DefaultAccountRow()),
              if (!simple) moreRow(Icons.sell_rounded, s.tagsAndPayees, null, () => push(() => const TagsPayeesPage())),
              if (!simple) GuideTarget('more.import', child: moreRow(Icons.download_rounded, s.importTitle, s.importSub, () => push(() => const ImportPage()))),
              moreRow(Icons.savings_rounded, s.manageJars, '${jars.length}', () => push(() => const JarsPage())),
            ]),
          ),
        ],
        SectionLabel(s.appSection),
        Panel(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(children: [
            GuideTarget('more.settings', child: moreRow(Icons.settings_rounded, s.settings, s.settingsSub, () => push(() => const SettingsPage()))),
            GuideTarget('more.tutorials', child: moreRow(Icons.school_rounded, t.tutorials, t.tutorialsSub, () => push(() => const TutorialsPage()))),
            // Actualizaciones de la app: avisa aquí mismo si hay versión nueva. (La web se actualiza con el servidor.)
            if (!kIsWeb) Builder(builder: (context) {
              final r = ref.watch(updateProvider);
              return ListTile(
                minTileHeight: 56,
                leading: Icon(r == null ? Icons.update_rounded : Icons.system_update_rounded, color: r == null ? T.textDim : context.accent.color),
                title: Text(s.updates, style: T.tx(15, FontWeight.w600, T.text)),
                subtitle: Text(r == null ? '${s.version} $appVersion' : s.updateAvailable(r.version),
                    style: T.tx(12.5, FontWeight.w600, r == null ? T.textDim : context.accent.color)),
                trailing: Icon(Icons.chevron_right_rounded, color: T.textFaint),
                onTap: () => push(() => const UpdatesPage()),
              );
            }),
          ]),
        ),
        // Un administrador: abajo del todo, cambiar al panel (en la web, en la misma pestaña; en el móvil, en el
        // navegador; siempre en su puerto, nunca a través de este).
        if (ref.watch(adminPanelUrlProvider) case final url?)
            Padding(
              padding: const EdgeInsets.only(top: 20),
              child: Center(child: AppSwitch(inAdmin: false, clientLabel: s.clientApp, adminLabel: s.adminApp, onSwitch: () => openAdminPanel(context, url))),
            ),
        const SizedBox(height: 24),
        Center(child: Text('TupuCash $appVersion · ${s.version}', style: T.tx(12, FontWeight.w500, T.textFaint))),
      ]),
    );
  }
}

/// Sincronizar, a la vista en Más (junto a Copias): con su estado al momento.
class _SyncCard extends ConsumerWidget {
  final VoidCallback onTap;
  const _SyncCard({required this.onTap});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final a = context.accent;
    final st = ref.watch(syncProvider);
    final icon = !st.connected
        ? Icons.cloud_sync_rounded
        : st.running
            ? Icons.sync_rounded
            : st.error != null
                ? Icons.cloud_off_rounded
                : Icons.cloud_done_rounded;
    return Material(
      color: T.surf1,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          child: Row(children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: a.container, borderRadius: BorderRadius.circular(15)),
              child: Icon(icon, color: st.connected && st.error != null ? T.warning : a.color, size: 24),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(s.sync, style: T.tx(15, FontWeight.w700, T.text)),
                const SizedBox(height: 2),
                Text(syncStatusLine(s, st),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: T.tx(12, FontWeight.w500, st.connected && st.error != null ? T.warning : T.textDim)),
              ]),
            ),
            Icon(Icons.chevron_right_rounded, color: T.textFaint),
          ]),
        ),
      ),
    );
  }
}

class _Shortcut extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _Shortcut({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final a = context.accent;
    return Material(
      color: T.surf1,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 14, 8, 12),
          child: Column(children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: a.container, borderRadius: BorderRadius.circular(15)),
              child: Icon(icon, color: a.color, size: 24),
            ),
            const SizedBox(height: 8),
            WordSafeText(label, maxLines: 1, style: T.tx(13, FontWeight.w700, T.text)),
          ]),
        ),
      ),
    );
  }
}

/// Más → Ajustes: apariencia, modos, al apuntar, avisos, seguridad, la hucha actual, datos, actualizaciones y ayuda.
class SettingsPage extends ConsumerWidget {
  /// Sección a la que llevar y resaltar al abrir (desde el buscador de Más): `appearance`, `modes`, `quick`,
  /// `reminders`, `security`, `jar`, `data`, `updates`, `help`.
  final String? focus;
  const SettingsPage({super.key, this.focus});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final a = context.accent;
    final settings = ref.watch(settingsProvider);
    final simple = settings.simple;
    final jar = ref.watch(currentJarProvider);
    final notifier = ref.read(settingsProvider.notifier);
    final repo = ref.read(repositoryProvider);

    Widget segmented(List<(String, String)> items, String value, void Function(String) onChanged) => SegmentedButton<String>(
          showSelectedIcon: false,
          style: SegmentedButton.styleFrom(
            selectedBackgroundColor: a.container,
            selectedForegroundColor: a.light,
            foregroundColor: T.textDim,
            side: BorderSide(color: T.outline),
            textStyle: T.tx(13, FontWeight.w700),
            visualDensity: VisualDensity.compact,
          ),
          segments: [for (final (k, l) in items) ButtonSegment(value: k, label: Text(l))],
          selected: {value},
          onSelectionChanged: (v) => onChanged(v.first),
        );

    Future<void> editRates() async {
      if (jar == null) return;
      final accounts = ref.read(accountsProvider).value ?? const [];
      final rates = ref.read(ratesProvider);
      final others = {for (final b in accounts) b.account.currency}..remove(jar.baseCurrency);
      for (final cur in others) {
        if (!context.mounted) return;
        final v = await askText(context, title: s.currencyRate(jar.baseCurrency, cur), initial: (rates[cur] ?? 1).toString().replaceAll('.', ','));
        final parsed = double.tryParse((v ?? '').replaceAll(',', '.'));
        if (parsed != null && parsed > 0) await repo.setRates(jar.id, {cur: parsed});
      }
    }

    Widget switchRow(IconData icon, String title, String sub, bool value, ValueChanged<bool> onChanged) => SwitchListTile(
          secondary: Icon(icon, color: T.textDim),
          title: Text(title, style: T.tx(15, FontWeight.w600, T.text)),
          subtitle: Text(sub, style: T.tx(12, FontWeight.w500, T.textDim)),
          value: value,
          onChanged: onChanged,
        );

    return Scaffold(
      appBar: AppBar(title: Text(s.settings, style: T.tx(20, FontWeight.w800, T.text)), backgroundColor: T.bg),
      // Desde el buscador, todo construido: así se puede bajar hasta la sección pedida aunque esté al final.
      body: ListView(scrollCacheExtent: focus == null ? null : const ScrollCacheExtent.pixels(20000), padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
        // De lo que más se cambia a lo que menos; lo peligroso (borrar la hucha), al final de su sección.
        SectionLabel(s.appearance),
        Spotlight(id: 'appearance', focus: focus, child: Panel(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(s.accent, style: T.tx(15, FontWeight.w600, T.text))),
              Text(s.accentName(settings.accent), style: T.tx(13, FontWeight.w500, T.textDim)),
            ]),
            const SizedBox(height: 14),
            AccentSwatches(selected: settings.accent, onSelect: notifier.setAccent),
            const SizedBox(height: 10),
            Text(s.accentOfJar(jar?.name ?? ''), style: T.tx(12, FontWeight.w500, T.textDim)),
            Divider(height: 28, color: T.surf3),
            Text(s.theme, style: T.tx(15, FontWeight.w600, T.text)),
            const SizedBox(height: 10),
            SizedBox(width: double.infinity, child: segmented([('dark', s.dark), ('light', s.light), ('auto', s.auto)], settings.theme, notifier.setTheme)),
            const SizedBox(height: 18),
            Text(s.language, style: T.tx(15, FontWeight.w600, T.text)),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: segmented([('es', 'Español'), ('en', 'English'), ('auto', s.auto)], settings.locale, notifier.setLocale),
            ),
          ]),
        )),
        SectionLabel(s.modesSection),
        Spotlight(id: 'modes', focus: focus, child: Panel(
          padding: const EdgeInsets.fromLTRB(18, 6, 18, 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(s.todaySummary, style: T.tx(15, FontWeight.w600, T.text)),
              subtitle: Text(s.todaySummaryHint, style: T.tx(12, FontWeight.w500, T.textDim)),
              value: settings.todaySummary,
              onChanged: notifier.setTodaySummary,
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(s.simpleMode, style: T.tx(15, FontWeight.w600, T.text)),
              subtitle: Text(s.simpleModeHint, style: T.tx(12, FontWeight.w500, T.textDim)),
              value: settings.simple,
              onChanged: notifier.setSimple,
            ),
            GuideTarget('set.privacy', child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(s.privacyMode, style: T.tx(15, FontWeight.w600, T.text)),
              subtitle: Text(s.privacyModeHint, style: T.tx(12, FontWeight.w500, T.textDim)),
              value: settings.privacy,
              onChanged: notifier.setPrivacy,
            )),
          ]),
        )),
        SectionLabel(s.quickEntrySection),
        Spotlight(id: 'quick', focus: focus, child: Consumer(builder: (context, ref, _) {
          final qe = ref.watch(quickEntryOptionsProvider);
          final n = ref.read(quickEntryOptionsProvider.notifier);
          return Panel(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(children: [
              if (jar != null) const DefaultAccountRow(),
              switchRow(Icons.edit_note_rounded, s.qeDraftsOpt, s.qeDraftsOptSub, qe.drafts, n.setDrafts),
              switchRow(Icons.swipe_rounded, s.qeSwipeOpt, s.qeSwipeOptSub, qe.swipe, n.setSwipe),
              switchRow(Icons.schedule_rounded, s.qeAskTimeOpt, s.qeAskTimeOptSub, qe.askTime, n.setAskTime),
            ]),
          );
        })),
        // Avisos del sistema: solo en el móvil.
        if (!kIsWeb) ...[
          SectionLabel(s.reminders),
          Spotlight(id: 'reminders', focus: focus, child: Panel(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: moreRow(Icons.notifications_active_rounded, s.reminders, s.remindersSub,
                () => Navigator.push(context, appPageRoute(name: 'RemindersPage', builder: (_) => const RemindersPage()))),
          )),
        ],
        SectionLabel(s.security),
        Spotlight(id: 'security', focus: focus, child: const GuideTarget('set.security', child: kIsWeb ? WebSecurityPanel() : SecurityPanel())),
        // La verificación en dos pasos de la cuenta del servidor (con servidor).
        if (ref.watch(syncProvider.select((x) => x.connected)))
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Panel(padding: const EdgeInsets.symmetric(vertical: 4), child: const Column(children: [TwoFactorTile(), E2eTile()])),
          ),
        if (jar != null) ...[
          SectionLabel('${s.thisJar} · ${jar.name}'),
          Spotlight(id: 'jar', focus: focus, child: Panel(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(children: [
              moreRow(Icons.edit_rounded, s.rename, jar.name, () async {
                final name = await askText(context, title: s.rename, initial: jar.name);
                if (name != null && name.isNotEmpty) await repo.renameJar(jar.id, name);
              }),
              if (ref.watch(syncProvider).connected) MembersRow(jar: jar),
              if (!simple) moreRow(Icons.currency_exchange_rounded, s.currencies, '${s.mainCurrency}: ${jar.baseCurrency}', editRates),
              // Los tipos de cambio los buscan los móviles (el navegador solo habla con el servidor).
              if (!simple && !kIsWeb)
                switchRow(Icons.autorenew_rounded, s.autoRates, s.autoRatesSub, repo.jarSetting(jar, 'autoRates') != false, (v) async {
                  await repo.setJarSetting(jar.id, 'autoRates', v);
                  if (v) await ref.read(investmentsProvider).refreshRates(force: true);
                }),
              if (!simple)
                switchRow(Icons.trending_up_rounded, s.investmentAsExpense, s.investmentAsExpenseSub, repo.investmentAsExpenseOf(jar),
                    (v) => repo.setInvestmentAsExpense(jar.id, v)),
              ListTile(
                minTileHeight: 56,
                contentPadding: const EdgeInsets.symmetric(horizontal: 18),
                leading: Icon(Icons.delete_outline_rounded, color: T.expense),
                title: Text(s.deleteJar, style: T.tx(15, FontWeight.w600, T.expense)),
                onTap: () => deleteJarConfirmed(context, ref, jar),
              ),
            ]),
          )),
        ],
        SectionLabel(s.yourData),
        Spotlight(id: 'data', focus: focus, child: Panel(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(children: [
            GuideTarget('set.export', child: moreRow(Icons.ios_share_rounded, s.exportDataSettings, s.exportDataSettingsSub, () => shareFullBackup(ref))),
            moreRow(Icons.settings_backup_restore_rounded, s.restoreDataSettings, s.restoreDataSettingsSub,
                () => Navigator.push(context, appPageRoute(name: 'BackupPage', builder: (_) => const BackupPage()))),
            moreRow(Icons.show_chart_rounded, s.inflTitle, inflationRowSub(s, ref.watch(inflationProvider)),
                () => Navigator.push(context, appPageRoute(name: 'InflationPage', builder: (_) => const InflationPage()))),
          ]),
        )),
        SectionLabel(s.helpSection),
        Spotlight(id: 'help', focus: focus, child: Panel(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(children: [
            moreRow(Icons.school_rounded, TutS.of(context).tutorials, TutS.of(context).tutorialsSub,
                () => Navigator.push(context, appPageRoute(name: 'TutorialsPage', builder: (_) => const TutorialsPage()))),
            GuideTarget('set.debuglog',
                child: moreRow(Icons.bug_report_outlined, s.debugLogTitle,
                    ref.watch(perfProvider.select((p) => p.until != null)) ? s.perfOnShort : s.debugLogRowSub, () => showDebugLogSheet(context, ref))),
            Consumer(builder: (context, ref, _) => switchRow(Icons.cloud_upload_outlined, s.sendErrorsOpt, s.sendErrorsOptSub,
                ref.watch(sendLogsProvider), ref.read(sendLogsProvider.notifier).set)),
          ]),
        )),
      ]),
    );
  }
}
