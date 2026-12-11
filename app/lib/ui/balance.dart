import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/money.dart';
import '../data/db.dart';
import '../data/repository.dart';
import '../l10n/strings.dart';
import '../state/providers.dart';
import '../data/debts.dart';
import 'account_page.dart';
import 'debts.dart';
import 'jar_picker.dart';
import 'sync_refresh.dart';
import 'theme.dart';
import 'wide.dart';
import 'accrual.dart';
import 'widgets.dart';
import 'guide.dart';

/// Sección efectiva de cada cuenta: la elegida, o la por defecto de su tipo, o la última.
Map<String, List<AccountBalance>> groupBySection(List<Section> sections, List<AccountBalance> accounts) {
  final byId = {for (final x in sections) x.id: x};
  final byGroup = {for (final x in sections) if (x.groupKey != null) x.groupKey!: x};
  final out = {for (final x in sections) x.id: <AccountBalance>[]};
  for (final b in accounts) {
    final sec = byId[b.account.sectionId] ?? byGroup[b.account.group] ?? (sections.isEmpty ? null : sections.last);
    if (sec != null) out[sec.id]!.add(b);
  }
  return out;
}

const _liabilityGroups = {'credit_card', 'liability'};

/// Color del icono de una cuenta según su tipo (el mismo en Saldo y en los selectores).
Color accountColor(Account ac) =>
    T.categoryColor(switch (ac.group) { 'investment' => 3, 'crypto' => 2, 'asset' => 4, 'credit_card' || 'liability' => 0, _ => 1 });

/// Elegir una cuenta como en Saldo: por secciones, con su icono, color y saldo.
/// Devuelve el id elegido, '' si se eligió la opción [noneLabel], o null si se cerró sin elegir.
Future<String?> showAccountPicker(BuildContext context, WidgetRef ref,
    {required String title, String? selected, String? noneLabel, String? noneSub, bool Function(Account a)? include}) {
  final s = context.s;
  final locale = Localizations.localeOf(context).languageCode;
  final sections = ref.read(sectionsProvider).value ?? const <Section>[];
  final all = (ref.read(accountsProvider).value ?? const <AccountBalance>[])
      .where((b) => (include?.call(b.account) ?? true) && (!b.account.hidden || b.account.id == selected))
      .toList();
  final debts = all.where((b) => Debts.isDebt(b.account)).toList();
  final grouped = groupBySection(sections, all.where((b) => !Debts.isDebt(b.account)).toList());
  final a = context.accent;
  final people = {for (final c in ref.read(contactsProvider).value ?? const <Contact>[]) c.id: c.name};
  Widget row(BuildContext ctx, AccountBalance b) {
    final on = b.account.id == selected;
    // Una deuda se llama por su concepto («Restaurante»): se añade de quién es.
    final who = Debts.isDebt(b.account) ? people[b.account.counterpartyId] : null;
    return Material(
      color: on ? a.container : Colors.transparent,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => Navigator.pop(ctx, b.account.id),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Row(children: [
            TonalIcon(b.account.icon, accountColor(b.account), size: 34, radius: 12),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(b.account.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tx(15, FontWeight.w700, on ? a.light : T.text)),
                if (who != null) Text(who, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tx(12, FontWeight.w500, T.textDim)),
              ]),
            ),
            Text(Money.format(b.balanceMinor, b.account.currency, locale: locale), style: T.tx(13, FontWeight.w600, T.textDim)),
            if (on) Padding(padding: const EdgeInsets.only(left: 6), child: Icon(Icons.check_rounded, size: 18, color: a.light)),
          ]),
        ),
      ),
    );
  }

  Widget label(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(10, 14, 10, 4),
        child: Text(text.toUpperCase(), style: T.tx(11, FontWeight.w800, T.textDim).copyWith(letterSpacing: 0.8)),
      );

  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.85),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(padding: const EdgeInsets.fromLTRB(10, 0, 10, 6), child: Text(title, style: T.tx(18, FontWeight.w800, T.text))),
            Flexible(
              child: GuideTarget('sheet.accounts', child: ListView(shrinkWrap: true, children: [
                if (noneLabel != null)
                  Material(
                    color: selected == null ? a.container : T.surf2,
                    borderRadius: BorderRadius.circular(16),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => Navigator.pop(ctx, ''),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(noneLabel, style: T.tx(15, FontWeight.w700, selected == null ? a.light : T.text)),
                          if (noneSub != null) Text(noneSub, style: T.tx(12, FontWeight.w500, T.textDim)),
                        ]),
                      ),
                    ),
                  ),
                for (final sec in sections)
                  if ((grouped[sec.id] ?? const []).isNotEmpty) ...[
                    label(sec.name),
                    for (final b in grouped[sec.id]!) row(ctx, b),
                  ],
                if (debts.isNotEmpty) ...[
                  label(s.debts),
                  for (final b in debts) row(ctx, b),
                ],
              ])),
            ),
          ]),
        ),
      ),
    ),
  );
}

/// Pantalla «Saldo»: total, secciones (personalizables) con subtotal y cuentas.
class BalancePage extends ConsumerWidget {
  const BalancePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final locale = Localizations.localeOf(context).languageCode;
    final a = context.accent;
    final jar = ref.watch(currentJarProvider);
    final accounts = ref.watch(accountsProvider).value ?? const <AccountBalance>[];
    final sections = ref.watch(sectionsProvider).value ?? const <Section>[];
    final rates = ref.watch(ratesProvider);
    if (jar == null) return const SizedBox.shrink();
    final base = jar.baseCurrency;
    int inBase(AccountBalance b) => baseBalance(b, base, rates);
    final total = accounts.fold(0, (x, b) => x + inBase(b));
    final liab = accounts.where((b) => _liabilityGroups.contains(b.account.group)).fold(0, (x, b) => x + inBase(b));
    // Las deudas no se mezclan con las cuentas: tienen su propio bloque (sí cuentan en el patrimonio).
    final grouped = groupBySection(sections, accounts.where((b) => !Debts.isDebt(b.account)).toList());
    final firstVisible = [for (final sec in sections) ...?grouped[sec.id]].where((b) => !b.account.hidden).firstOrNull?.account.id;

    final list = SafeArea(
      bottom: false,
      child: SyncRefresh(prices: true, child: ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.fromLTRB(16, 12, 16, 24), children: [
        Row(children: [
          Expanded(child: Text(s.balanceTab, style: T.tx(26, FontWeight.w800, T.text).copyWith(letterSpacing: -0.5))),
          const PrivacyButton(),
          TextButton(
            onPressed: () => Navigator.push(context, appPageRoute(name: 'EditSectionsPage', builder: (_) => const EditSectionsPage())),
            child: Text(s.edit, style: T.tx(15, FontWeight.w700, a.color)),
          ),
        ]),
        const SizedBox(height: 6),
        const Align(alignment: Alignment.centerLeft, child: JarChip(maxWidth: 220, tab: 1)),
        const SizedBox(height: 12),
        GuideTarget('bal.net', child: Panel(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, stops: const [0, 0.62], colors: [a.container, T.surf1]),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.netWorth, style: T.tx(13, FontWeight.w500, T.textDim)),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(Money.format(total, base, locale: locale), style: T.tx(34, FontWeight.w800, T.text).copyWith(letterSpacing: -1)),
            ),
            const SizedBox(height: 8),
            Text('${s.assets} ${Money.formatShort(total - liab, base, locale: locale)} · ${s.liabilities} ${Money.formatShort(-liab, base, locale: locale)}',
                style: T.tx(13, FontWeight.w600, T.textDim)),
          ]),
        )),
        // Remuneración: la primera, antes de las secciones, como una cuenta más.
        if (!ref.watch(settingsProvider.select((x) => x.simple))) const RemunerationRow(),
        for (final sec in sections)
          if ((grouped[sec.id] ?? const []).any((b) => !b.account.hidden)) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 20, 6, 8),
              child: Row(children: [
                Expanded(child: Text(sec.name.toUpperCase(), style: T.tx(12, FontWeight.w800, T.textDim).copyWith(letterSpacing: 0.8))),
                Text(Money.format(grouped[sec.id]!.fold(0, (x, b) => x + inBase(b)), base, locale: locale),
                    style: T.tx(13, FontWeight.w700, T.textDim)),
              ]),
            ),
            Panel(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(children: [
                for (final b in grouped[sec.id]!.where((b) => !b.account.hidden))
                  b.account.id == firstVisible ? GuideTarget('bal.account0', child: AccountRow(b, base: base, rates: rates)) : AccountRow(b, base: base, rates: rates),
              ]),
            ),
          ],
        if (!ref.watch(settingsProvider.select((x) => x.simple))) const DebtsCard(),
        const SizedBox(height: 16),
        GuideTarget('bal.newAccount', child: OutlinedButton.icon(
          onPressed: () => showNewAccountSheet(context, ref),
          icon: const Icon(Icons.add_rounded),
          label: Text(s.newAccount, style: T.tx(14, FontWeight.w700)),
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        )),
      ])),
    );
    if (!isWideLayout(context)) return list;
    // Pantalla ancha: las cuentas a la izquierda y la ficha de la elegida a la derecha.
    final selected = ref.watch(selectedAccountProvider);
    final open = accounts.any((b) => b.account.id == selected) ? selected : null;
    return TwoPane(
      list: list,
      detail: open == null ? null : AccountPage(key: ValueKey(open), accountId: open),
      emptyIcon: Icons.account_balance_wallet_outlined,
      emptyText: s.pickAccountToSee,
    );
  }
}

class AccountRow extends ConsumerWidget {
  final AccountBalance b;
  final String base;
  final Map<String, double> rates;
  const AccountRow(this.b, {super.key, required this.base, required this.rates});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locale = Localizations.localeOf(context).languageCode;
    final ac = b.account;
    final color = accountColor(ac);
    // En pantalla ancha la ficha se abre en la columna de la derecha (y la cuenta abierta se marca).
    final wide = isWideLayout(context);
    final selected = wide && ref.watch(selectedAccountProvider) == ac.id;
    return InkWell(
      onTap: () => wide
          ? ref.read(selectedAccountProvider.notifier).set(ac.id)
          : Navigator.push(context, appPageRoute(name: 'AccountPage', builder: (_) => AccountPage(accountId: ac.id))),
      child: Ink(
        color: selected ? context.accent.container.withValues(alpha: 0.5) : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(children: [
            TonalIcon(ac.icon, color),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(ac.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tx(15, FontWeight.w600, T.text)),
                if (ac.description.isNotEmpty)
                  Text(ac.description, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tx(12, FontWeight.w500, T.textDim)),
              ]),
            ),
            const SizedBox(width: 8),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(Money.format(b.balanceMinor, ac.currency, locale: locale),
                  style: T.tx(15, FontWeight.w700, b.balanceMinor < 0 ? T.expense : T.text)),
              if (ac.currency != base)
                Text('≈ ${Money.format(baseBalance(b, base, rates), base, locale: locale)}', style: T.tx(12, FontWeight.w500, T.textDim)),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// «Editar» de Saldo: reordenar, renombrar, crear y borrar secciones; mover cuentas.
class EditSectionsPage extends ConsumerWidget {
  const EditSectionsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final jar = ref.watch(currentJarProvider);
    final sections = ref.watch(sectionsProvider).value ?? const <Section>[];
    final accounts = ref.watch(accountsProvider).value ?? const <AccountBalance>[];
    final repo = ref.read(repositoryProvider);
    // Las deudas no se mezclan con las cuentas: tienen su propio bloque (sí cuentan en el patrimonio).
    final grouped = groupBySection(sections, accounts.where((b) => !Debts.isDebt(b.account)).toList());

    return Scaffold(
      appBar: AppBar(title: Text(s.editSections, style: T.tx(20, FontWeight.w800, T.text)), backgroundColor: T.bg),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final name = await askText(context, title: s.newSection, hint: s.sectionName);
          if (name != null && name.isNotEmpty && jar != null) await repo.createSection(jar.id, name);
        },
        icon: const Icon(Icons.add_rounded),
        label: Text(s.newSection, style: T.tx(14, FontWeight.w800)),
      ),
      body: ReorderableListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
        onReorderItem: (from, to) {
          final ids = sections.map((x) => x.id).toList();
          final id = ids.removeAt(from);
          ids.insert(to, id);
          repo.reorderSections(ids);
        },
        children: [
          for (final sec in sections)
            Card(
              key: ValueKey(sec.id),
              color: T.surf1,
              margin: const EdgeInsets.symmetric(vertical: 4),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              child: ExpansionTile(
                shape: const Border(),
                title: Text(sec.name, style: T.tx(15, FontWeight.w700, T.text)),
                subtitle: Text(s.nAccountsShort(grouped[sec.id]?.length ?? 0), style: T.tx(12, FontWeight.w500, T.textDim)),
                leading: Icon(Icons.drag_indicator_rounded, color: T.textFaint),
                children: [
                  for (final b in grouped[sec.id] ?? const <AccountBalance>[])
                    ListTile(
                      title: Text(b.account.name, style: T.tx(14, FontWeight.w600, b.account.hidden ? T.textFaint : T.text)),
                      trailing: TextButton(
                        onPressed: () => pickSection(context, ref, b.account),
                        child: Text(s.moveTo, style: T.tx(13, FontWeight.w700)),
                      ),
                    ),
                  OverflowBar(alignment: MainAxisAlignment.end, children: [
                    TextButton(
                      onPressed: () async {
                        final name = await askText(context, title: s.rename, initial: sec.name);
                        if (name != null && name.isNotEmpty) await repo.renameSection(sec.id, name);
                      },
                      child: Text(s.rename),
                    ),
                    TextButton(
                      onPressed: () async {
                        final ok = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            backgroundColor: T.surf2,
                            title: Text(s.deleteSection),
                            content: Text(s.deleteSectionHint),
                            actions: [
                              TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.cancel)),
                              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(s.delete)),
                            ],
                          ),
                        );
                        if (ok == true) await repo.deleteSection(sec.id);
                      },
                      child: Text(s.delete, style: TextStyle(color: T.expense)),
                    ),
                  ]),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Elegir la sección de una cuenta («Según su tipo» la devuelve a la por defecto).
Future<void> pickSection(BuildContext context, WidgetRef ref, Account account) async {
  final s = context.s;
  final sections = ref.read(sectionsProvider).value ?? const <Section>[];
  final r = await showOptionsSheet<String>(context, title: s.moveTo, options: [
    (label: s.sectionByType, sub: s.groupLabel(account.group), trailing: null, value: '', selected: account.sectionId == null),
    for (final x in sections) (label: x.name, sub: null, trailing: null, value: x.id, selected: x.id == account.sectionId),
  ]);
  if (r == null) return;
  await ref.read(repositoryProvider).updateAccount(account.id, sectionId: Value(r.isEmpty ? null : r));
}

/// Campo para elegir una cuenta, como en «Apuntar»: la elegida con su icono y color y, al tocar, el selector de cuentas
/// por secciones. [noneLabel]: una opción sin cuenta (p. ej. «Cuenta nueva»), que devuelve null.
class AccountPickerField extends ConsumerWidget {
  final String label;
  final String? value;
  final ValueChanged<String?> onChanged;
  final bool Function(Account a)? include;
  final String? noneLabel, noneSub;
  const AccountPickerField(
      {super.key, required this.label, required this.value, required this.onChanged, this.include, this.noneLabel, this.noneSub});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = (ref.watch(accountsProvider).value ?? const <AccountBalance>[]).map((b) => b.account);
    final acc = accounts.where((a) => a.id == value).firstOrNull;
    return Material(
      color: T.surf2,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () async {
          final r = await showAccountPicker(context, ref, title: label, selected: value, noneLabel: noneLabel, noneSub: noneSub, include: include);
          if (r == null) return;
          onChanged(r.isEmpty ? null : r);
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 7, 10, 7),
          child: Row(children: [
            acc != null
                ? TonalIcon(acc.icon, accountColor(acc), size: 36, radius: 12)
                : Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(color: T.surf3, borderRadius: BorderRadius.circular(12)),
                    child: Icon(Icons.add_rounded, color: T.textDim, size: 20),
                  ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(label, style: T.tx(11, FontWeight.w600, T.textDim)),
                Text(acc?.name ?? noneLabel ?? '—', maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tx(15, FontWeight.w800, T.text)),
              ]),
            ),
            Icon(Icons.expand_more_rounded, color: T.textDim),
          ]),
        ),
      ),
    );
  }
}
