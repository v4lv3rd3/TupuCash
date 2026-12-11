import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/db.dart';
import '../data/debts.dart';
import '../data/repository.dart' show AccountBalance;
import '../l10n/strings.dart';
import '../state/providers.dart';
import 'balance.dart' show showAccountPicker;
import 'icons.dart';
import 'theme.dart';
import 'widgets.dart';

/// Galería de iconos con buscador. Devuelve la clave elegida.
class IconPickerPage extends StatefulWidget {
  final String? current;
  final Color color;
  const IconPickerPage({super.key, this.current, required this.color});

  static Future<String?> pick(BuildContext context, {String? current, required Color color}) =>
      Navigator.push<String>(context, appPageRoute(name: 'IconPickerPage', builder: (_) => IconPickerPage(current: current, color: color)));

  @override
  State<IconPickerPage> createState() => _IconPickerPageState();
}

class _IconPickerPageState extends State<IconPickerPage> {
  String q = '';

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final lang = Localizations.localeOf(context).languageCode;
    final query = q.trim().toLowerCase();
    final groups = [
      for (final g in iconGallery)
        (g.name(lang), [for (final i in g.icons) if (query.isEmpty || i.words.contains(query) || i.key.contains(query)) i]),
    ].where((g) => g.$2.isNotEmpty).toList();
    Widget cell(GalleryIcon i) {
      final sel = i.key == widget.current;
      return Tooltip(
        message: i.words.split(' ').first,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => Navigator.pop(context, i.key),
          child: Container(
            decoration: BoxDecoration(
              color: widget.color.withValues(alpha: sel ? 0.32 : 0.14),
              borderRadius: BorderRadius.circular(18),
              border: sel ? Border.all(color: widget.color, width: 2) : null,
            ),
            child: Icon(i.icon, color: widget.color, size: 26, fill: 1, semanticLabel: i.words.split(' ').first),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text(s.chooseIcon, style: T.tx(20, FontWeight.w800, T.text)), backgroundColor: T.bg),
      body: CustomScrollView(slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          sliver: SliverToBoxAdapter(
            child: TextField(
              autofocus: false,
              onChanged: (v) => setState(() => q = v),
              decoration: InputDecoration(
                hintText: s.searchIcons,
                prefixIcon: Icon(Icons.search_rounded, color: T.textDim),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(999), borderSide: BorderSide.none),
              ),
            ),
          ),
        ),
        for (final (name, icons) in groups) ...[
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
            sliver: SliverToBoxAdapter(child: Text(name, style: T.tx(13, FontWeight.w700, T.textDim))),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverGrid.count(
              crossAxisCount: 6,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              children: [for (final i in icons) cell(i)],
            ),
          ),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: 32)),
      ]),
    );
  }
}

/// Gestión de categorías: pestañas Gastos/Ingresos, árbol con subcategorías, reordenar, editar.
class CategoriesPage extends ConsumerStatefulWidget {
  const CategoriesPage({super.key});

  @override
  ConsumerState<CategoriesPage> createState() => _CategoriesPageState();
}

class _CategoriesPageState extends ConsumerState<CategoriesPage> {
  String kind = 'expense';

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final a = context.accent;
    final all = ref.watch(allCategoriesProvider).value ?? const <Category>[];
    final usage = ref.watch(categoryUsageProvider).value ?? const <String, int>{};
    final tops = all.where((c) => c.kind == kind && c.parentId == null).toList();
    final repo = ref.read(repositoryProvider);
    final jar = ref.watch(currentJarProvider);

    return Scaffold(
      appBar: AppBar(title: Text(s.categories, style: T.tx(20, FontWeight.w800, T.text)), backgroundColor: T.bg),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final name = await askText(context, title: s.categoryName);
          if (name == null || name.isEmpty || jar == null) return;
          final id = await repo.createCategory(jarId: jar.id, kind: kind, name: name, icon: 'category', color: tops.length % 6);
          if (context.mounted) await showCategorySheet(context, ref, id);
        },
        icon: const Icon(Icons.add_rounded),
        label: Text(s.newCategory, style: T.tx(14, FontWeight.w800)),
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: SizedBox(
            width: double.infinity,
            child: SegmentedButton<String>(
              showSelectedIcon: false,
              style: SegmentedButton.styleFrom(
                selectedBackgroundColor: a.container,
                selectedForegroundColor: a.light,
                foregroundColor: T.textDim,
                side: BorderSide(color: T.outline),
                textStyle: T.tx(14, FontWeight.w700),
              ),
              segments: [ButtonSegment(value: 'expense', label: Text(s.expensesTab)), ButtonSegment(value: 'income', label: Text(s.incomeTab))],
              selected: {kind},
              onSelectionChanged: (v) => setState(() => kind = v.first),
            ),
          ),
        ),
        Expanded(
          child: ReorderableListView(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 96),
            onReorderItem: (from, to) {
              final ids = tops.map((c) => c.id).toList();
              final id = ids.removeAt(from);
              ids.insert(to, id);
              repo.reorderCategories(ids);
            },
            children: [
              for (final c in tops)
                Card(
                  key: ValueKey(c.id),
                  color: T.surf1,
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                  child: ExpansionTile(
                    shape: const Border(),
                    leading: Opacity(opacity: c.archivedAt == null ? 1 : 0.45, child: TonalIcon(c.icon, T.categoryColor(c.color))),
                    title: Text(c.name, style: T.tx(15, FontWeight.w700, c.archivedAt == null ? T.text : T.textFaint)),
                    subtitle: Text(
                      [
                        // Los de la categoría y los de todas sus subcategorías.
                        s.nMovementsShort((usage[c.id] ?? 0) + all.where((x) => x.parentId == c.id).fold<int>(0, (n, x) => n + (usage[x.id] ?? 0))),
                        if (c.archivedAt != null) s.archived,
                      ].join(' · '),
                      style: T.tx(12, FontWeight.w500, T.textDim),
                    ),
                    trailing: IconButton(
                      tooltip: s.editCategory,
                      icon: Icon(Icons.edit_rounded, color: T.textDim),
                      onPressed: () => showCategorySheet(context, ref, c.id),
                    ),
                    children: [
                      for (final sub in all.where((x) => x.parentId == c.id))
                        ListTile(
                          contentPadding: const EdgeInsets.only(left: 32, right: 12),
                          leading: Opacity(opacity: sub.archivedAt == null ? 1 : 0.45, child: TonalIcon(sub.icon, T.categoryColor(sub.color), size: 34, radius: 12)),
                          title: Text(sub.name, style: T.tx(14, FontWeight.w600, sub.archivedAt == null ? T.text : T.textFaint)),
                          subtitle: Text(s.nMovementsShort(usage[sub.id] ?? 0), style: T.tx(12, FontWeight.w500, T.textDim)),
                          trailing: Icon(Icons.chevron_right_rounded, color: T.textFaint),
                          onTap: () => showCategorySheet(context, ref, sub.id),
                        ),
                      ListTile(
                        contentPadding: const EdgeInsets.only(left: 32, right: 12),
                        leading: Icon(Icons.add_rounded, color: a.color),
                        title: Text(s.addSubcategory, style: T.tx(14, FontWeight.w700, a.color)),
                        onTap: () async {
                          final name = await askText(context, title: s.categoryName);
                          if (name == null || name.isEmpty || jar == null) return;
                          await repo.createCategory(jarId: jar.id, kind: kind, name: name, parentId: c.id, icon: c.icon, color: c.color);
                        },
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ]),
    );
  }
}

/// Editar una categoría: nombre, icono (galería), color, dónde está, archivar o borrar.
Future<void> showCategorySheet(BuildContext context, WidgetRef ref, String categoryId) async {
  final s = context.s;
  final repo = ref.read(repositoryProvider);
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => Consumer(builder: (ctx, ref, _) {
      final all = ref.watch(allCategoriesProvider).value ?? const <Category>[];
      final usage = ref.watch(categoryUsageProvider).value ?? const <String, int>{};
      final c = all.where((x) => x.id == categoryId).firstOrNull;
      if (c == null) return const SizedBox(height: 120);
      final color = T.categoryColor(c.color);
      final parent = all.where((x) => x.id == c.parentId).firstOrNull;
      final hasChildren = all.any((x) => x.parentId == c.id);
      final count = usage[c.id] ?? 0;
      return SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(ctx).bottom),
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () async {
                    final key = await IconPickerPage.pick(ctx, current: c.icon, color: color);
                    if (key != null) await repo.updateCategory(c.id, icon: key);
                  },
                  child: TonalIcon(c.icon, color, size: 64, radius: 22),
                ),
                const SizedBox(width: 14),
                Expanded(child: Text(c.name, style: T.tx(22, FontWeight.w800, T.text))),
              ]),
              const SizedBox(height: 12),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.edit_rounded, color: T.textDim),
                title: Text(s.categoryName, style: T.tx(13, FontWeight.w500, T.textDim)),
                subtitle: Text(c.name, style: T.tx(15, FontWeight.w600, T.text)),
                onTap: () async {
                  final v = await askText(ctx, title: s.categoryName, initial: c.name);
                  if (v != null && v.isNotEmpty) await repo.updateCategory(c.id, name: v);
                },
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(iconFor(c.icon), color: color, fill: 1),
                title: Text(s.icon, style: T.tx(13, FontWeight.w500, T.textDim)),
                subtitle: Text(s.chooseIcon, style: T.tx(15, FontWeight.w600, T.text)),
                onTap: () async {
                  final key = await IconPickerPage.pick(ctx, current: c.icon, color: color);
                  if (key != null) await repo.updateCategory(c.id, icon: key);
                },
              ),
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 8),
                child: Text(s.color, style: T.tx(13, FontWeight.w500, T.textDim)),
              ),
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                for (var i = 0; i < T.categoryColors.length; i++)
                  Semantics(
                    button: true,
                    selected: i == c.color,
                    label: '${s.color} ${i + 1}',
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => repo.updateCategory(c.id, color: i),
                      child: Container(
                        width: 40,
                        height: 40,
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: i == c.color ? T.categoryColors[i] : Colors.transparent, width: 2)),
                        child: Container(decoration: BoxDecoration(shape: BoxShape.circle, color: T.categoryColors[i])),
                      ),
                    ),
                  ),
              ]),
              const SizedBox(height: 8),
              // Cuenta que se propone al apuntar con esta categoría (como en Money Pro).
              Builder(builder: (_) {
                final accounts = [for (final b in ref.watch(accountsProvider).value ?? const <AccountBalance>[]) b.account];
                String? nameOf(String? id) => accounts.where((a) => a.id == id).firstOrNull?.name;
                final noneLabel = parent == null ? s.defaultAccountNone : s.defaultAccountParent(parent.name, nameOf(parent.defaultAccountId));
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.account_balance_wallet_rounded, color: T.textDim),
                  title: Text(s.defaultAccount, style: T.tx(13, FontWeight.w500, T.textDim)),
                  subtitle: Text(nameOf(c.defaultAccountId) ?? noneLabel, style: T.tx(15, FontWeight.w600, T.text)),
                  onTap: () async {
                    final r = await showAccountPicker(ctx, ref,
                        title: s.defaultAccount, selected: c.defaultAccountId, noneLabel: noneLabel, noneSub: s.defaultAccountHint,
                        include: (a) => !Debts.isDebt(a) || a.id == c.defaultAccountId);
                    if (r != null) await repo.setCategoryAccount(c.id, r.isEmpty ? null : r);
                  },
                );
              }),
              if (!hasChildren)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.account_tree_rounded, color: T.textDim),
                  title: Text(s.parentCategory, style: T.tx(13, FontWeight.w500, T.textDim)),
                  subtitle: Text(parent?.name ?? s.topLevel, style: T.tx(15, FontWeight.w600, T.text)),
                  onTap: () async {
                    final r = await showOptionsSheet<String>(ctx, title: s.parentCategory, options: [
                      (label: s.topLevel, sub: null, trailing: null, value: '', selected: c.parentId == null),
                      for (final p in all.where((x) => x.kind == c.kind && x.parentId == null && x.id != c.id))
                        (label: p.name, sub: null, trailing: null, value: p.id, selected: p.id == c.parentId),
                    ]);
                    if (r != null) await repo.updateCategory(c.id, parentId: Value(r.isEmpty ? null : r));
                  },
                ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: Icon(Icons.archive_rounded, color: T.textDim),
                title: Text(s.archive, style: T.tx(15, FontWeight.w600, T.text)),
                subtitle: Text(s.archiveHint, style: T.tx(12, FontWeight.w500, T.textDim)),
                value: c.archivedAt != null,
                onChanged: (v) => repo.setCategoryArchived(c.id, v),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(foregroundColor: T.expense, minimumSize: const Size.fromHeight(48)),
                icon: const Icon(Icons.delete_outline_rounded),
                label: Text(s.deleteCategory, style: T.tx(14, FontWeight.w700)),
                onPressed: () async {
                  final excluded = {c.id, ...all.where((x) => x.parentId == c.id).map((x) => x.id)};
                  final target = await showOptionsSheet<String>(ctx, title: s.moveMovementsTo, options: [
                    for (final x in all.where((x) => x.kind == c.kind && !excluded.contains(x.id)))
                      (
                        label: x.parentId == null ? x.name : '${all.where((p) => p.id == x.parentId).firstOrNull?.name ?? ''} › ${x.name}',
                        sub: null,
                        trailing: null,
                        value: x.id,
                        selected: false,
                      ),
                  ]);
                  if (target == null || !ctx.mounted) return;
                  final total = count + all.where((x) => x.parentId == c.id).fold<int>(0, (n, x) => n + (usage[x.id] ?? 0));
                  final ok = await showDialog<bool>(
                    context: ctx,
                    builder: (d) => AlertDialog(
                      backgroundColor: T.surf2,
                      title: Text(s.deleteCategory),
                      content: Text(s.deleteCategoryQ(c.name, total)),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(d, false), child: Text(s.cancel)),
                        FilledButton(
                          style: FilledButton.styleFrom(backgroundColor: T.expense, foregroundColor: T.onExpense),
                          onPressed: () => Navigator.pop(d, true),
                          child: Text(s.yesDelete),
                        ),
                      ],
                    ),
                  );
                  if (ok != true) return;
                  await repo.deleteCategory(c.id, moveToId: target);
                  if (ctx.mounted) Navigator.pop(ctx);
                },
              ),
            ]),
          ),
        ),
      );
    }),
  );
}
