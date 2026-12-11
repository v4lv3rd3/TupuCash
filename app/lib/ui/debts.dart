import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/ids.dart';
import '../core/money.dart';
import '../data/db.dart';
import '../data/debts.dart';
import '../data/repository.dart';
import '../l10n/strings.dart';
import '../state/providers.dart';
import 'fund.dart' show parseUserNumber;
import 'balance.dart';
import 'theme.dart';
import 'txn_actions.dart';
import 'widgets.dart';
import 'guide.dart';

String _locale(BuildContext c) => Localizations.localeOf(c).languageCode;

/// Fecha corta con año si no es el actual: «31 dic» · «31 dic 2027».
String _date(S s, String key) {
  final d = parseDateKey(key);
  return d.year == DateTime.now().year ? s.shortDate(d) : '${s.shortDate(d)} ${d.year}';
}

/// «Vence el 31 dic» o, si ya pasó, «Vencida desde el 3 dic» (en naranja).
Widget? dueBadge(S s, PersonDebt d) {
  final due = d.dueDate;
  if (due == null || d.settled) return null;
  final late = d.overdue(dateKey(DateTime.now()));
  return Text(late ? s.overdueSince(_date(s, due)) : s.dueOn(_date(s, due)),
      style: T.tx(12, FontWeight.w700, late ? T.warning : T.textDim));
}

/// Bloque de Saldo: lo que te deben y lo que debes; abre Deudas.
class DebtsCard extends ConsumerWidget {
  const DebtsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final locale = _locale(context);
    final jar = ref.watch(currentJarProvider);
    final list = ref.watch(personDebtsProvider);
    if (jar == null) return const SizedBox.shrink();
    final cur = jar.baseCurrency;
    final owed = list.fold(0, (a, d) => a + d.owedToMe), owe = list.fold(0, (a, d) => a + d.iOwe);
    final late = list.where((d) => d.overdue(dateKey(DateTime.now()))).length;
    void open() => Navigator.push(context, appPageRoute(name: 'DebtsPage', builder: (_) => const DebtsPage()));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(6, 20, 6, 8),
        child: Row(children: [
          Expanded(child: Text(s.debtsShort.toUpperCase(), style: T.tx(12, FontWeight.w800, T.textDim).copyWith(letterSpacing: 0.8))),
          if (owed != 0 || owe != 0)
            Text(Money.format(owed - owe, cur, locale: locale), style: T.tx(13, FontWeight.w700, T.textDim)),
        ]),
      ),
      Panel(
        padding: EdgeInsets.zero,
        child: InkWell(
          borderRadius: BorderRadius.circular(28),
          onTap: open,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(children: [
              TonalIcon('handshake', T.categoryColor(2)),
              const SizedBox(width: 12),
              Expanded(
                child: owed == 0 && owe == 0
                    ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(s.debts, style: T.tx(15, FontWeight.w600, T.text)),
                        Text(s.debtsEmptyHint, style: T.tx(12, FontWeight.w500, T.textDim)),
                      ])
                    : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        if (owed != 0) Text('${s.owedToMe} ${Money.format(owed, cur, locale: locale)}', style: T.tx(15, FontWeight.w700, T.income)),
                        if (owe != 0) Text('${s.iOweLabel} ${Money.format(owe, cur, locale: locale)}', style: T.tx(15, FontWeight.w700, T.expense)),
                        if (late > 0) Text(s.debtsReminder(late), style: T.tx(12, FontWeight.w700, T.warning)),
                      ]),
              ),
              Icon(Icons.chevron_right_rounded, color: T.textFaint),
            ]),
          ),
        ),
      ),
    ]);
  }
}

/// Aviso en Hoy: deudas vencidas o que vencen en los próximos 7 días.
class DebtsReminder extends ConsumerWidget {
  const DebtsReminder({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final locale = _locale(context);
    final cur = ref.watch(currentJarProvider)?.baseCurrency ?? 'EUR';
    final soon = dateKey(addDays(DateTime.now(), 7));
    final list = ref.watch(personDebtsProvider).where((d) => !d.settled && d.dueDate != null && d.dueDate!.compareTo(soon) <= 0).toList();
    if (list.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Panel(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(children: [
          for (final d in list)
            ListTile(
              leading: Icon(Icons.handshake_rounded, color: T.warning),
              title: Text(
                  d.net >= 0 ? '${d.contact.name} · ${s.owesMe(Money.format(d.net, cur, locale: locale))}' : '${d.contact.name} · ${s.iOwe(Money.format(-d.net, cur, locale: locale))}',
                  style: T.tx(14, FontWeight.w700, T.text)),
              subtitle: dueBadge(s, d),
              trailing: Icon(Icons.chevron_right_rounded, color: T.textFaint),
              onTap: () => Navigator.push(context, appPageRoute(name: 'PersonDebtPage', builder: (_) => PersonDebtPage(contactId: d.contact.id))),
            ),
        ]),
      ),
    );
  }
}

/// Deudas y préstamos: resumen y una fila por persona (neto: lo que te debe menos lo que le debes).
class DebtsPage extends ConsumerWidget {
  const DebtsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final locale = _locale(context);
    final cur = ref.watch(currentJarProvider)?.baseCurrency ?? 'EUR';
    final list = ref.watch(personDebtsProvider);
    final open = list.where((d) => !d.settled).toList();
    final settled = list.where((d) => d.settled).toList();
    final owed = list.fold(0, (a, d) => a + d.owedToMe), owe = list.fold(0, (a, d) => a + d.iOwe);

    Widget row(PersonDebt d) {
      final color = d.net > 0 ? T.income : (d.net < 0 ? T.expense : T.textDim);
      final both = d.owedToMe != 0 && d.iOwe != 0;
      final sub = d.settled
          ? s.settledUp
          : both
              ? '${s.owesMe(Money.format(d.owedToMe, cur, locale: locale))} · ${s.iOwe(Money.format(d.iOwe, cur, locale: locale))}'
              : (d.net > 0 ? s.owesMe(Money.format(d.net, cur, locale: locale)) : s.iOwe(Money.format(-d.net, cur, locale: locale)));
      final badge = dueBadge(s, d);
      return InkWell(
        onTap: () => Navigator.push(context, appPageRoute(name: 'PersonDebtPage', builder: (_) => PersonDebtPage(contactId: d.contact.id))),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(children: [
            CircleAvatar(
              radius: 20,
              backgroundColor: color.withValues(alpha: 0.16),
              child: Text(d.contact.name.isEmpty ? '?' : d.contact.name.characters.first.toUpperCase(), style: T.tx(16, FontWeight.w800, color)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(d.contact.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tx(15, FontWeight.w700, T.text)),
                Text(d.settled ? sub : '$sub · ${s.debtsCount(d.open.length)}', style: T.tx(12, FontWeight.w500, T.textDim)),
                ?badge,
              ]),
            ),
            const SizedBox(width: 8),
            Text(Money.format(d.net, cur, locale: locale, signed: d.net != 0), style: T.tx(15, FontWeight.w800, color)),
          ]),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text(s.debts, style: T.tx(20, FontWeight.w800, T.text)), backgroundColor: T.bg),
      floatingActionButton: GuideTarget('debts.add', child: FloatingActionButton.extended(
        onPressed: () => Navigator.push(context, appPageRoute(name: 'NewDebtPage', builder: (_) => const NewDebtPage())),
        icon: const Icon(Icons.add_rounded),
        label: Text(s.newDebt),
      )),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 96), children: [
        Panel(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
          child: Row(children: [
            for (final (label, v, color) in [(s.owedToMe, owed, T.income), (s.iOweLabel, owe, T.expense), (s.netLabel, owed - owe, T.text)])
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(label, style: T.tx(13, FontWeight.w500, T.textDim)),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(Money.format(v, cur, locale: locale), style: T.tx(20, FontWeight.w800, color)),
                  ),
                ]),
              ),
          ]),
        ),
        if (list.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 32, 16, 0),
            child: Text(s.debtsEmptyHint, textAlign: TextAlign.center, style: T.tx(14, FontWeight.w500, T.textDim)),
          ),
        if (open.isNotEmpty) ...[
          SectionLabel(s.peopleAndEntities),
          Panel(padding: const EdgeInsets.symmetric(vertical: 4), child: Column(children: [for (final d in open) row(d)])),
        ],
        if (settled.isNotEmpty) ...[
          SectionLabel(s.settledSection),
          Panel(padding: const EdgeInsets.symmetric(vertical: 4), child: Column(children: [for (final d in settled) row(d)])),
        ],
      ]),
    );
  }
}

/// Una persona o entidad: el neto arriba, «Editar persona» y «Nueva deuda» bien a la vista, y cada deuda en su tarjeta
/// (lo que te debe y lo que le debes), con su vencimiento, sus acciones y su historial.
class PersonDebtPage extends ConsumerWidget {
  final String contactId;
  const PersonDebtPage({super.key, required this.contactId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final locale = _locale(context);
    final cur = ref.watch(currentJarProvider)?.baseCurrency ?? 'EUR';
    final d = ref.watch(personDebtsProvider).where((x) => x.contact.id == contactId).firstOrNull;
    if (d == null) return const Scaffold(body: SizedBox.shrink());
    final debts = ref.read(debtsProvider);
    String money(int v) => Money.format(v, cur, locale: locale);
    final color = d.net > 0 ? T.income : (d.net < 0 ? T.expense : T.text);

    Future<void> editPerson() async {
      final v = await askText(context, title: s.editPerson, initial: d.contact.name, hint: s.personName);
      if (v != null && v.trim().isNotEmpty) await debts.renameContact(contactId, v, locale);
    }

    // Por el signo del saldo: un préstamo que me devolvieron de más va con lo que debo.
    final owed = d.open.where((b) => b.balanceMinor > 0).toList();
    final owe = d.open.where((b) => b.balanceMinor < 0).toList();
    return Scaffold(
      appBar: AppBar(title: Text(d.contact.name, style: T.tx(20, FontWeight.w800, T.text)), backgroundColor: T.bg),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
        Panel(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(d.settled ? s.settledUp : (d.net > 0 ? s.owesMe(money(d.net)) : (d.net < 0 ? s.iOwe(money(-d.net)) : s.settledUp)),
                style: T.tx(13, FontWeight.w600, T.textDim)),
            FittedBox(
              alignment: Alignment.centerLeft,
              fit: BoxFit.scaleDown,
              child: Text(money(d.net.abs()), style: T.tx(32, FontWeight.w800, color)),
            ),
            if (d.owedToMe != 0 && d.iOwe != 0)
              Text('${s.owesMe(money(d.owedToMe))} · ${s.iOwe(money(d.iOwe))}', style: T.tx(13, FontWeight.w600, T.textDim)),
            const SizedBox(height: 14),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: editPerson,
                  icon: const Icon(Icons.person_rounded, size: 18),
                  label: Text(s.editPerson, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => Navigator.push(context, appPageRoute(name: 'NewDebtPage', builder: (_) => NewDebtPage(contactName: d.contact.name, lend: d.net >= 0))),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: Text(s.newDebt, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ),
            ]),
          ]),
        ),
        if (owed.isNotEmpty) ...[
          SectionLabel(s.owesMeSection),
          for (final b in owed) Padding(padding: const EdgeInsets.only(bottom: 10), child: DebtCard(debt: b, person: d.contact)),
        ],
        if (owe.isNotEmpty) ...[
          SectionLabel(s.iOweSection),
          for (final b in owe) Padding(padding: const EdgeInsets.only(bottom: 10), child: DebtCard(debt: b, person: d.contact)),
        ],
        if (d.closed.isNotEmpty) ...[
          SectionLabel(s.settledDebts),
          for (final b in d.closed) Padding(padding: const EdgeInsets.only(bottom: 10), child: DebtCard(debt: b, person: d.contact)),
        ],
      ]),
    );
  }
}

/// Una deuda: concepto, lo pendiente, desde cuándo, vencimiento y sus acciones (devolver, añadir, editar, condonar) e
/// historial.
class DebtCard extends ConsumerStatefulWidget {
  final AccountBalance debt;
  final Contact person;
  const DebtCard({super.key, required this.debt, required this.person});
  @override
  ConsumerState<DebtCard> createState() => _DebtCardState();
}

class _DebtCardState extends ConsumerState<DebtCard> {
  bool history = false;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final locale = _locale(context);
    final b = widget.debt;
    final cur = b.account.currency;
    final debts = ref.read(debtsProvider);
    String money(int v) => Money.format(v, cur, locale: locale);
    // Hacia qué lado está ahora (no el tipo de deuda: si me devolvieron de más, lo debo yo).
    final receivable = Debts.owedToMe(b.account, b.balanceMinor);
    final lent = b.account.subtype == 'receivable';
    final pending = b.balanceMinor.abs();
    final color = pending == 0 ? T.textDim : (receivable ? T.income : T.expense);
    final today = dateKey(DateTime.now());

    Future<void> edit() async {
      final r = await showDebtEditSheet(context, concept: b.account.name, due: b.account.dueDate);
      if (r != null) await debts.editDebt(b.account.id, concept: r.concept, dueDate: r.due);
    }

    Future<void> forgive() async {
      final amount = money(pending);
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: T.surf2,
          title: Text(s.forgiveQ(amount), style: T.tx(18, FontWeight.w800, T.text)),
          content: Text(receivable ? s.forgiveOwedBody(amount) : s.forgiveMineBody(amount), style: T.tx(14, FontWeight.w500, T.textDim)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.cancel)),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(s.forgive)),
          ],
        ),
      );
      if (ok == true) await debts.forgive(debt: b.account, date: today, locale: locale);
    }

    return Panel(
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(b.account.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: T.tx(16, FontWeight.w800, T.text)),
              FutureBuilder<String?>(
                key: ValueKey('since-${b.account.id}-${b.balanceMinor}'),
                future: debts.outstandingSince(b.account.id),
                builder: (ctx, snap) {
                  final since = snap.data;
                  if (since == null || pending == 0) return const SizedBox.shrink();
                  final days = DateTime.now().difference(parseDateKey(since)).inDays;
                  return Text(s.pendingSince(_date(s, since), days), style: T.tx(12, FontWeight.w500, T.textDim));
                },
              ),
            ]),
          ),
          const SizedBox(width: 8),
          Text(pending == 0 ? s.settledUp : money(pending), style: T.tx(16, FontWeight.w800, color)),
          IconButton(tooltip: s.editDebt, icon: Icon(Icons.edit_rounded, size: 20, color: T.textDim), onPressed: edit),
        ]),
        if (lent && receivable && pending > 0) _OpportunityCost(account: b.account, pending: pending),
        if (pending > 0 && b.account.dueDate != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(children: [
              Icon(Icons.event_rounded, size: 18, color: b.account.dueDate!.compareTo(today) < 0 ? T.warning : T.textDim),
              const SizedBox(width: 8),
              Text(s.dueOn(_date(s, b.account.dueDate!)),
                  style: T.tx(13, FontWeight.w600, b.account.dueDate!.compareTo(today) < 0 ? T.warning : T.text)),
            ]),
          ),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (pending > 0)
            FilledButton.icon(
              onPressed: () => showRepaySheet(context, ref, b),
              icon: const Icon(Icons.undo_rounded, size: 18),
              label: Text(receivable ? s.theyRepay : s.iRepay, style: T.tx(13, FontWeight.w700)),
            ),
          OutlinedButton.icon(
            onPressed: () => Navigator.push(context,
                appPageRoute(name: 'NewDebtPage', builder: (_) => NewDebtPage(contactName: widget.person.name, lend: lent, intoDebt: b.account))),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: Text(lent ? s.lendMore : s.borrowMore, style: T.tx(13, FontWeight.w700)),
          ),
          if (pending > 0) TextButton(onPressed: forgive, child: Text(s.forgiveRest, style: T.tx(13, FontWeight.w700, T.textDim))),
        ]),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => setState(() => history = !history),
            icon: Icon(history ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 18),
            label: Text(history ? s.hideHistory : s.showHistory, style: T.tx(13, FontWeight.w600)),
          ),
        ),
        if (history) _History(accountIds: [b.account.id]),
      ]),
    );
  }
}

/// Editar una deuda: su concepto y su vencimiento (o quitarlo).
Future<({String concept, String? due})?> showDebtEditSheet(BuildContext context, {required String concept, required String? due}) {
  final s = context.s;
  final ctrl = TextEditingController(text: concept);
  var d = due;
  return showModalBottomSheet<({String concept, String? due})>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(ctx).bottom),
        child: SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(s.editDebt, style: T.tx(18, FontWeight.w800, T.text)),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(labelText: s.debtConcept, hintText: s.debtConceptHint),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.event_rounded, color: T.textDim),
              title: Text(s.dueDateOpt, style: T.tx(12, FontWeight.w500, T.textDim)),
              subtitle: Text(d == null ? s.noDueDate : _date(s, d!), style: T.tx(15, FontWeight.w600, T.text)),
              trailing: d == null ? null : IconButton(tooltip: s.clear, icon: Icon(Icons.close_rounded, color: T.textDim), onPressed: () => set(() => d = null)),
              onTap: () async {
                final now = DateTime.now();
                final p = await showDatePicker(
                    context: ctx, initialDate: d == null ? addDays(now, 30) : parseDateKey(d!), firstDate: DateTime(now.year - 5), lastDate: DateTime(now.year + 10));
                if (p != null) set(() => d = dateKey(p));
              },
            ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, (concept: ctrl.text.trim().isEmpty ? concept : ctrl.text.trim(), due: d)),
              child: Text(s.save),
            ),
          ]),
        ),
      ),
    ),
  );
}

/// Lo que se deja de ganar si lo prestado salió de cuentas remuneradas (informativo).
class _OpportunityCost extends ConsumerWidget {
  final Account account;
  final int pending;
  const _OpportunityCost({required this.account, required this.pending});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final locale = _locale(context);
    return FutureBuilder<(String, double)?>(
      future: ref.read(debtsProvider).opportunitySource(account.id),
      builder: (ctx, snap) {
        final v = snap.data;
        if (v == null) return const SizedBox.shrink();
        final monthly = (pending * v.$2 / 100 / 12).round();
        final rate = '${v.$2.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '').replaceAll('.', locale == 'en' ? '.' : ',')} %';
        return Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(s.opportunityCost(v.$1, Money.format(monthly, account.currency, locale: locale), rate),
              style: T.tx(12, FontWeight.w500, T.textDim)),
        );
      },
    );
  }
}

/// Movimientos de las cuentas de deuda de la persona, del más reciente al más antiguo.
class _History extends ConsumerWidget {
  final List<String> accountIds;
  const _History({required this.accountIds});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.read(repositoryProvider);
    return StreamBuilder<List<List<TxnView>>>(
      stream: _combine([for (final id in accountIds) repo.watchAccountTxns(id)]),
      builder: (ctx, snap) {
        final seen = <String>{};
        final all = [for (final l in snap.data ?? const <List<TxnView>>[]) ...l].where((v) => seen.add(v.txn.id)).toList()
          ..sort((a, b) => b.txn.date.compareTo(a.txn.date));
        if (all.isEmpty) return const SizedBox(height: 40);
        return Panel(padding: const EdgeInsets.symmetric(vertical: 4), child: Column(children: [for (final v in all) SwipeableTxnTile(v)]));
      },
    );
  }

  static Stream<List<List<TxnView>>> _combine(List<Stream<List<TxnView>>> streams) async* {
    if (streams.isEmpty) {
      yield const [];
      return;
    }
    final latest = List<List<TxnView>?>.filled(streams.length, null);
    final controller = StreamController<List<List<TxnView>>>();
    final subs = [
      for (var i = 0; i < streams.length; i++)
        streams[i].listen((v) {
          latest[i] = v;
          if (latest.every((x) => x != null)) controller.add([for (final x in latest) x!]);
        }),
    ];
    controller.onCancel = () {
      for (final s in subs) {
        s.cancel();
      }
    };
    yield* controller.stream;
  }
}

/// Devolver (parcial o total): importe (por defecto, todo lo pendiente), cuenta y fecha.
Future<void> showRepaySheet(BuildContext context, WidgetRef ref, AccountBalance debt) async {
  final accounts = (ref.read(accountsProvider).value ?? const <AccountBalance>[])
      .map((b) => b.account)
      .where((x) => !Debts.isDebt(x) && x.currency == debt.account.currency)
      .toList();
  if (accounts.isEmpty) return;
  // Por defecto, la cuenta de la que salió (o a la que llegó) la deuda; si no, la predeterminada de la hucha.
  final origin = await ref.read(debtsProvider).originAccount(debt.account);
  final def = ref.read(defaultAccountIdProvider);
  final initial = [origin, def].where((id) => accounts.any((a) => a.id == id)).firstOrNull ?? accounts.first.id;
  if (!context.mounted) return;
  final r = await showModalBottomSheet<({int cents, String accountId, DateTime date})>(
    context: context,
    isScrollControlled: true,
    backgroundColor: T.surf1,
    builder: (ctx) => _RepaySheet(debt: debt, accounts: accounts, initialAccountId: initial),
  );
  if (r == null) return;
  await ref.read(debtsProvider).repay(debt: debt.account, accountId: r.accountId, amountMinor: r.cents, date: dateKey(r.date));
}

class _RepaySheet extends StatefulWidget {
  final AccountBalance debt;
  final List<Account> accounts;
  final String initialAccountId;
  const _RepaySheet({required this.debt, required this.accounts, required this.initialAccountId});

  @override
  State<_RepaySheet> createState() => _RepaySheetState();
}

class _RepaySheetState extends State<_RepaySheet> {
  late final amount = TextEditingController();
  late String accountId = widget.initialAccountId;
  DateTime date = DateTime.now();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (amount.text.isEmpty) {
      final en = _locale(context) == 'en';
      amount.text = (widget.debt.balanceMinor.abs() / 100).toStringAsFixed(2).replaceAll('.', en ? '.' : ',');
    }
  }

  @override
  void dispose() {
    amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final receivable = Debts.owedToMe(widget.debt.account, widget.debt.balanceMinor);
    final v = parseUserNumber(amount.text);
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(receivable ? s.theyRepay : s.iRepay, style: T.tx(18, FontWeight.w800, T.text)),
        const SizedBox(height: 8),
        TextField(
          controller: amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: s.debtAmount),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        AccountPickerField(
          label: receivable ? s.repayTo : s.repayFrom,
          value: accountId,
          include: (a) => widget.accounts.any((x) => x.id == a.id),
          onChanged: (v) => setState(() => accountId = v ?? accountId),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.event_rounded, color: T.textDim),
          title: Text(s.shortDate(date), style: T.tx(15, FontWeight.w600, T.text)),
          onTap: () async {
            final p = await showDatePicker(context: context, initialDate: date, firstDate: DateTime(date.year - 5), lastDate: DateTime(date.year + 1));
            if (p != null) setState(() => date = p);
          },
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 52,
          child: FilledButton(
            onPressed: v == null || v <= 0 ? null : () => Navigator.pop(context, (cents: (v * 100).round(), accountId: accountId, date: date)),
            child: Text(s.save_, style: T.tx(16, FontWeight.w800)),
          ),
        ),
      ]),
    );
  }
}

/// Apuntar una deuda: presto o me prestan, persona, importe, cuenta, fecha, fecha límite y nota.
class NewDebtPage extends ConsumerStatefulWidget {
  final String? contactName;
  final bool lend;

  /// Añadir a esta deuda («Prestar más») en vez de crear otra.
  final Account? intoDebt;
  const NewDebtPage({super.key, this.contactName, this.lend = true, this.intoDebt});

  @override
  ConsumerState<NewDebtPage> createState() => _NewDebtPageState();
}

class _NewDebtPageState extends ConsumerState<NewDebtPage> {
  late bool lend = widget.lend;
  late final person = TextEditingController(text: widget.contactName ?? '');
  final amount = TextEditingController();
  final note = TextEditingController();
  final concept = TextEditingController();
  String? accountId;
  DateTime date = DateTime.now();
  DateTime? due;
  bool saving = false;

  /// Cuenta propuesta: al añadir a una deuda, la de la que salió (o a la que llegó); si no, la predeterminada.
  String? _origin;

  String? _defaultIn(List<Account> accounts) {
    final def = ref.read(defaultAccountIdProvider);
    return [_origin, def].where((id) => accounts.any((a) => a.id == id)).firstOrNull ?? accounts.firstOrNull?.id;
  }

  @override
  void initState() {
    super.initState();
    final into = widget.intoDebt;
    if (into != null) {
      ref.read(debtsProvider).originAccount(into).then((id) {
        if (mounted && id != null) setState(() => _origin = id);
      }).catchError((Object _) {});
    }
  }

  @override
  void dispose() {
    person.dispose();
    amount.dispose();
    note.dispose();
    concept.dispose();
    super.dispose();
  }

  Future<void> _save(String jarId, List<Account> accounts) async {
    final v = parseUserNumber(amount.text);
    final acc = accountId ?? _defaultIn(accounts);
    if (v == null || v <= 0 || acc == null || person.text.trim().isEmpty) return;
    setState(() => saving = true);
    final locale = _locale(context);
    final debts = ref.read(debtsProvider);
    final contact = await debts.contactNamed(jarId, person.text);
    final args = (cents: (v * 100).round(), date: dateKey(date), due: due == null ? null : dateKey(due!));
    final into = widget.intoDebt?.id;
    if (lend) {
      await debts.lend(jarId: jarId, contactId: contact, accountId: acc, amountMinor: args.cents, date: args.date,
          locale: locale, note: note.text.trim(), dueDate: args.due, concept: concept.text.trim(), intoDebtId: into);
    } else {
      await debts.borrow(jarId: jarId, contactId: contact, accountId: acc, amountMinor: args.cents, date: args.date,
          locale: locale, note: note.text.trim(), dueDate: args.due, concept: concept.text.trim(), intoDebtId: into);
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final a = context.accent;
    final jar = ref.watch(currentJarProvider);
    final contacts = ref.watch(contactsProvider).value ?? const <Contact>[];
    ref.watch(defaultAccountIdProvider);
    if (jar == null) return const Scaffold(body: SizedBox.shrink());
    final accounts = (ref.watch(accountsProvider).value ?? const <AccountBalance>[])
        .map((b) => b.account)
        .where((x) => !Debts.isDebt(x) && x.currency == jar.baseCurrency)
        .toList();
    final ok = parseUserNumber(amount.text) != null && person.text.trim().isNotEmpty && accounts.isNotEmpty && !saving;
    Future<DateTime?> pick(DateTime initial) {
      final now = DateTime.now();
      return showDatePicker(context: context, initialDate: initial, firstDate: DateTime(now.year - 10), lastDate: DateTime(now.year + 10));
    }

    final into = widget.intoDebt;
    return Scaffold(
      appBar: AppBar(
          title: Text(into != null ? s.addToDebt(into.name) : s.newDebt, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tx(20, FontWeight.w800, T.text)),
          backgroundColor: T.bg),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
        if (into == null) SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: [ButtonSegment(value: true, label: Text(s.iLend)), ButtonSegment(value: false, label: Text(s.iBorrow))],
          selected: {lend},
          onSelectionChanged: (v) => setState(() => lend = v.first),
        ),
        const SizedBox(height: 12),
        Panel(
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.info_outline_rounded, color: a.color, size: 20),
            const SizedBox(width: 10),
            Expanded(child: Text(lend ? s.iLendHint : s.iBorrowHint, style: T.tx(13, FontWeight.w500, T.textDim).copyWith(height: 1.45))),
          ]),
        ),
        const SizedBox(height: 12),
        if (into == null) Autocomplete<String>(
          initialValue: TextEditingValue(text: person.text),
          optionsBuilder: (v) {
            final q = v.text.trim().toLowerCase();
            return contacts.map((c) => c.name).where((n) => q.isEmpty || n.toLowerCase().contains(q));
          },
          onSelected: (v) => setState(() => person.text = v),
          fieldViewBuilder: (ctx, ctrl, focus, onSubmit) => TextField(
            controller: ctrl,
            focusNode: focus,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(labelText: s.person),
            onChanged: (v) => setState(() => person.text = v),
          ),
        ),
        if (into == null) ...[
          const SizedBox(height: 12),
          TextField(
            controller: concept,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(labelText: s.debtConcept, hintText: s.debtConceptHint),
          ),
        ],
        const SizedBox(height: 12),
        TextField(
          controller: amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: s.debtAmount, suffixText: Currencies.symbolOf(jar.baseCurrency)),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        AccountPickerField(
          label: lend ? s.leavesFrom : s.arrivesTo,
          value: accountId ?? _defaultIn(accounts),
          include: (a) => accounts.any((x) => x.id == a.id),
          onChanged: (v) => setState(() => accountId = v),
        ),
        const SizedBox(height: 4),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.today_rounded, color: T.textDim),
          title: Text(s.date, style: T.tx(12, FontWeight.w500, T.textDim)),
          subtitle: Text(s.shortDate(date), style: T.tx(15, FontWeight.w600, T.text)),
          onTap: () async {
            final p = await pick(date);
            if (p != null) setState(() => date = p);
          },
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.event_rounded, color: T.textDim),
          title: Text(s.dueDateOpt, style: T.tx(12, FontWeight.w500, T.textDim)),
          subtitle: Text(due == null ? s.noDueDate : _date(s, dateKey(due!)), style: T.tx(15, FontWeight.w600, T.text)),
          trailing: due == null
              ? null
              : IconButton(tooltip: s.clear, icon: Icon(Icons.close_rounded, color: T.textDim), onPressed: () => setState(() => due = null)),
          onTap: () async {
            final p = await pick(due ?? addDays(date, 30));
            if (p != null) setState(() => due = p);
          },
        ),
        TextField(controller: note, decoration: InputDecoration(labelText: s.noteOpt)),
        const SizedBox(height: 24),
        SizedBox(height: 56, child: FilledButton(onPressed: ok ? () => _save(jar.id, accounts) : null, child: Text(s.save_, style: T.tx(16, FontWeight.w800)))),
      ]),
    );
  }
}
