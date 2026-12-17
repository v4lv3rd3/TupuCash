import 'package:drift/drift.dart' show BooleanExpressionOperators;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/db.dart';
import '../l10n/strings.dart';
import '../state/providers.dart';
import 'account_page.dart';
import 'balance.dart';
import 'fund.dart';
import 'interest_sheet.dart';
import 'theme.dart';
import 'widgets.dart';

/// Cómo se tiene la inversión: fondos sueltos en un bróker (cada uno en su cuenta, con la cuenta de efectivo del bróker
/// aparte) o una cartera (una cuenta con su efectivo y varios fondos).
enum InvestKind { brokerFunds, portfolio }

/// Asistente para dar de alta una inversión sin saber cómo la modela la app: pregunta cómo la tienes en tu banco y crea
/// las cuentas enlazadas (cuenta de efectivo, un fondo por cuenta o una cartera) con lo que ya existe: la búsqueda del
/// fondo por ISIN ([FundSetupPage]), las aportaciones programadas ([ContributionPage]) y la remuneración.
class InvestWizardPage extends ConsumerStatefulWidget {
  const InvestWizardPage({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(appPageRoute<void>(name: 'InvestWizardPage', builder: (_) => const InvestWizardPage()));

  @override
  ConsumerState<InvestWizardPage> createState() => _InvestWizardPageState();
}

class _InvestWizardPageState extends ConsumerState<InvestWizardPage> {
  InvestKind? kind;

  // Fondos en un bróker.
  bool newCash = true;
  String? cashId; // la cuenta de efectivo (elegida o ya creada)
  final cashName = TextEditingController();
  bool remunerated = false;
  bool askedInterest = false;
  final funds = <String>[]; // cuentas de fondo creadas aquí

  // Cartera.
  final portfolioName = TextEditingController();
  String? portfolioId;

  bool busy = false;

  /// La cuenta de efectivo la ha creado el asistente (no se cambia ni se elige otra).
  bool createdCash = false;

  /// Fondos de la cartera (se vuelve a leer al añadir uno).
  List<Position> positions = const [];

  @override
  void dispose() {
    cashName.dispose();
    portfolioName.dispose();
    super.dispose();
  }

  String get _locale => Localizations.localeOf(context).languageCode;

  Jar? get _jar => ref.read(currentJarProvider);

  Account? _account(String? id) =>
      id == null ? null : (ref.read(accountsProvider).value ?? const []).map((b) => b.account).where((a) => a.id == id).firstOrNull;

  Future<Account?> _fresh(String id) {
    final db = ref.read(repositoryProvider).db;
    return (db.select(db.accounts)..where((a) => a.id.equals(id) & a.deletedAt.isNull())).getSingleOrNull();
  }

  /// Una acción cada vez (sin dobles pulsaciones), y el asistente no se queda bloqueado si algo falla.
  Future<void> _once(Future<void> Function() f) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await f();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  /// La cuenta de efectivo del bróker: la elegida o, la primera vez que hace falta, la nueva.
  Future<String?> _ensureCash() async {
    if (cashId != null) return cashId;
    final jar = _jar;
    final name = cashName.text.trim();
    if (jar == null || name.isEmpty || !newCash) return null;
    final id = await ref.read(repositoryProvider).createAccount(
        jarId: jar.id, name: name, group: 'available', currency: jar.baseCurrency, icon: iconForGroup('available'), locale: _locale);
    if (mounted) setState(() => (cashId = id, createdCash = true));
    return id;
  }

  /// Un fondo más: una cuenta de inversión que se sigue por participaciones (buscando el fondo), con la cuenta de
  /// efectivo como asociada. Si se sale sin elegir el fondo, la cuenta no se queda.
  Future<void> _addFund() => _once(() async {
        final s = context.s;
        final jar = _jar;
        if (jar == null) return;
        final cash = await _ensureCash();
        if (cash == null) return;
        final repo = ref.read(repositoryProvider);
        final placeholder = s.wizFundPlaceholder;
        final id = await repo.createAccount(
            jarId: jar.id, name: placeholder, group: 'investment', currency: jar.baseCurrency, icon: iconForGroup('investment'), locale: _locale);
        await ref.read(investmentsProvider).setCashAccount(id, cash);
        final acc = await _fresh(id);
        if (!mounted || acc == null) return;
        await Navigator.of(context).push(appPageRoute<void>(name: 'FundSetupPage', builder: (_) => FundSetupPage(account: acc)));
        final after = await _fresh(id);
        if (after == null) return;
        if (after.assetId == null) {
          // Sin fondo elegido: la cuenta no se queda (solo si sigue vacía; si no, se deja como está).
          if (await repo.accountTxnCount(id) == 0) await repo.deleteAccount(id);
          return;
        }
        // La cuenta se llama como el fondo (si no se le puso otro nombre).
        final info = await ref.read(investmentsProvider).info(id);
        if (after.name == placeholder && info != null && info.asset.name.trim().isNotEmpty) {
          await repo.updateAccount(id, name: info.asset.name.trim());
        }
        funds.add(id);
      });

  Future<void> _createPortfolio() => _once(() async {
        final jar = _jar;
        final name = portfolioName.text.trim();
        if (jar == null || name.isEmpty || portfolioId != null) return;
        final id = await ref.read(repositoryProvider).createAccount(
            jarId: jar.id, name: name, group: 'investment', currency: jar.baseCurrency, icon: iconForGroup('investment'), locale: _locale);
        if (mounted) setState(() => portfolioId = id);
      });

  Future<void> _addPosition() => _once(() async {
        final acc = portfolioId == null ? null : await _fresh(portfolioId!);
        if (acc == null || !mounted) return;
        await Navigator.of(context).push(appPageRoute<void>(name: 'FundSetupPage', builder: (_) => FundSetupPage(account: acc, asPosition: true)));
        final list = await ref.read(investmentsProvider).positionsOf(acc.id);
        if (mounted) setState(() => positions = list);
      });

  Future<void> _contribution(String accountId) => _once(() async {
        final acc = await _fresh(accountId);
        if (acc == null || !mounted) return;
        await Navigator.of(context).push(appPageRoute<void>(name: 'ContributionPage', builder: (_) => ContributionPage(fund: acc)));
      });

  /// Terminar: si la cuenta de efectivo nueva es remunerada, se pide su interés; luego, a la cuenta creada.
  Future<void> _finish() => _once(() async {
        if (kind == InvestKind.brokerFunds && remunerated && createdCash && cashId != null && !askedInterest) {
          askedInterest = true;
          final cash = await _fresh(cashId!);
          if (cash != null && mounted) await showInterestSheet(context, ref, cash, null);
        }
        if (!mounted) return;
        final target = kind == InvestKind.portfolio ? portfolioId : (funds.length == 1 ? funds.first : null);
        final nav = Navigator.of(context);
        nav.pop();
        if (target != null) nav.push(appPageRoute<void>(name: 'AccountPage', builder: (_) => AccountPage(accountId: target)));
      });

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    ref.watch(accountsProvider); // los nombres al día
    ref.watch(schedulesProvider);
    return Scaffold(
      appBar: AppBar(title: Text(s.wizTitle, style: T.tx(20, FontWeight.w800, T.text)), backgroundColor: T.bg),
      body: MaxWidth(
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
          Text(s.wizQuestion, style: T.tx(18, FontWeight.w800, T.text)),
          const SizedBox(height: 12),
          _choice(InvestKind.brokerFunds, Icons.account_balance_rounded, s.wizBrokerTitle, s.wizBrokerSub, recommended: true),
          const SizedBox(height: 10),
          _choice(InvestKind.portfolio, Icons.pie_chart_rounded, s.wizPortfolioTitle, s.wizPortfolioSub),
          const SizedBox(height: 18),
          if (kind == InvestKind.brokerFunds) ..._broker(context),
          if (kind == InvestKind.portfolio) ..._portfolio(context),
        ]),
      ),
    );
  }

  /// Una de las dos maneras: no se puede cambiar una vez creado algo (se haría a medias).
  Widget _choice(InvestKind k, IconData icon, String title, String sub, {bool recommended = false}) {
    final a = context.accent;
    final on = kind == k;
    final locked = kind != null && kind != k && (createdCash || funds.isNotEmpty || portfolioId != null);
    return Material(
      color: on ? a.container : T.surf1,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: locked ? null : () => setState(() => kind = k),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), border: Border.all(color: on ? a.color : T.outline)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, color: on ? a.color : T.textDim, size: 26),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: T.tx(15, FontWeight.w800, locked ? T.textFaint : T.text)),
                if (recommended) ...[
                  const SizedBox(height: 4),
                  Text(context.s.wizRecommended, style: T.tx(12, FontWeight.w700, a.color)),
                ],
                const SizedBox(height: 4),
                Text(sub, style: T.tx(13, FontWeight.w500, T.textDim).copyWith(height: 1.4)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _step(int n, String title) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 8),
        child: Text('$n · $title', style: T.tx(15, FontWeight.w800, T.text)),
      );

  Widget _hint(String text) => Panel(
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.info_outline_rounded, color: context.accent.color, size: 20),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: T.tx(13, FontWeight.w500, T.textDim).copyWith(height: 1.45))),
        ]),
      );

  List<Widget> _broker(BuildContext context) {
    final s = context.s;
    final cash = _account(cashId);
    final cashReady = cashId != null || (newCash && cashName.text.trim().isNotEmpty);
    return [
      _hint(s.wizBrokerHint),
      _step(1, s.wizCashStep),
      if (!createdCash && funds.isEmpty) ...[
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: [ButtonSegment(value: true, label: Text(s.wizCashNew)), ButtonSegment(value: false, label: Text(s.wizCashExisting))],
          selected: {newCash},
          onSelectionChanged: (v) => setState(() {
            newCash = v.first;
            cashId = null; // al cambiar, se vuelve a elegir
          }),
        ),
        const SizedBox(height: 12),
      ],
      if (cashId != null && cash != null && createdCash)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.check_circle_rounded, color: context.accent.color),
          title: Text(cash.name, style: T.tx(15, FontWeight.w700, T.text)),
          subtitle: Text(s.wizCashReady, style: T.tx(12, FontWeight.w500, T.textDim)),
        )
      else if (newCash) ...[
        TextField(
          controller: cashName,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(labelText: s.wizCashName, hintText: 'MyInvestor'),
          onChanged: (_) => setState(() {}),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(s.wizRemunerated, style: T.tx(14, FontWeight.w600, T.text)),
          subtitle: Text(s.wizRemuneratedSub, style: T.tx(12, FontWeight.w500, T.textDim)),
          value: remunerated,
          onChanged: (v) => setState(() => remunerated = v),
        ),
      ] else
        AccountPickerField(
          label: s.cashAccount,
          value: cashId,
          // Con fondos ya enlazados no se cambia (quedarían con otra cuenta asociada).
          include: (x) => x.currency == (_jar?.baseCurrency ?? x.currency) && !const ['investment', 'crypto', 'asset'].contains(x.group),
          onChanged: (id) {
            if (funds.isEmpty) setState(() => cashId = id);
          },
        ),
      _step(2, s.wizFundsStep),
      for (final id in funds)
        if (_account(id) case final f?)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.show_chart_rounded, color: context.accent.color),
            title: Text(f.name, style: T.tx(14, FontWeight.w700, T.text)),
            subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_contributionLabel(f.id), style: T.tx(12, FontWeight.w500, T.textDim)),
              TextButton.icon(
                style: TextButton.styleFrom(padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
                onPressed: () => _contribution(f.id),
                icon: const Icon(Icons.event_repeat_rounded, size: 18),
                label: Text(s.addContribution),
              ),
            ]),
          ),
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          onPressed: cashReady && !busy ? _addFund : null,
          icon: const Icon(Icons.add_rounded, size: 18),
          label: Text(funds.isEmpty ? s.wizAddFund : s.wizAddAnotherFund),
        ),
      ),
      if (!cashReady)
        Padding(padding: const EdgeInsets.only(top: 6), child: Text(s.wizCashFirst, style: T.tx(12, FontWeight.w500, T.textDim))),
      if (funds.isNotEmpty) ...[
        _step(3, s.wizDoneStep),
        Text(s.wizBrokerDone, style: T.tx(13, FontWeight.w500, T.textDim).copyWith(height: 1.45)),
        const SizedBox(height: 14),
        SizedBox(height: 52, child: FilledButton(onPressed: busy ? null : _finish, child: Text(s.wizFinish, style: T.tx(15, FontWeight.w800)))),
      ],
    ];
  }

  String _contributionLabel(String accountId) {
    final s = context.s;
    final has = (ref.read(schedulesProvider).value ?? const <Schedule>[]).any((x) => x.deletedAt == null && x.toAccountId == accountId);
    return has ? s.wizHasMonthly : s.wizNoMonthly;
  }

  List<Widget> _portfolio(BuildContext context) {
    final s = context.s;
    final p = _account(portfolioId);
    return [
      _hint(s.wizPortfolioHint),
      _step(1, s.wizPortfolioName),
      if (p == null) ...[
        TextField(
          controller: portfolioName,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(labelText: s.accountName, hintText: 'Indexa Capital'),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.tonal(
            onPressed: portfolioName.text.trim().isEmpty || busy ? null : _createPortfolio,
            child: Text(s.wizCreatePortfolio),
          ),
        ),
      ] else ...[
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.check_circle_rounded, color: context.accent.color),
          title: Text(p.name, style: T.tx(15, FontWeight.w700, T.text)),
        ),
        _step(2, s.wizPositionsStep),
        for (final x in positions)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.show_chart_rounded, color: context.accent.color),
            title: Text(ref.watch(assetsProvider).value?[x.assetId]?.name ?? '', style: T.tx(14, FontWeight.w700, T.text)),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(onPressed: busy ? null : _addPosition, icon: const Icon(Icons.add_rounded, size: 18), label: Text(s.wizAddFund)),
        ),
        _step(3, s.wizMoneyStep),
        Text(s.wizPortfolioMoney, style: T.tx(13, FontWeight.w500, T.textDim).copyWith(height: 1.45)),
        const SizedBox(height: 8),
        Text(_contributionLabel(p.id), style: T.tx(12, FontWeight.w600, T.textDim)),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            style: TextButton.styleFrom(padding: EdgeInsets.zero),
            onPressed: () => _contribution(p.id),
            icon: const Icon(Icons.event_repeat_rounded, size: 18),
            label: Text(s.addContribution),
          ),
        ),
        const SizedBox(height: 14),
        // Sin fondos, la cartera quedaría vacía: primero al menos uno.
        SizedBox(
            height: 52,
            child: FilledButton(onPressed: busy || positions.isEmpty ? null : _finish, child: Text(s.wizFinish, style: T.tx(15, FontWeight.w800)))),
      ],
    ];
  }
}
