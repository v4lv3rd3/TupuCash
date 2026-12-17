import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/calc.dart';
import '../core/money.dart';
import '../core/ids.dart';
import '../data/db.dart';
import '../data/reports.dart';
import '../data/repository.dart';
import '../l10n/strings.dart';
import '../state/providers.dart';
import 'balance.dart' show pickSection;
import 'categories.dart' show IconPickerPage;
import 'charts.dart';
import '../data/txn_extras.dart';
import '../data/debts.dart';
import 'fund.dart';
import 'loan_page.dart';
import 'txn_pages.dart';
import 'accrual.dart';
import 'interest_sheet.dart';
import 'invest_wizard.dart';
import 'theme.dart';
import 'txn_actions.dart';
import 'widgets.dart';
import 'guide.dart';

const accountGroups = ['available', 'investment', 'crypto', 'asset', 'credit_card', 'liability'];

String iconForGroup(String g) =>
    switch (g) { 'investment' => 'chart', 'crypto' => 'coin', 'asset' => 'home', 'credit_card' => 'card', 'liability' => 'receipt', _ => 'bank' };

/// Ficha de cuenta: saldo, datos editables (nombre, descripción, tipo, sección, ocultar) y movimientos.
class AccountPage extends ConsumerWidget {
  final String accountId;
  const AccountPage({super.key, required this.accountId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final simple = ref.watch(settingsProvider.select((x) => x.simple));
    final locale = Localizations.localeOf(context).languageCode;
    final accounts = ref.watch(accountsProvider).value ?? const <AccountBalance>[];
    final b = accounts.where((x) => x.account.id == accountId).firstOrNull;
    final jar = ref.watch(currentJarProvider);
    final rates = ref.watch(ratesProvider);
    final txns = ref.watch(accountTxnsProvider(accountId)).value ?? const <TxnView>[];
    if (b == null || jar == null) return const Scaffold(body: SizedBox.shrink());
    final ac = b.account;
    final repo = ref.read(repositoryProvider);


    return Scaffold(
      appBar: AppBar(
        title: Text(ac.name, style: T.tx(20, FontWeight.w800, T.text)),
        backgroundColor: T.bg,
        actions: [
          // Todo lo configurable de la cuenta, fuera de la ficha: así se llega antes a los movimientos.
          GuideTarget('acc.settings', child: IconButton(
            tooltip: s.accountSettings,
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.push(context, appPageRoute(name: 'AccountSettingsPage', builder: (_) => AccountSettingsPage(accountId: accountId))),
          )),
        ],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
        Panel(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.currentBalance, style: T.tx(13, FontWeight.w500, T.textDim)),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(Money.format(b.balanceMinor, ac.currency, locale: locale), style: T.tx(32, FontWeight.w800, T.text)),
            ),
            if (ac.currency != jar.baseCurrency)
              Text('≈ ${Money.format(baseBalance(b, jar.baseCurrency, rates), jar.baseCurrency, locale: locale)}',
                  style: T.tx(13, FontWeight.w600, T.textDim)),
            const SizedBox(height: 12),
            if (ac.reconcileEnabled)
              StreamBuilder<int>(
                stream: repo.watchClearedBalance(ac.id),
                builder: (ctx, snap) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    '${s.clearedBalance} ${Money.format(snap.data ?? 0, ac.currency, locale: locale)} · '
                    '${s.unclearedLabel} ${Money.format(b.balanceMinor - (snap.data ?? 0), ac.currency, locale: locale, signed: true)}',
                    style: T.tx(13, FontWeight.w600, T.textDim),
                  ),
                ),
              ),
            Wrap(spacing: 8, runSpacing: 8, children: [
              OutlinedButton.icon(
                onPressed: () => showAdjustSheet(context, ref, b),
                icon: const Icon(Icons.tune_rounded, size: 18),
                label: Text(s.adjustBalance, style: T.tx(14, FontWeight.w700)),
              ),
              if (ac.reconcileEnabled)
                OutlinedButton.icon(
                  onPressed: () => Navigator.push(context, appPageRoute(name: 'ReconcilePage', builder: (_) => ReconcilePage(account: ac))),
                  icon: const Icon(Icons.fact_check_rounded, size: 18),
                  label: Text(s.reconcile, style: T.tx(14, FontWeight.w700)),
                ),
            ]),
          ]),
        ),
        // Cuenta remunerada: lo que lleva acumulado para el próximo abono (neto; al tocar, el desglose).
        if (!simple) AccrualCard(accountId: ac.id),
        // Fondo único: participaciones, precio, aportado y ganancia.
        if (ac.assetId != null) ...[
          const SizedBox(height: 12),
          FundPanel(account: ac, refreshKey: b.balanceMinor),
        ],
        // Cartera: varias posiciones.
        if (ac.assetId == null && isInvestLike(ac))
          FutureBuilder<List<Position>>(
            key: ValueKey('pos-${b.balanceMinor}'),
            future: ref.read(investmentsProvider).positionsOf(ac.id),
            builder: (ctx, snap) => (snap.data ?? const []).isEmpty
                ? const SizedBox.shrink()
                : Padding(padding: const EdgeInsets.only(top: 12), child: PortfolioPanel(account: ac, refreshKey: b.balanceMinor)),
          ),
        // Inversión, cripto, activos, tarjetas y pasivos: cómo ha ido cambiando el valor.
        if (ac.group != 'available') ...[
          const SizedBox(height: 12),
          AccountChart(account: ac, refreshKey: b.balanceMinor),
        ],
        // Aportaciones programadas (siga o no un fondo por participaciones).
        if (isInvestLike(ac) && !simple) ...[
          const SizedBox(height: 12),
          ContributionsPanel(account: ac),
        ],
        SectionLabel(s.accountMovements),
        if (txns.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Center(child: Text(s.noAccountMovements, style: T.tx(14, FontWeight.w500, T.textDim))),
          )
        else
          // Agrupados por día, con su fecha («Hoy», «Ayer», «Lun 7 dic»…), como en el calendario.
          for (final day in _byDay(txns.take(150))) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 12, 8, 6),
              child: Text(s.dayLabel(parseDateKey(day.first.txn.date), DateTime.now(), withMonth: true),
                  style: T.tx(13, FontWeight.w700, T.textDim)),
            ),
            Panel(
              padding: const EdgeInsets.symmetric(vertical: 4),
              radius: 24,
              child: Column(children: [for (final v in day) SwipeableTxnTile(v)]),
            ),
          ],
      ]),
    );
  }
}

/// Eliminar una cuenta con doble confirmación; si se borra, cierra la ficha.
/// Ajustes de una cuenta (desde el engranaje de su ficha): nombre, descripción, icono, tipo, sección, ocultar,
/// conciliar, remuneración, seguir participaciones… y borrarla.
class AccountSettingsPage extends ConsumerWidget {
  final String accountId;
  const AccountSettingsPage({super.key, required this.accountId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final simple = ref.watch(settingsProvider.select((x) => x.simple));
    final accounts = ref.watch(accountsProvider).value ?? const <AccountBalance>[];
    final b = accounts.where((x) => x.account.id == accountId).firstOrNull;
    final jar = ref.watch(currentJarProvider);
    final sections = ref.watch(sectionsProvider).value ?? const [];
    final rule = ref.watch(interestRuleProvider(accountId)).value;
    final pool = rule == null ? ref.watch(poolingRuleProvider(accountId)).value : null;
    if (b == null || jar == null) return const Scaffold(body: SizedBox.shrink());
    final ac = b.account;
    final repo = ref.read(repositoryProvider);
    final sectionName = sections.where((x) => x.id == ac.sectionId).firstOrNull?.name;

    Widget field(IconData icon, String label, String value, VoidCallback onTap) => ListTile(
          minTileHeight: 56,
          leading: Icon(icon, color: T.textDim),
          title: Text(label, style: T.tx(13, FontWeight.w500, T.textDim)),
          subtitle: Text(value.isEmpty ? '—' : value, style: T.tx(15, FontWeight.w600, T.text)),
          trailing: Icon(Icons.chevron_right_rounded, color: T.textFaint),
          onTap: onTap,
        );

    return Scaffold(
      appBar: AppBar(title: Text(s.accountSettings, style: T.tx(20, FontWeight.w800, T.text)), backgroundColor: T.bg),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
        Panel(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(children: [
            field(Icons.edit_rounded, s.accountName, ac.name, () async {
              final v = await askText(context, title: s.accountName, initial: ac.name);
              if (v != null && v.isNotEmpty) await repo.updateAccount(ac.id, name: v);
            }),
            field(Icons.notes_rounded, s.description, ac.description, () async {
              final v = await askText(context, title: s.description, initial: ac.description);
              if (v != null) await repo.updateAccount(ac.id, description: v);
            }),
            ListTile(
              minTileHeight: 56,
              // Ocupa lo mismo que los iconos de las demás filas, para que el texto quede alineado.
              leading: SizedBox(
                width: 24,
                height: 24,
                child: OverflowBox(maxWidth: 34, maxHeight: 34, child: TonalIcon(ac.icon, context.accent.color, size: 34, radius: 10)),
              ),
              title: Text(s.icon, style: T.tx(13, FontWeight.w500, T.textDim)),
              subtitle: Text(s.chooseIcon, style: T.tx(15, FontWeight.w600, T.text)),
              trailing: Icon(Icons.chevron_right_rounded, color: T.textFaint),
              onTap: () async {
                final key = await IconPickerPage.pick(context, current: ac.icon, color: context.accent.color);
                if (key != null) await repo.updateAccount(ac.id, icon: key);
              },
            ),
            field(Icons.category_rounded, s.accountType, s.groupLabel(ac.group), () async {
              final g = await showOptionsSheet<String>(context, title: s.accountType, options: [
                for (final g in accountGroups) (label: s.groupLabel(g), sub: null, trailing: null, value: g, selected: g == ac.group),
              ]);
              if (g != null && g != ac.group) {
                // El icono sigue al tipo si no se había personalizado.
                final keepIcon = ac.icon != iconForGroup(ac.group);
                await repo.updateAccount(ac.id, group: g, icon: keepIcon ? null : iconForGroup(g));
              }
            }),
            field(Icons.view_agenda_rounded, s.section, sectionName ?? s.sectionByType, () => pickSection(context, ref, ac)),
            SwitchListTile(
              secondary: Icon(Icons.visibility_off_rounded, color: T.textDim),
              title: Text(s.hiddenAccount, style: T.tx(15, FontWeight.w600, T.text)),
              value: ac.hidden,
              onChanged: (v) => repo.updateAccount(ac.id, hidden: v),
            ),
            if (!simple && ac.group == 'liability' && !Debts.isDebt(ac))
              ListTile(
                minTileHeight: 56,
                leading: Icon(Icons.request_page_rounded, color: T.textDim),
                title: Text(s.loanTitle, style: T.tx(15, FontWeight.w600, T.text)),
                subtitle: Text(s.loanTileSub, style: T.tx(12, FontWeight.w500, T.textDim)),
                trailing: Icon(Icons.chevron_right_rounded, color: T.textFaint),
                onTap: () => Navigator.push(context, appPageRoute(name: 'LoanPage', builder: (_) => LoanPage(account: ac))),
              ),
            if (!simple)
              GuideTarget('acc.reconcile', child: SwitchListTile(
              secondary: Icon(Icons.fact_check_rounded, color: T.textDim),
              title: Text(s.reconcileAccount, style: T.tx(15, FontWeight.w600, T.text)),
              subtitle: Text(s.reconcileAccountSub, style: T.tx(12, FontWeight.w500, T.textDim)),
              value: ac.reconcileEnabled,
              onChanged: (v) => repo.setReconcile(ac.id, v),
            )),
            if (!simple)
              // Tocar la fila abre la remuneración (para cambiarla); el interruptor la activa o la quita. Si la cuenta
              // cobra a través de otra (remuneración compartida), se abre la de esa y quitarla la saca del grupo.
              ListTile(
                minTileHeight: 56,
                leading: Icon(Icons.savings_rounded, color: T.textDim),
                title: Text(s.remunerated, style: T.tx(15, FontWeight.w600, T.text)),
                subtitle: Text(
                    rule != null
                        ? interestSummary(s, rule, next: ref.watch(nextInterestRuleProvider(rule.accountId)).value)
                        : pool != null
                            ? s.remuneratedVia(pool.recipient.name)
                            : s.remuneratedOff,
                    style: T.tx(12, FontWeight.w600, rule == null && pool == null ? T.textDim : context.accent.color)),
                onTap: () => pool != null
                    ? showInterestSheet(context, ref, pool.recipient, pool.rule)
                    : showInterestSheet(context, ref, ac, rule),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  // Cambiar los datos sin quitarla (también tocando la fila).
                  if (rule != null || pool != null)
                    IconButton(
                      tooltip: s.editRemuneration,
                      icon: const Icon(Icons.edit_rounded, size: 20),
                      onPressed: () => pool != null
                          ? showInterestSheet(context, ref, pool.recipient, pool.rule)
                          : showInterestSheet(context, ref, ac, rule),
                    ),
                  Switch(
                    value: rule != null || pool != null,
                    onChanged: (v) => v
                        ? showInterestSheet(context, ref, ac, null)
                        : pool != null
                            ? repo.unpool(ac.id)
                            : repo.removeInterestRule(ac.id),
                  ),
                ]),
              ),
            if (isInvestLike(ac) && !simple)
              ListTile(
                minTileHeight: 56,
                leading: Icon(ac.assetId == null ? Icons.stacked_line_chart_rounded : Icons.link_off_rounded, color: T.textDim),
                title: Text(ac.assetId == null ? s.trackUnits : s.stopTracking, style: T.tx(15, FontWeight.w600, T.text)),
                subtitle: ac.assetId == null ? Text(s.trackUnitsSub, style: T.tx(12, FontWeight.w500, T.textDim)) : null,
                trailing: Icon(Icons.chevron_right_rounded, color: T.textFaint),
                onTap: () async {
                  if (ac.assetId == null) {
                    // Sin fondo único: elegir entre uno solo o una cartera con varias posiciones.
                    final mode = await showOptionsSheet<bool>(context, title: s.trackUnits, options: [
                      (label: s.singleFund, sub: s.singleFundSub, trailing: null, value: false, selected: false),
                      (label: s.addPosition, sub: s.portfolioSub, trailing: null, value: true, selected: false),
                    ]);
                    if (mode == null || !context.mounted) return;
                    await Navigator.push(context, appPageRoute(name: 'FundSetupPage', builder: (_) => FundSetupPage(account: ac, asPosition: mode)));
                  } else {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        backgroundColor: T.surf2,
                        title: Text(s.stopTrackingQ, style: T.tx(18, FontWeight.w800, T.text)),
                        content: Text(s.stopTrackingBody, style: T.tx(14, FontWeight.w500, T.textDim)),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.cancel)),
                          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(s.stopTrackingOk)),
                        ],
                      ),
                    );
                    if (ok == true) await ref.read(investmentsProvider).removeFund(ac.id);
                  }
                },
              ),
          ]),
        ),
        const SizedBox(height: 20),
        Center(
          child: TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: T.expense),
            onPressed: () => deleteAccountConfirmed(context, ref, ac.id, ac.name, pops: 2),
            icon: const Icon(Icons.delete_outline_rounded),
            label: Text(s.deleteAccount, style: T.tx(15, FontWeight.w700)),
          ),
        ),
      ]),
    );
  }
}

/// [pops]: pantallas que se cierran después (desde los ajustes de la cuenta, también su ficha).
Future<void> deleteAccountConfirmed(BuildContext context, WidgetRef ref, String accountId, String name, {int pops = 1}) async {
  final s = context.s;
  final repo = ref.read(repositoryProvider);
  final n = await repo.accountTxnCount(accountId);
  if (!context.mounted) return;
  final ok = await confirmTwice(context,
      title: s.deleteAccountQ1(name),
      body: s.deleteAccountBody(n),
      confirm: s.delete,
      body2: s.cantUndo,
      confirm2: s.yesDelete);
  if (!ok || !context.mounted) return;
  await repo.deleteAccount(accountId);
  if (!context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  final nav = Navigator.of(context);
  for (var i = 0; i < pops; i++) {
    nav.maybePop();
  }
  messenger.showSnackBar(notice(s.accountDeleted, kind: NoticeKind.success));
}

/// Ajustar saldo: el usuario escribe el saldo real y se crea el ajuste.
Future<void> showAdjustSheet(BuildContext context, WidgetRef ref, AccountBalance b) async {
  final s = context.s;
  final locale = Localizations.localeOf(context).languageCode;
  final ctrl = TextEditingController();
  final result = await showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(ctx).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(b.account.name, style: T.tx(18, FontWeight.w800, T.text)),
        const SizedBox(height: 4),
        Text('${s.currentBalance}: ${Money.format(b.balanceMinor, b.account.currency, locale: locale)}',
            style: T.tx(13, FontWeight.w500, T.textDim)),
        const SizedBox(height: 16),
        TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
          style: T.tx(20, FontWeight.w700, T.text),
          decoration: InputDecoration(labelText: s.realBalance, suffixText: Currencies.symbolOf(b.account.currency)),
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          height: 52,
          child: FilledButton(
            onPressed: () {
              final v = parseSigned(ctrl.text);
              if (v != null) Navigator.pop(ctx, v);
            },
            child: Text(s.adjustBalance, style: T.tx(15, FontWeight.w800)),
          ),
        ),
      ]),
    ),
  );
  if (result == null) return;
  await ref.read(repositoryProvider).adjustBalance(
        jarId: b.account.jarId,
        accountId: b.account.id,
        targetMinor: result,
        currentMinor: b.balanceMinor,
        currency: b.account.currency,
      );
}

int? parseSigned(String text) {
  final t = text.trim().replaceAll('.', '').replaceAll(' ', '');
  if (t.isEmpty) return null;
  final neg = t.startsWith('-');
  var e = const AmountExpression();
  for (final ch in t.replaceFirst('-', '').split('')) {
    if (RegExp(r'[0-9,]').hasMatch(ch)) e = e.press(ch);
  }
  return neg ? -e.cents : e.cents;
}

Future<void> showNewAccountSheet(BuildContext context, WidgetRef ref) async {
  final s = context.s;
  final locale = Localizations.localeOf(context).languageCode;
  final name = TextEditingController();
  final desc = TextEditingController();
  final opening = TextEditingController();
  var group = 'available';
  var wizard = false;
  final jar = ref.read(currentJarProvider);
  if (jar == null) return;
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(ctx).bottom),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.newAccount, style: T.tx(18, FontWeight.w800, T.text)),
            const SizedBox(height: 16),
            TextField(
              controller: name,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(labelText: s.accountName),
            ),
            const SizedBox(height: 12),
            Text(s.accountType, style: T.tx(13, FontWeight.w600, T.textDim)),
            const SizedBox(height: 8),
            GuideTarget('newacc.type', child: Wrap(spacing: 8, runSpacing: 8, children: [
              for (final g in accountGroups)
                ChoiceChip(label: Text(s.groupLabel(g)), selected: group == g, onSelected: (_) => setState(() => group = g)),
            ])),
            // Inversión: el asistente crea las cuentas enlazadas (efectivo del bróker y fondos, o una cartera).
            if (group == 'investment') ...[
              const SizedBox(height: 12),
              Material(
                color: context.accent.container,
                borderRadius: BorderRadius.circular(16),
                child: ListTile(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  leading: Icon(Icons.auto_awesome_rounded, color: context.accent.color),
                  title: Text(s.wizOpen, style: T.tx(14, FontWeight.w700, T.text)),
                  subtitle: Text(s.wizOpenSub, style: T.tx(12, FontWeight.w500, T.textDim)),
                  trailing: Icon(Icons.chevron_right_rounded, color: T.textDim),
                  onTap: () {
                    wizard = true;
                    Navigator.pop(ctx, false);
                  },
                ),
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: desc,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(labelText: s.description),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: opening,
              keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
              decoration: InputDecoration(labelText: s.openingBalance, suffixText: Currencies.symbolOf(jar.baseCurrency)),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              height: 52,
              child: FilledButton(
                onPressed: () => name.text.trim().isEmpty ? null : Navigator.pop(ctx, true),
                child: Text(s.save, style: T.tx(15, FontWeight.w800)),
              ),
            ),
          ]),
        ),
      ),
    ),
  );
  if (wizard && context.mounted) return InvestWizardPage.open(context);
  if (ok != true) return;
  final repo = ref.read(repositoryProvider);
  final id = await repo.createAccount(
    jarId: jar.id,
    name: name.text.trim(),
    group: group,
    currency: jar.baseCurrency,
    icon: iconForGroup(group),
    openingMinor: parseSigned(opening.text) ?? 0,
    locale: locale,
  );
  if (desc.text.trim().isNotEmpty) await repo.updateAccount(id, description: desc.text.trim());
}



/// Evolución del saldo de una cuenta (en la moneda de la hucha), con rango 6 meses · 1 año · todo.
class AccountChart extends ConsumerStatefulWidget {
  final Account account;
  final int refreshKey; // cambia con el saldo: se vuelve a calcular
  const AccountChart({super.key, required this.account, required this.refreshKey});

  @override
  ConsumerState<AccountChart> createState() => _AccountChartState();
}

class _AccountChartState extends ConsumerState<AccountChart> {
  /// Meses hacia atrás; 0 = todo.
  int range = 12;
  static const ranges = [1, 3, 6, 12, 18, 24, 0];

  /// Lo aportado (o retirado) en el periodo de la gráfica, en unidades de moneda.
  double flows = 0;

  Future<(Period, List<double>)> _load() async {
    final repo = ref.read(repositoryProvider);
    final jarId = widget.account.jarId;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    var from = DateTime(now.year, now.month - range, now.day);
    if (range == 0) {
      final first = await repo.firstTxnDate(jarId);
      from = first == null ? DateTime(now.year - 1, now.month, now.day) : parseDateKey(first);
    }
    final p = Period(from, today);
    final series = await ReportsRepo(repo).balanceSeries(jarId, p, [widget.account], points: 60);
    flows = await repo.netFlowsMinor(widget.account.id, dateKey(from), dateKey(today)) / 100;
    return (p, [for (final (_, m) in series) (m[widget.account.id] ?? 0) / 100]);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final a = context.accent;
    String compact(double v) => axisLabel(v, Localizations.localeOf(context).languageCode);

    return Panel(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(s.evolution, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tx(15, FontWeight.w700, T.text))),
          // Un solo botón con el periodo elegido; los plazos, en un menú.
          PopupMenuButton<int>(
            tooltip: s.chartRange,
            initialValue: range,
            color: T.surf2,
            position: PopupMenuPosition.under,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            onSelected: (v) => setState(() => range = v),
            itemBuilder: (_) => [
              for (final r in ranges)
                PopupMenuItem(
                  value: r,
                  child: Row(children: [
                    SizedBox(width: 26, child: r == range ? Icon(Icons.check_rounded, size: 18, color: a.color) : null),
                    Text(r == 0 ? s.rAll : s.rMonths(r), style: T.tx(14, r == range ? FontWeight.w700 : FontWeight.w500, r == range ? a.color : T.text)),
                  ]),
                ),
            ],
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 7, 8, 7),
              decoration: BoxDecoration(color: a.container, borderRadius: BorderRadius.circular(999)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.tune_rounded, size: 16, color: a.light),
                const SizedBox(width: 6),
                Text(range == 0 ? s.rAll : s.rMonths(range), style: T.tx(13, FontWeight.w700, a.light)),
                Icon(Icons.expand_more_rounded, size: 18, color: a.light),
              ]),
            ),
          ),
        ]),
        const SizedBox(height: 12),
        FutureBuilder<(Period, List<double>)>(
          key: ValueKey('$range-${widget.refreshKey}'),
          future: _load(),
          builder: (ctx, snap) {
            final d = snap.data;
            if (d == null || d.$2.length < 2) return const SizedBox(height: 180);
            final (p, values) = d;
            final first = values.first, last = values.last;
            final diff = last - first;
            final locale = Localizations.localeOf(context).languageCode;
            final cur = widget.account.currency;
            String money(double v, {bool signed = true}) =>
                '${signed ? (v >= 0 ? '+' : '−') : ''}${Money.format((v.abs() * 100).round(), cur, locale: locale)}';
            String pct(double v) => '${v >= 0 ? '+' : '−'}${(v.abs() * 100).toStringAsFixed(1).replaceAll('.', locale == 'en' ? '.' : ',')} %';
            // Rentabilidad: la variación sin lo aportado. El % sobre lo que había al principio más la mitad de lo aportado
            // (método de Dietz: las aportaciones de un periodo están, de media, la mitad del tiempo).
            final gain = diff - flows;
            final base = first + flows / 2;
            final withFlows = flows.abs() >= 0.01;
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              LineChart(
                series: [Series(widget.account.name, a.color, values)],
                area: true,
                height: 180,
                startLabel: '${s.shortDate(p.from)} ${p.from.year}',
                endLabel: '${s.shortDate(p.to)} ${p.to.year}',
                yLabel: compact,
              ),
              const SizedBox(height: 8),
              if (!withFlows)
                Text('${money(diff)}${first.abs() > 0.009 ? ' (${pct(diff / first.abs())})' : ''}',
                    style: T.tx(13, FontWeight.w700, diff >= 0 ? T.income : T.expense))
              else ...[
                Text('${s.performance}: ${money(gain)}${base.abs() > 0.009 ? ' (${pct(gain / base.abs())})' : ''}',
                    style: T.tx(13, FontWeight.w700, gain >= 0 ? T.income : T.expense)),
                const SizedBox(height: 2),
                Text(s.balanceChangeWithFlows(money(diff), money(flows, signed: false), flows >= 0),
                    style: T.tx(12, FontWeight.w500, T.textDim)),
              ],
            ]);
          },
        ),
      ]),
    );
  }
}

/// Movimientos agrupados por fecha, en el mismo orden en que llegan.
List<List<TxnView>> _byDay(Iterable<TxnView> txns) {
  final out = <List<TxnView>>[];
  for (final v in txns) {
    if (out.isEmpty || out.last.first.txn.date != v.txn.date) {
      out.add([v]);
    } else {
      out.last.add(v);
    }
  }
  return out;
}
