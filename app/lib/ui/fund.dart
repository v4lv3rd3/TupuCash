import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/business_days.dart';
import '../core/ids.dart';
import '../core/money.dart';
import '../data/db.dart';
import '../data/investments.dart';
import '../data/price_source.dart';
import '../data/repository.dart' show Repository;
import '../l10n/strings.dart';
import '../state/providers.dart';
import 'balance.dart';
import 'holidays_page.dart';
import 'theme.dart';
import 'widgets.dart';

/// Cuentas que pueden recibir aportaciones o seguirse por participaciones (inversión, cripto y activos; no las deudas).
bool isInvestLike(Account a) => const ['investment', 'crypto', 'asset'].contains(a.group) && a.subtype != 'receivable' && a.subtype != 'payable';

/// Número escrito por el usuario: con coma, la coma es el decimal («123,456789», «1.234,5»); sin coma, el punto.
double? parseUserNumber(String raw) {
  var t = raw.trim().replaceAll(' ', '');
  if (t.isEmpty) return null;
  t = t.contains(',') ? t.replaceAll('.', '').replaceAll(',', '.') : t;
  return double.tryParse(t);
}

String formatUnits(double v, String locale) {
  var t = v.toStringAsFixed(6).replaceFirst(RegExp(r'0+$'), '');
  if (t.endsWith('.')) t = t.substring(0, t.length - 1);
  return locale == 'en' ? t : t.replaceAll('.', ',');
}

/// Precio por participación: «47.404,12 €», «16,8757 €», «0,921800 €» (miles con punto; no se parte de línea).
String formatPrice(double v, String currency, String locale) {
  final es = locale != 'en';
  final parts = v.toStringAsFixed(v >= 1000 ? 2 : (v >= 1 ? 4 : 6)).split('.');
  final whole = parts[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => es ? '.' : ',');
  final dec = parts.length > 1 ? '${es ? ',' : '.'}${parts[1]}' : '';
  return '$whole$dec\u00A0${Currencies.symbolOf(currency)}';
}

/// Bloque de la ficha de una cuenta de fondo único: participaciones, precio, aportado y ganancia,
/// actualizar precio, poner precio a mano y aportaciones programadas.
class FundPanel extends ConsumerStatefulWidget {
  final Account account;
  final int refreshKey;
  const FundPanel({super.key, required this.account, required this.refreshKey});

  @override
  ConsumerState<FundPanel> createState() => _FundPanelState();
}

class _FundPanelState extends ConsumerState<FundPanel> {
  bool busy = false;

  @override
  void initState() {
    super.initState();
    // Al abrir la ficha: completa unidades y, si toca (más de 12 h), descarga precios.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(investmentsProvider).refresh(widget.account).catchError((Object _) => true);
    });
  }

  Future<void> _update() async {
    final s = context.s;
    setState(() => busy = true);
    final ok = await ref.read(investmentsProvider).refresh(widget.account, force: true).catchError((Object _) => false);
    if (!mounted) return;
    setState(() => busy = false);
    if (!ok) ScaffoldMessenger.of(context).showSnackBar(notice(s.priceFetchFailed, kind: NoticeKind.error));
  }

  Future<void> _manual(FundInfo i) async {
    final s = context.s;
    final locale = Localizations.localeOf(context).languageCode;
    final v = await askText(context, title: s.setPrice(i.asset.name), hint: s.pricePerUnit,
        initial: i.price == null ? '' : formatUnits(i.price!, locale));
    final p = v == null ? null : parseUserNumber(v);
    if (p == null || p <= 0) return;
    await ref.read(investmentsProvider).setManualPrice(widget.account.id, p);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final locale = Localizations.localeOf(context).languageCode;
    final cur = widget.account.currency;
    return FutureBuilder<FundInfo?>(
      key: ValueKey('fund-${widget.refreshKey}-$busy'),
      future: ref.read(investmentsProvider).info(widget.account.id),
      builder: (ctx, snap) {
        final i = snap.data;
        if (i == null) return const SizedBox(height: 120);
        final gain = i.gainMinor;
        final days = i.priceDate == null ? null : DateTime.now().difference(parseDateKey(i.priceDate!)).inDays;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Panel(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(i.asset.name, style: T.tx(15, FontWeight.w700, T.text)),
              if (i.asset.isin.isNotEmpty) Text(i.asset.isin, style: T.tx(12, FontWeight.w500, T.textDim)),
              const SizedBox(height: 10),
              Text(
                i.price == null
                    ? s.unitsNoPrice(formatUnits(i.units, locale))
                    : s.unitsTimesPrice(formatUnits(i.units, locale), formatPrice(i.price!, cur, locale)),
                style: T.tx(15, FontWeight.w600, T.text),
              ),
              if (i.asset.currency != cur) Text(s.quotedIn(i.asset.currency), style: T.tx(12, FontWeight.w500, T.textDim)),
              if (i.priceDate != null)
                Text(
                  '${i.priceManual ? s.manualPriceOf : s.priceOf} ${s.shortDate(parseDateKey(i.priceDate!))}'
                  '${i.stale ? ' · ${s.priceOld(days!)}' : ''}',
                  style: T.tx(12, FontWeight.w600, i.stale ? T.warning : T.textDim),
                ),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(s.invested, style: T.tx(12, FontWeight.w500, T.textDim)),
                    Text(Money.format(i.investedMinor, cur, locale: locale), style: T.tx(15, FontWeight.w700, T.text)),
                  ]),
                ),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(s.gain, style: T.tx(12, FontWeight.w500, T.textDim)),
                    Text(Money.format(gain, cur, locale: locale, signed: true), style: T.tx(15, FontWeight.w800, gain >= 0 ? T.income : T.expense)),
                    if (i.gainPct != null)
                      Text(
                        '${i.gainPct! >= 0 ? '+' : '−'}${i.gainPct!.abs().toStringAsFixed(1).replaceAll('.', locale == 'en' ? '.' : ',')} %',
                        style: T.tx(13, FontWeight.w700, gain >= 0 ? T.income : T.expense),
                      ),
                  ]),
                ),
              ]),
              if (i.pendingMinor != 0 && i.nextBuyDate != null) ...[
                const SizedBox(height: 8),
                Text(
                    i.nextBuyDate!.compareTo(dateKey(DateTime.now())) > 0
                        ? s.pendingInvest(Money.format(i.pendingMinor, cur, locale: locale), s.shortDate(parseDateKey(i.nextBuyDate!)))
                        : s.pendingInvestWaiting(Money.format(i.pendingMinor, cur, locale: locale)),
                    style: T.tx(12, FontWeight.w600, T.warning)),
              ],
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 8, children: [
                if (i.asset.autoPrice && i.asset.symbol.isNotEmpty)
                  OutlinedButton.icon(
                    onPressed: busy ? null : _update,
                    icon: busy
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.refresh_rounded, size: 18),
                    label: Text(s.updatePrice, style: T.tx(13, FontWeight.w700)),
                  ),
                OutlinedButton.icon(
                  onPressed: () => _manual(i),
                  icon: const Icon(Icons.edit_rounded, size: 18),
                  label: Text(s.setPriceShort, style: T.tx(13, FontWeight.w700)),
                ),
              ]),
              // Fracción mínima de compra (acciones enteras, 0,01…): lo que no llega se queda en la cuenta de origen.
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: Icon(Icons.straighten_rounded, color: T.textDim),
                title: Text(s.minFraction, style: T.tx(14, FontWeight.w600, T.text)),
                subtitle: Text(minFractionLabel(context, i.asset), style: T.tx(12, FontWeight.w500, T.textDim)),
                onTap: () async {
                  await askMinFraction(context, ref, i.asset);
                  if (mounted) setState(() {});
                },
              ),
            ]),
          ),
        ]);
      },
    );
  }
}

/// Pide la fracción mínima de compra de [asset] («1», «0,01»…; vacío = cualquier cantidad).
Future<void> askMinFraction(BuildContext context, WidgetRef ref, Asset asset) async {
  final s = context.s;
  final locale = Localizations.localeOf(context).languageCode;
  final cur = asset.minFraction;
  final v = await askText(context, title: s.minFraction, hint: s.minFractionHint,
      initial: cur == null ? '' : (locale == 'en' ? cur : cur.replaceAll('.', ',')));
  if (v == null) return;
  await ref.read(investmentsProvider).setMinFraction(asset.id, v);
}

/// «Cualquier cantidad» o «De 0,01 en 0,01».
String minFractionLabel(BuildContext context, Asset asset) {
  final s = context.s;
  final f = asset.minFraction;
  if (f == null || f.isEmpty) return s.minFractionAny;
  return s.minFractionValue(Localizations.localeOf(context).languageCode == 'en' ? f : f.replaceAll('.', ','));
}

/// Aportaciones programadas a una cuenta de inversión, cripto o activo (siga o no un fondo por participaciones).
/// Si sigue un fondo, también los días entre que llega el dinero y se compra.
class ContributionsPanel extends ConsumerWidget {
  final Account account;
  const ContributionsPanel({super.key, required this.account});

  Future<void> _delay(BuildContext context, WidgetRef ref) async {
    final s = context.s;
    final v = await askText(context, title: s.investDelay, hint: s.investDelayHint, initial: '${account.investDelayDays}');
    final d = v == null ? null : int.tryParse(v.trim());
    if (d == null || d < 0) return;
    await ref.read(investmentsProvider).setInvestDelay(account.id, d).catchError((Object _) {});
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final a = context.accent;
    final locale = Localizations.localeOf(context).languageCode;
    final cur = account.currency;
    final all = (ref.watch(schedulesProvider).value ?? const <Schedule>[]).where((x) => x.deletedAt == null).toList();
    final schedules = all.where((x) => x.toAccountId == account.id).toList();
    final accounts = ref.watch(accountsProvider).value ?? const [];
    String accName(String id) => accounts.where((b) => b.account.id == id).firstOrNull?.account.name ?? '';
    // A través del bróker: el envío que le lleva el dinero a la cuenta intermedia (mismo importe y frecuencia).
    // (Las dos partes se crean con la misma nota: así no se confunde con otra transferencia del mismo importe.)
    Schedule? feederOf(Schedule sc) => all
        .where((f) => f.id != sc.id && f.toAccountId == sc.accountId && f.amountMinor == sc.amountMinor && f.freq == sc.freq && f.note == sc.note)
        .firstOrNull;
    String subtitle(Schedule sc) {
      final feeder = feederOf(sc);
      String from(Schedule x) =>
          x.freq == 'month' ? s.fromAccountOnDay(accName(x.accountId), parseDateKey(x.startDate).day) : s.fromAccount(accName(x.accountId));
      final arrives = (feeder?.arrivalDays ?? 0) > 0 ? ' (${s.arrivesIn(feeder!.arrivalDays!)})' : '';
      final biz = sc.businessDay ? ' · ${s.onBusinessDays}' : '';
      return feeder == null ? '${from(sc)}$biz' : '${from(feeder)}$arrives → ${from(sc)}$biz';
    }

    return Panel(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // Meter dinero una vez (sin programar nada): una transferencia desde la cuenta asociada.
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
          child: Row(children: [
            FilledButton.icon(
              onPressed: () => Navigator.of(context).push(appPageRoute<void>(name: 'InvestNowPage', builder: (_) => InvestNowPage(fund: account))),
              icon: const Icon(Icons.add_card_rounded, size: 18),
              label: Text(s.investNow, style: T.tx(13, FontWeight.w700)),
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(s.investNowHint, style: T.tx(12, FontWeight.w500, T.textDim))),
          ]),
        ),
        ListTile(
          leading: Icon(Icons.account_balance_rounded, color: T.textDim),
          title: Text(s.cashAccount, style: T.tx(14, FontWeight.w600, T.text)),
          subtitle: Text(
              account.cashAccountId == null || accName(account.cashAccountId!).isEmpty ? s.cashAccountNone : accName(account.cashAccountId!),
              style: T.tx(12, FontWeight.w600, account.cashAccountId == null ? T.textDim : T.text)),
          trailing: Icon(Icons.chevron_right_rounded, color: T.textFaint),
          onTap: () async {
            final r = await showAccountPicker(context, ref,
                title: s.cashAccount,
                selected: account.cashAccountId,
                noneLabel: s.noCashAccount,
                noneSub: s.cashAccountHint,
                include: (x) => x.id != account.id && x.currency == account.currency);
            if (r == null) return;
            await ref.read(investmentsProvider).setCashAccount(account.id, r.isEmpty ? null : r);
          },
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Text(s.contributions, style: T.tx(15, FontWeight.w700, T.text)),
        ),
        for (final sc in schedules)
          ListTile(
            leading: Icon(Icons.event_repeat_rounded, color: T.textDim),
            title: Text('${Money.format(sc.amountMinor, cur, locale: locale)} · ${s.freqLabel(sc.freq, sc.interval)}',
                style: T.tx(14, FontWeight.w700, T.text)),
            subtitle: Text(subtitle(sc), style: T.tx(12, FontWeight.w500, T.textDim)),
            trailing: Icon(Icons.chevron_right_rounded, color: T.textFaint),
            // Cambiarla (importe, días, cuentas, festivos) o borrarla.
            onTap: () => Navigator.of(context).push(appPageRoute<void>(name: 'ContributionPage', builder: (_) => ContributionPage(fund: account, buy: sc, feeder: feederOf(sc)))),
          ),
        if (schedules.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(s.noContributions, style: T.tx(13, FontWeight.w500, T.textDim)),
          ),
        ListTile(
          leading: Icon(Icons.add_rounded, color: a.color),
          title: Text(s.addContribution, style: T.tx(14, FontWeight.w700, a.color)),
          subtitle: Text(s.addContributionHint, style: T.tx(12, FontWeight.w500, T.textDim)),
          onTap: () => Navigator.of(context).push(appPageRoute<void>(name: 'ContributionPage', builder: (_) => ContributionPage(fund: account))),
        ),
        if (account.assetId != null)
          ListTile(
            leading: Icon(Icons.hourglass_bottom_rounded, color: T.textDim),
            title: Text(s.investDelayRow(account.investDelayDays), style: T.tx(14, FontWeight.w600, T.text)),
            subtitle: Text(s.investDelayHint, style: T.tx(12, FontWeight.w500, T.textDim)),
            onTap: () => _delay(context, ref),
          ),
      ]),
    );
  }
}

/// Invertir una vez (sin programar): de qué cuenta (la asociada por defecto), cuánto y qué día se compra. Se apunta
/// como una transferencia normal a la cuenta del fondo, igual que las de una aportación programada.
class InvestNowPage extends ConsumerStatefulWidget {
  final Account fund;
  const InvestNowPage({super.key, required this.fund});

  @override
  ConsumerState<InvestNowPage> createState() => _InvestNowPageState();
}

class _InvestNowPageState extends ConsumerState<InvestNowPage> {
  late String? fromId = widget.fund.cashAccountId;

  /// Las cuentas de donde puede salir: otras, vivas y en la misma moneda.
  bool _usable(Account x) => x.id != widget.fund.id && x.currency == widget.fund.currency && x.deletedAt == null;
  final amount = TextEditingController();
  DateTime date = DateTime.now();
  bool saving = false;

  @override
  void dispose() {
    amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final s = context.s;
    final locale = Localizations.localeOf(context).languageCode;
    final v = parseUserNumber(amount.text);
    if (v == null || !v.isFinite || v <= 0 || v > 1e11 || fromId == null) return;
    final cents = (v * 100).round();
    setState(() => saving = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(investmentsProvider).investNow(widget.fund.id, fromAccountId: fromId!, amountMinor: cents, date: dateKey(date));
    } catch (_) {
      if (mounted) setState(() => saving = false);
      messenger.showSnackBar(notice(s.investNowFailed, kind: NoticeKind.error));
      return;
    }
    messenger.showSnackBar(notice(s.investNowDone(Money.format(cents, widget.fund.currency, locale: locale)), kind: NoticeKind.success));
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final v = parseUserNumber(amount.text);
    final accounts = (ref.watch(accountsProvider).value ?? const []).map((b) => b.account);
    // La asociada pudo borrarse (o cambiar de moneda): entonces hay que elegir otra.
    if (fromId != null && accounts.isNotEmpty && !accounts.any((x) => x.id == fromId && _usable(x))) fromId = null;
    final ok = v != null && v.isFinite && v > 0 && v <= 1e11 && fromId != null && !saving;
    // Antes de empezar a seguir las participaciones ya están contadas: no se puede invertir en esos días.
    final since = widget.fund.unitsSince == null ? null : addDays(parseDateKey(widget.fund.unitsSince!), 1);
    return Scaffold(
      appBar: AppBar(title: Text(s.investNow, style: T.tx(20, FontWeight.w800, T.text)), backgroundColor: T.bg),
      body: MaxWidth(
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
          Text(widget.fund.name, style: T.tx(15, FontWeight.w700, T.textDim)),
          const SizedBox(height: 12),
          AccountPickerField(
            label: s.fromAccountLabel,
            value: fromId,
            include: _usable,
            onChanged: (id) => setState(() => fromId = id),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: amount,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: s.amount, suffixText: Currencies.symbolOf(widget.fund.currency)),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => ok ? _save() : null,
          ),
          const SizedBox(height: 12),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.event_rounded, color: T.textDim),
            title: Text(s.investNowDate, style: T.tx(14, FontWeight.w600, T.text)),
            subtitle: Text(s.dayLabel(date, DateTime.now(), withMonth: true), style: T.tx(13, FontWeight.w600, T.textDim)),
            trailing: Icon(Icons.chevron_right_rounded, color: T.textFaint),
            onTap: () async {
              final now = DateTime.now();
              final first = since ?? DateTime(now.year - 10);
              final d = await showDatePicker(
                  context: context, initialDate: date.isBefore(first) ? first : date, firstDate: first, lastDate: DateTime(now.year + 1));
              if (d != null) setState(() => date = d);
            },
          ),
          const SizedBox(height: 20),
          SizedBox(height: 56, child: FilledButton(onPressed: ok ? _save : null, child: Text(s.save, style: T.tx(16, FontWeight.w800)))),
        ]),
      ),
    );
  }
}

/// Abre la pantalla de aportación eligiendo antes la cuenta de inversión (desde Programados).
Future<void> openContributionPicker(BuildContext context, WidgetRef ref) async {
  final s = context.s;
  final targets = (ref.read(accountsProvider).value ?? const [])
      .map((b) => b.account)
      .where(isInvestLike)
      .toList();
  if (targets.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(notice(s.noInvestmentAccounts, kind: NoticeKind.warning));
    return;
  }
  final id = targets.length == 1
      ? targets.first.id
      : await showOptionsSheet<String>(context, title: s.contributionWhere, options: [
          for (final x in targets) (label: x.name, sub: s.groupLabel(x.group), trailing: null, value: x.id, selected: false),
        ]);
  if (id == null || !context.mounted) return;
  await Navigator.of(context).push(appPageRoute<void>(name: 'ContributionPage', builder: (_) => ContributionPage(fund: targets.firstWhere((x) => x.id == id))));
}

/// Cartera: varias posiciones en una cuenta, con el efectivo sin invertir, comprar y el reparto automático.
class PortfolioPanel extends ConsumerStatefulWidget {
  final Account account;
  final int refreshKey;
  const PortfolioPanel({super.key, required this.account, required this.refreshKey});

  @override
  ConsumerState<PortfolioPanel> createState() => _PortfolioPanelState();
}

class _PortfolioPanelState extends ConsumerState<PortfolioPanel> {
  int tick = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(investmentsProvider).refresh(widget.account).catchError((Object _) => true);
    });
  }

  Future<void> _buy(PortfolioInfo p) async {
    final s = context.s;
    final pos = await showOptionsSheet<PositionInfo>(context, title: s.buyWhich, options: [
      for (final x in p.positions) (label: x.asset.name, sub: null, trailing: null, value: x, selected: false),
    ]);
    if (pos == null || !mounted) return;
    final v = await askText(context, title: s.buyAmount(pos.asset.name), hint: s.buyAmountHint,
        initial: (p.cashMinor / 100).toStringAsFixed(2).replaceAll('.', ','));
    final amount = v == null ? null : parseUserNumber(v);
    if (amount == null || amount == 0) return;
    await ref.read(investmentsProvider).buy(widget.account.id, pos.asset.id, (amount * 100).round());
    if (mounted) setState(() => tick++);
  }

  /// Poner el efectivo sin invertir que dice el banco: un ajuste por la diferencia (no se reparte ni cuenta como
  /// aportación).
  Future<void> _setCash(int currentMinor) async {
    final s = context.s;
    final acc = widget.account;
    final v = await askText(context, title: s.setCashTitle, hint: s.setCashHint,
        initial: (currentMinor / 100).toStringAsFixed(2).replaceAll('.', ','));
    final amount = v == null ? null : parseUserNumber(v);
    if (amount == null || !amount.isFinite || amount.abs() > 1e11) return;
    await ref.read(repositoryProvider).adjustBalance(
        jarId: acc.jarId, accountId: acc.id, targetMinor: (amount * 100).round(), currentMinor: currentMinor, currency: acc.currency);
    if (mounted) setState(() => tick++);
  }

  Future<void> _position(PositionInfo x) async {
    final s = context.s;
    final r = await showOptionsSheet<String>(context, title: x.asset.name, options: [
      (label: s.allocationOf(x.position.allocationPct), sub: s.allocationHint, trailing: null, value: 'alloc', selected: false),
      (label: s.minFraction, sub: minFractionLabel(context, x.asset), trailing: null, value: 'frac', selected: false),
      (label: s.removePosition, sub: s.removePositionHint, trailing: null, value: 'remove', selected: false),
    ], icons: const {'alloc': Icons.pie_chart_rounded, 'frac': Icons.straighten_rounded, 'remove': Icons.remove_circle_outline_rounded}, danger: const {'remove'});
    if (!mounted) return;
    if (r == 'frac') {
      await askMinFraction(context, ref, x.asset);
    } else if (r == 'alloc') {
      final v = await askText(context, title: s.allocationTitle(x.asset.name), initial: '${x.position.allocationPct}', hint: '%');
      final pct = v == null ? null : int.tryParse(v.trim().replaceAll('%', ''));
      if (pct != null) await ref.read(investmentsProvider).setAllocation(x.position.id, pct);
    } else if (r == 'remove') {
      await ref.read(investmentsProvider).removePosition(x.position.id);
    }
    if (mounted) setState(() => tick++);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final a = context.accent;
    final locale = Localizations.localeOf(context).languageCode;
    final cur = widget.account.currency;
    String money(int v, {bool signed = false}) => Money.format(v, cur, locale: locale, signed: signed);
    return FutureBuilder<PortfolioInfo?>(
      key: ValueKey('pf-${widget.refreshKey}-$tick'),
      future: ref.read(investmentsProvider).portfolio(widget.account.id),
      builder: (ctx, snap) {
        final p = snap.data;
        if (p == null) return const SizedBox(height: 80);
        final totalAlloc = p.positions.fold(0, (x, y) => x + y.position.allocationPct);
        return Panel(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(s.positions, style: T.tx(15, FontWeight.w700, T.text)),
            const SizedBox(height: 6),
            for (final x in p.positions)
              ListTile(
                contentPadding: EdgeInsets.zero,
                onTap: () => _position(x),
                title: Text(x.asset.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tx(14, FontWeight.w700, T.text)),
                subtitle: Text(
                  '${formatUnits(x.units, locale)} × ${x.price == null ? '—' : formatPrice(x.price!, cur, locale)}'
                  '${x.position.allocationPct > 0 ? ' · ${s.allocationShort(x.position.allocationPct)}' : ''}',
                  style: T.tx(12, FontWeight.w500, T.textDim),
                ),
                trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(money(x.valueMinor), style: T.tx(14, FontWeight.w700, T.text)),
                  Text(money(x.gainMinor, signed: true), style: T.tx(12, FontWeight.w700, x.gainMinor >= 0 ? T.income : T.expense)),
                ]),
              ),
            // Tocándolo se pone el efectivo que dice el banco (p. ej. tras añadir posiciones a mano): se apunta un
            // ajuste por la diferencia, que no se reparte entre las posiciones.
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.payments_rounded, color: T.textDim),
              title: Text(s.uninvestedCash, style: T.tx(14, FontWeight.w600, T.text)),
              subtitle: Text(totalAlloc > 0 ? '${s.autoAllocationOn(totalAlloc)} · ${s.tapToSetCash}' : s.tapToSetCash,
                  style: T.tx(12, FontWeight.w500, T.textDim)),
              trailing: Text(money(p.cashMinor), style: T.tx(14, FontWeight.w700, p.cashMinor < 0 ? T.expense : T.text)),
              onTap: () => _setCash(p.cashMinor),
            ),
            Wrap(spacing: 8, runSpacing: 8, children: [
              FilledButton.icon(
                onPressed: () => _buy(p),
                icon: const Icon(Icons.shopping_cart_rounded, size: 18),
                label: Text(s.buy, style: T.tx(13, FontWeight.w700)),
              ),
              OutlinedButton.icon(
                onPressed: () async {
                  await Navigator.push(context, appPageRoute(name: 'FundSetupPage', builder: (_) => FundSetupPage(account: widget.account, asPosition: true)));
                  if (mounted) setState(() => tick++);
                },
                icon: Icon(Icons.add_rounded, size: 18, color: a.color),
                label: Text(s.addPosition, style: T.tx(13, FontWeight.w700)),
              ),
            ]),
          ]),
        );
      },
    );
  }
}

/// Convertir una cuenta en fondo único: buscar (ISIN, nombre o símbolo), elegir el listado correcto entre los
/// resultados (o ninguno y precio a mano), participaciones de hoy y lo aportado.
class FundSetupPage extends ConsumerStatefulWidget {
  final Account account;
  final PriceSource? source; // para tests

  /// Añadir una posición a una cartera (varios fondos en la cuenta) en vez de seguir la cuenta como fondo único.
  final bool asPosition;
  const FundSetupPage({super.key, required this.account, this.source, this.asPosition = false});

  @override
  ConsumerState<FundSetupPage> createState() => _FundSetupPageState();
}

class _FundSetupPageState extends ConsumerState<FundSetupPage> {
  final query = TextEditingController();
  final name = TextEditingController();
  final units = TextEditingController();
  final price = TextEditingController();
  final invested = TextEditingController();
  List<PriceQuote>? results;
  PriceQuote? picked;
  bool manual = false;
  bool searching = false;
  bool saving = false;

  @override
  void initState() {
    super.initState();
    name.text = widget.account.name;
  }

  @override
  void dispose() {
    for (final c in [query, name, units, price, invested]) {
      c.dispose();
    }
    super.dispose();
  }

  PriceSource get _source => widget.source ?? ref.read(investmentsProvider).source ?? CombinedPriceSource();
  bool get _crypto => widget.account.group == 'crypto';

  Future<void> _search() async {
    FocusScope.of(context).unfocus();
    setState(() {
      searching = true;
      results = null;
      picked = null;
      manual = false;
    });
    final r = await _source.search(query.text, currency: widget.account.currency, crypto: _crypto).catchError((Object _) => <PriceQuote>[]);
    if (!mounted) return;
    setState(() {
      searching = false;
      results = r;
      manual = r.isEmpty;
    });
  }

  void _pick(PriceQuote? q) => setState(() {
        picked = q;
        manual = false;
        if (q != null) name.text = q.name;
      });

  Future<void> _save() async {
    final u = parseUserNumber(units.text);
    if (u == null || u < 0) return;
    final p = parseUserNumber(price.text);
    final inv = parseUserNumber(invested.text);
    setState(() => saving = true);
    if (widget.asPosition) {
      await Investments(ref.read(repositoryProvider), source: _source).addPosition(
        accountId: widget.account.id,
        name: name.text,
        isinOrSymbol: query.text,
        units: u,
        price: picked == null ? p : null,
        quote: picked,
        costMinor: inv == null ? null : (inv * 100).round(),
      );
      if (mounted) Navigator.pop(context);
      return;
    }
    await Investments(ref.read(repositoryProvider), source: _source).setupFund(
      accountId: widget.account.id,
      name: name.text,
      isinOrSymbol: query.text,
      units: u,
      price: picked == null ? p : null,
      quote: picked,
      investedMinor: inv == null ? null : (inv * 100).round(),
      kind: picked?.isCrypto == true || _crypto ? 'crypto' : 'fund',
    );
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final a = context.accent;
    final locale = Localizations.localeOf(context).languageCode;
    final cur = widget.account.currency;
    final u = parseUserNumber(units.text);
    final manualPrice = parseUserNumber(price.text);
    final canSave = u != null && (picked != null || (manual && (manualPrice ?? 0) > 0)) && !saving;
    String typeLabel(PriceQuote q) => switch (q.type) {
          'crypto' => s.qtCrypto,
          'etf' => 'ETF',
          'fund' => s.qtFund,
          'stock' => s.qtStock,
          _ => s.qtOther,
        };
    return Scaffold(
      appBar: AppBar(title: Text(widget.asPosition ? s.addPosition : s.trackUnits, style: T.tx(20, FontWeight.w800, T.text)), backgroundColor: T.bg),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
        Text(_crypto ? s.trackUnitsIntroCrypto : s.trackUnitsIntro, style: T.tx(14, FontWeight.w500, T.textDim).copyWith(height: 1.45)),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(
            child: TextField(
              controller: query,
              decoration: InputDecoration(labelText: _crypto ? s.cryptoQuery : s.isinOrSymbol, hintText: _crypto ? 'BTC · USDC' : 'IE00B3WJKG14'),
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _search(),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            height: 56,
            child: FilledButton.tonal(
              onPressed: searching ? null : _search,
              child: searching ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : Text(s.search),
            ),
          ),
        ]),
        if (results != null) ...[
          const SizedBox(height: 14),
          if (results!.isNotEmpty) Text(s.pickListing, style: T.tx(13, FontWeight.w700, T.textDim)),
          const SizedBox(height: 8),
          for (final q in results!)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Material(
                color: identical(picked, q) ? a.container : T.surf1,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                  side: BorderSide(color: identical(picked, q) ? a.color : Colors.transparent, width: 1.5),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () => _pick(identical(picked, q) ? null : q),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                    child: Row(children: [
                      Icon(identical(picked, q) ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded,
                          color: identical(picked, q) ? a.color : T.textFaint),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(q.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: T.tx(14, FontWeight.w700, T.text)),
                          Text('${typeLabel(q)} · ${q.exchange.isEmpty ? q.symbol : q.exchange} · ${q.currency}',
                              style: T.tx(12, FontWeight.w500, T.textDim)),
                          if (q.currency != cur) Text(s.otherCurrency(q.currency), style: T.tx(12, FontWeight.w600, T.warning)),
                        ]),
                      ),
                      const SizedBox(width: 8),
                      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Text(formatPrice(q.price, q.currency, locale), style: T.tx(14, FontWeight.w800, T.text)),
                        Text(s.shortDate(q.date), style: T.tx(11, FontWeight.w500, T.textDim)),
                      ]),
                    ]),
                  ),
                ),
              ),
            ),
          if (results!.isEmpty) Text(s.fundNotFound, style: T.tx(13, FontWeight.w600, T.warning)),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() {
                manual = true;
                picked = null;
              }),
              icon: Icon(manual ? Icons.check_rounded : Icons.edit_rounded, size: 18),
              label: Text(s.noneOfThese),
            ),
          ),
        ],
        if (picked != null || manual) ...[
          const SizedBox(height: 12),
          TextField(controller: name, decoration: InputDecoration(labelText: s.fundName)),
          const SizedBox(height: 12),
          TextField(
            controller: units,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: _crypto ? s.currentUnitsCrypto : s.currentUnits, hintText: '4,3215'),
            onChanged: (_) => setState(() {}),
          ),
          if (manual) ...[
            const SizedBox(height: 12),
            TextField(
              controller: price,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: '${s.pricePerUnit} (${Currencies.symbolOf(cur)})', helperText: s.manualPriceHint),
              onChanged: (_) => setState(() {}),
            ),
          ],
          const SizedBox(height: 12),
          TextField(
            controller: invested,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
                labelText: widget.asPosition ? s.positionCost : s.investedSoFar,
                helperText: widget.asPosition ? s.positionCostHint : s.investedSoFarHint,
                helperMaxLines: 3),
          ),
          if (u != null && picked != null && picked!.currency == cur || u != null && manual && manualPrice != null) ...[
            const SizedBox(height: 12),
            Text(
              s.valueWillBe(Money.format(Money.fromDecimal(u * (manual ? manualPrice! : picked!.price), cur), cur, locale: locale)),
              style: T.tx(14, FontWeight.w700, a.color),
            ),
          ],
          const SizedBox(height: 24),
          SizedBox(height: 56, child: FilledButton(onPressed: canSave ? _save : null, child: Text(s.save, style: T.tx(16, FontWeight.w800)))),
        ],
      ]),
    );
  }
}

/// Programar (o cambiar) una aportación mensual a un fondo, de dos maneras:
/// - **A través de otra cuenta**: origen → cuenta intermedia (día de envío) y cuenta intermedia → fondo (día de compra).
///   Es lo que pasa con MyInvestor: el banco envía el 28, llega al bróker en 2 días hábiles y se compra el 6 (o el
///   siguiente día hábil, con los festivos).
/// - **Directa**: origen → fondo el día de envío; el fondo la invierte N días después (mientras, «pendiente de invertir»).
///
/// Con [buy] se edita una que ya existe ([feeder]: el envío a la cuenta intermedia, si va a través de otra cuenta).
class ContributionPage extends ConsumerStatefulWidget {
  final Account fund;
  final Schedule? buy;
  final Schedule? feeder;
  const ContributionPage({super.key, required this.fund, this.buy, this.feeder});

  @override
  ConsumerState<ContributionPage> createState() => _ContributionPageState();
}

class _ContributionPageState extends ConsumerState<ContributionPage> {
  late bool viaOther = widget.buy == null || widget.feeder != null;
  String? fromId;
  String? midId;
  final amount = TextEditingController();
  final sendDay = TextEditingController(text: '28');
  final buyDay = TextEditingController(text: '6');
  final arrival = TextEditingController(text: '2');
  final delay = TextEditingController();
  bool businessDay = true;
  bool saving = false;
  BusinessCalendar cal = const BusinessCalendar();

  bool get editing => widget.buy != null;

  @override
  void initState() {
    super.initState();
    delay.text = '${widget.fund.investDelayDays}';
    final b = widget.buy, f = widget.feeder;
    // Nueva: la cuenta intermedia por defecto es la asociada del fondo (la de efectivo del bróker).
    if (b == null) midId = widget.fund.cashAccountId;
    if (b != null) {
      amount.text = (b.amountMinor / 100).toString().replaceAll('.', ',').replaceAll(RegExp(r',0$'), '');
      businessDay = b.businessDay;
      if (f != null) {
        fromId = f.accountId;
        midId = b.accountId;
        sendDay.text = '${parseDateKey(f.startDate).day}';
        buyDay.text = '${parseDateKey(b.startDate).day}';
        arrival.text = '${f.arrivalDays ?? 0}';
      } else {
        fromId = b.accountId;
        sendDay.text = '${parseDateKey(b.startDate).day}';
      }
    }
    ref.read(repositoryProvider).recurring.calendar().then((c) {
      if (mounted) setState(() => cal = c);
    }).catchError((Object _) {});
  }

  @override
  void dispose() {
    for (final c in [amount, sendDay, buyDay, arrival, delay]) {
      c.dispose();
    }
    super.dispose();
  }

  int? _day(TextEditingController c) {
    final v = int.tryParse(c.text.trim());
    return v == null || v < 1 || v > 28 ? null : v;
  }

  /// Próxima fecha con ese día del mes, a partir de [from] (incluido).
  static DateTime _next(int day, DateTime from) {
    final f = DateTime(from.year, from.month, from.day);
    final thisMonth = DateTime(f.year, f.month, day);
    return thisMonth.isBefore(f) ? DateTime(f.year, f.month + 1, day) : thisMonth;
  }

  DateTime _adj(DateTime d) => businessDay ? cal.nextBusinessDay(d) : d;

  /// Las próximas [n] aportaciones: (sale, llega, se compra).
  List<(DateTime, DateTime, DateTime)> _preview(int send, int? buy, int n) {
    final out = <(DateTime, DateTime, DateTime)>[];
    var nominal = _next(send, DateTime.now());
    final days = int.tryParse(arrival.text.trim()) ?? 0;
    final wait = int.tryParse(delay.text.trim()) ?? 0;
    for (var i = 0; i < n; i++) {
      final out1 = _adj(nominal);
      final arrives = viaOther ? (days > 0 ? cal.addBusinessDays(out1, days) : out1) : out1;
      final bought = viaOther ? _adj(_next(buy!, addDays(arrives, 0))) : addDays(out1, wait);
      out.add((out1, arrives, bought));
      nominal = DateTime(nominal.year, nominal.month + 1, nominal.day);
    }
    return out;
  }

  Future<void> _save() async {
    final s = context.s;
    final repo = ref.read(repositoryProvider);
    final minor = parseUserNumber(amount.text);
    final send = _day(sendDay);
    if (minor == null || minor <= 0 || send == null || fromId == null) return;
    final cents = (minor * 100).round();
    final firstSend = _next(send, DateTime.now());
    final days = int.tryParse(arrival.text.trim());
    if (viaOther && (_day(buyDay) == null || midId == null)) return;
    setState(() => saving = true);
    // Cambiar de manera (directa ↔ a través de otra cuenta): se quita la de antes y se crea la nueva (ya validada:
    // si faltara algo, no se borraría la de antes sin crear la nueva).
    if (editing && viaOther != (widget.feeder != null)) {
      await _delete(repo);
    }
    final note = s.contributionTo(widget.fund.name);
    if (viaOther) {
      final buy = _day(buyDay);
      if (buy == null || midId == null) return setState(() => saving = false);
      final arrives = days != null && days > 0 ? cal.addBusinessDays(_adj(firstSend), days) : firstSend;
      final firstBuy = _next(buy, arrives.add(const Duration(days: 1)));
      final b = widget.buy, f = widget.feeder;
      if (editing && f != null && b != null) {
        await repo.updateSchedule(f.id,
            amountMinor: cents, accountId: fromId, toAccountId: midId, startDate: dateKey(firstSend), businessDay: businessDay,
            arrivalDays: Value(days));
        await repo.updateSchedule(b.id,
            amountMinor: cents, accountId: midId, toAccountId: widget.fund.id, startDate: dateKey(firstBuy), businessDay: businessDay);
      } else {
        await repo.createSchedule(
            jarId: widget.fund.jarId, kind: 'transfer', accountId: fromId!, toAccountId: midId, amountMinor: cents,
            note: note, startDate: dateKey(firstSend), businessDay: businessDay, arrivalDays: days);
        await repo.createSchedule(
            jarId: widget.fund.jarId, kind: 'transfer', accountId: midId!, toAccountId: widget.fund.id, amountMinor: cents,
            note: note, startDate: dateKey(firstBuy), businessDay: businessDay);
      }
      await ref.read(investmentsProvider).setInvestDelay(widget.fund.id, 0);
    } else {
      final b = widget.buy;
      if (editing && widget.feeder == null && b != null) {
        await repo.updateSchedule(b.id, amountMinor: cents, accountId: fromId, startDate: dateKey(firstSend), businessDay: businessDay);
      } else {
        await repo.createSchedule(
            jarId: widget.fund.jarId, kind: 'transfer', accountId: fromId!, toAccountId: widget.fund.id, amountMinor: cents,
            note: note, startDate: dateKey(firstSend), businessDay: businessDay);
      }
      await ref.read(investmentsProvider).setInvestDelay(widget.fund.id, int.tryParse(delay.text.trim()) ?? 0);
    }
    // La cuenta de donde le llega el dinero al fondo pasa a ser su cuenta asociada, si aún no tenía.
    if (widget.fund.cashAccountId == null) await ref.read(investmentsProvider).setCashAccount(widget.fund.id, viaOther ? midId : fromId);
    if (mounted) Navigator.pop(context);
  }

  Future<void> _delete(Repository repo) async {
    if (widget.feeder != null) await repo.deleteSchedule(widget.feeder!.id);
    if (widget.buy != null) await repo.deleteSchedule(widget.buy!.id);
  }

  Future<void> _askDelete() async {
    final s = context.s;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: T.surf2,
        title: Text(s.deleteContributionQ, style: T.tx(18, FontWeight.w800, T.text)),
        content: Text(s.deleteContributionBody, style: T.tx(14, FontWeight.w500, T.textDim)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(s.delete)),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _delete(ref.read(repositoryProvider));
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final a = context.accent;
    final accounts = (ref.watch(accountsProvider).value ?? const []).map((b) => b.account).where((x) => x.id != widget.fund.id).toList();
    Widget pick(String label, String? value, ValueChanged<String?> onChanged, {String? exclude}) => Padding(
          padding: const EdgeInsets.only(top: 12),
          child: AccountPickerField(
            label: label,
            value: value,
            include: (x) => x.id != exclude && accounts.any((y) => y.id == x.id),
            onChanged: onChanged,
          ),
        );
    Widget number(TextEditingController c, String label, {String? helper}) => Padding(
          padding: const EdgeInsets.only(top: 12),
          child: TextField(
            controller: c,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: label, helperText: helper, helperMaxLines: 2),
            onChanged: (_) => setState(() {}),
          ),
        );
    final send = _day(sendDay), buy = _day(buyDay);
    final ok = parseUserNumber(amount.text) != null &&
        send != null &&
        fromId != null &&
        accounts.any((x) => x.id == fromId) &&
        (viaOther ? buy != null && midId != null && accounts.any((x) => x.id == midId) : true);
    String d(DateTime x) => s.weekdayShortDate(x);
    return Scaffold(
      appBar: AppBar(title: Text(editing ? s.editContribution : s.addContribution, style: T.tx(20, FontWeight.w800, T.text)), backgroundColor: T.bg),
      body: MaxWidth(child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: [ButtonSegment(value: true, label: Text(s.contribViaOther)), ButtonSegment(value: false, label: Text(s.contribDirect))],
          selected: {viaOther},
          onSelectionChanged: (v) => setState(() => viaOther = v.first),
        ),
        const SizedBox(height: 12),
        Panel(
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.info_outline_rounded, color: a.color, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(viaOther ? s.contribViaOtherHint(widget.fund.name) : s.contribDirectHint(widget.fund.name),
                  style: T.tx(13, FontWeight.w500, T.textDim).copyWith(height: 1.45)),
            ),
          ]),
        ),
        pick(s.fromAccountLabel, fromId, (v) => setState(() => fromId = v), exclude: midId),
        if (viaOther) pick(s.middleAccount, midId, (v) => setState(() => midId = v), exclude: fromId),
        number(amount, s.amountEachMonth),
        number(sendDay, s.sendDay, helper: s.dayHint),
        if (viaOther) ...[
          number(arrival, s.arrivalDays, helper: s.arrivalDaysHint),
          number(buyDay, s.buyDay, helper: s.dayHint),
        ] else if (widget.fund.assetId != null)
          number(delay, s.investDelay, helper: s.investDelayHint),
        const SizedBox(height: 6),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(s.businessDayOpt, style: T.tx(14, FontWeight.w600, T.text)),
          subtitle: Text(s.businessDayOptSub, style: T.tx(12, FontWeight.w500, T.textDim)),
          value: businessDay,
          onChanged: (v) => setState(() => businessDay = v),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.event_busy_rounded, color: T.textDim),
          title: Text(s.holidays, style: T.tx(14, FontWeight.w600, T.text)),
          subtitle: Text(s.holidaysRowSub(cal.region == 'es' ? s.regionSpain : s.regionMadrid), style: T.tx(12, FontWeight.w500, T.textDim)),
          trailing: Icon(Icons.chevron_right_rounded, color: T.textFaint),
          onTap: () async {
            await Navigator.of(context).push(appPageRoute<void>(name: 'HolidaysPage', builder: (_) => const HolidaysPage()));
            final c = await ref.read(repositoryProvider).recurring.calendar();
            if (mounted) setState(() => cal = c);
          },
        ),
        if (ok) ...[
          const SizedBox(height: 10),
          Text(
            viaOther
                ? s.contribSummaryVia(accounts.firstWhere((x) => x.id == fromId).name, accounts.firstWhere((x) => x.id == midId).name, send, buy!)
                : s.contribSummaryDirect(accounts.firstWhere((x) => x.id == fromId).name, send, int.tryParse(delay.text.trim()) ?? 0),
            style: T.tx(14, FontWeight.w700, a.color),
          ),
          const SizedBox(height: 10),
          Text(s.nextDates, style: T.tx(13, FontWeight.w700, T.textDim)),
          for (final (out, arrives, bought) in _preview(send, buy, 3))
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(viaOther ? s.flowDates(d(out), d(arrives), d(bought)) : s.flowDatesDirect(d(out), d(bought)),
                  style: T.tx(13, FontWeight.w500, T.text)),
            ),
        ],
        const SizedBox(height: 24),
        SizedBox(height: 56, child: FilledButton(onPressed: ok && !saving ? _save : null, child: Text(s.save, style: T.tx(16, FontWeight.w800)))),
        if (editing) ...[
          const SizedBox(height: 12),
          TextButton.icon(
            onPressed: saving ? null : _askDelete,
            style: TextButton.styleFrom(foregroundColor: T.expense),
            icon: const Icon(Icons.delete_outline_rounded),
            label: Text(s.deleteContribution),
          ),
        ],
      ])),
    );
  }
}
