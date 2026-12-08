import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../core/ids.dart';
import '../core/money.dart';
import '../data/db.dart';
import '../data/repository.dart';
import '../data/txn_extras.dart';
import '../l10n/strings.dart';
import '../state/providers.dart';
import 'entry_details.dart' show attachmentsBase;
import 'fund.dart' show parseUserNumber;
import 'theme.dart';
import 'txn_actions.dart';
import 'widgets.dart';

/// Buscar movimientos: texto (nota, categoría, cuenta, comercio, etiqueta) o importe, con filtros de tipo y fecha.
class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key});

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  final ctrl = TextEditingController();
  String? kind; // null = todo
  int range = 0; // 0 siempre, 1 este mes, 2 este año
  final tags = <String>{};
  Timer? _debounce;
  Future<List<TxnView>>? results;

  @override
  void initState() {
    super.initState();
    _run();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    ctrl.dispose();
    super.dispose();
  }

  void _run() {
    final now = DateTime.now();
    final from = switch (range) { 1 => dateKey(DateTime(now.year, now.month, 1)), 2 => dateKey(DateTime(now.year, 1, 1)), _ => null };
    final f = ref.read(repositoryProvider).searchTxns(ref.read(currentJarIdProvider), ctrl.text, from: from, kind: kind, tagIds: {...tags});
    if (results == null) {
      results = f; // primera vez (desde initState)
    } else {
      setState(() {
        results = f;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final locale = Localizations.localeOf(context).languageCode;
    final cur = ref.watch(currentJarProvider)?.baseCurrency ?? 'EUR';
    final allTags = ref.watch(tagsProvider).value ?? const <Tag>[];
    Widget choice(String label, bool selected, VoidCallback onTap) => Padding(
          padding: const EdgeInsets.only(right: 6),
          child: ChoiceChip(label: Text(label), selected: selected, showCheckmark: false, onSelected: (_) => onTap()),
        );
    return Scaffold(
      appBar: AppBar(
        backgroundColor: T.bg,
        title: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: InputDecoration(hintText: s.searchHint, border: InputBorder.none, filled: false),
          style: T.tx(16, FontWeight.w600, T.text),
          onChanged: (_) {
            _debounce?.cancel();
            _debounce = Timer(const Duration(milliseconds: 250), _run);
          },
        ),
        actions: [
          if (ctrl.text.isNotEmpty)
            IconButton(tooltip: s.clear, icon: const Icon(Icons.close_rounded), onPressed: () {
              ctrl.clear();
              _run();
            }),
        ],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final (k, label) in [(null, s.allKinds), ('expense', s.expensesKind), ('income', s.incomeKind), ('transfer', s.transfersKind)])
              choice(label, kind == k, () {
                kind = k;
                _run();
              }),
          ]),
        ),
        const SizedBox(height: 6),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final (i, label) in [(0, s.anyTime), (1, s.thisMonth), (2, s.thisYear)])
              choice(label, range == i, () {
                range = i;
                _run();
              }),
            for (final t in allTags)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: FilterChip(
                  label: Text('#${t.name}'),
                  selected: tags.contains(t.id),
                  onSelected: (v) {
                    v ? tags.add(t.id) : tags.remove(t.id);
                    _run();
                  },
                ),
              ),
          ]),
        ),
        const SizedBox(height: 10),
        FutureBuilder<List<TxnView>>(
          future: results,
          builder: (ctx, snap) {
            final list = snap.data;
            if (list == null) return const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()));
            if (list.isEmpty) return Padding(padding: const EdgeInsets.all(40), child: Center(child: Text(s.noData, style: T.tx(14, FontWeight.w500, T.textDim))));
            final total = list.where((v) => v.txn.kind != 'transfer').fold(0, (a, v) => a + v.displayMinor);
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
                child: Row(children: [
                  Expanded(child: Text(s.resultsN(list.length), style: T.tx(13, FontWeight.w700, T.textDim))),
                  Text(Money.format(total, cur, locale: locale, signed: true), style: T.tx(13, FontWeight.w700, T.textDim)),
                ]),
              ),
              Panel(padding: const EdgeInsets.symmetric(vertical: 4), radius: 24, child: Column(children: [for (final v in list) SwipeableTxnTile(v)])),
            ]);
          },
        ),
      ]),
    );
  }
}

/// Papelera: recuperar o borrar para siempre. Lo que lleva más de 30 días se vacía solo.
class TrashPage extends ConsumerWidget {
  const TrashPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final repo = ref.read(repositoryProvider);
    final jarId = ref.watch(currentJarIdProvider);
    return StreamBuilder<List<TxnView>>(
      stream: repo.watchTrash(jarId),
      builder: (ctx, snap) {
        final list = snap.data ?? const <TxnView>[];
        return Scaffold(
          appBar: AppBar(
            backgroundColor: T.bg,
            title: Text(s.trash, style: T.tx(20, FontWeight.w800, T.text)),
            actions: [
              if (list.isNotEmpty)
                TextButton(
                  onPressed: () async {
                    final ok = await confirmTwice(context, title: s.emptyTrashQ, body: s.cantUndo, confirm: s.emptyTrash, body2: s.cantUndo, confirm2: s.deleteForever);
                    if (!ok) return;
                    final base = await attachmentsBase();
                    for (final v in list) {
                      await repo.purgeTxn(v.txn.id, attachmentsBase: base);
                    }
                  },
                  child: Text(s.emptyTrash, style: T.tx(14, FontWeight.w700, T.expense)),
                ),
            ],
          ),
          body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
            Padding(padding: const EdgeInsets.fromLTRB(4, 0, 4, 10), child: Text(s.trashSub, style: T.tx(13, FontWeight.w500, T.textDim))),
            if (list.isEmpty)
              Padding(padding: const EdgeInsets.all(40), child: Center(child: Text(s.trashEmpty, style: T.tx(15, FontWeight.w600, T.textFaint))))
            else
              Panel(
                padding: const EdgeInsets.symmetric(vertical: 4),
                radius: 24,
                child: Column(children: [
                  for (final v in list)
                    TxnTile(v, onTap: () async {
                      final r = await showOptionsSheet<String>(context, title: s.deletedOn(s.shortDate(DateTime.fromMillisecondsSinceEpoch(v.txn.deletedAt!))), options: [
                        (label: s.restore, sub: null, trailing: null, value: 'restore', selected: false),
                        (label: s.deleteForever, sub: s.cantUndo, trailing: null, value: 'purge', selected: false),
                      ], icons: const {'restore': Icons.restore_rounded, 'purge': Icons.delete_forever_rounded}, danger: const {'purge'});
                      if (r == 'restore') {
                        await repo.restoreFromTrash(v.txn.id);
                        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(notice(s.restored, kind: NoticeKind.success));
                      } else if (r == 'purge') {
                        await repo.purgeTxn(v.txn.id, attachmentsBase: await attachmentsBase());
                      }
                    }),
                ]),
              ),
          ]),
        );
      },
    );
  }
}

/// Etiquetas (crear, renombrar, borrar) y beneficiarios (renombrar, borrar).
class TagsPayeesPage extends ConsumerWidget {
  const TagsPayeesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final repo = ref.read(repositoryProvider);
    final jarId = ref.watch(currentJarIdProvider);
    final tags = ref.watch(tagsProvider).value ?? const <Tag>[];
    final payees = ref.watch(payeesProvider).value ?? const <Payee>[];
    Future<void> edit(String title, String initial, Future<void> Function(String) onSave, Future<void> Function() onDelete) async {
      final r = await showOptionsSheet<String>(context, title: initial, options: [
        (label: s.rename, sub: null, trailing: null, value: 'rename', selected: false),
        (label: s.delete, sub: null, trailing: null, value: 'delete', selected: false),
      ], icons: const {'rename': Icons.edit_rounded, 'delete': Icons.delete_outline_rounded}, danger: const {'delete'});
      if (!context.mounted) return;
      if (r == 'rename') {
        final v = await askText(context, title: title, initial: initial);
        if (v != null && v.trim().isNotEmpty) await onSave(v);
      } else if (r == 'delete') {
        await onDelete();
      }
    }

    return Scaffold(
      appBar: AppBar(backgroundColor: T.bg, title: Text(s.tagsAndPayees, style: T.tx(20, FontWeight.w800, T.text))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final v = await askText(context, title: s.newTag);
          if (v != null && v.trim().isNotEmpty) await repo.createTag(jarId, v);
        },
        icon: const Icon(Icons.add_rounded),
        label: Text(s.newTag),
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 96), children: [
        SectionLabel(s.tags),
        Panel(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: tags.isEmpty
              ? Padding(padding: const EdgeInsets.all(16), child: Text(s.noTags, style: T.tx(13, FontWeight.w500, T.textDim)))
              : Column(children: [
                  for (final t in tags)
                    ListTile(
                      leading: Icon(Icons.sell_rounded, color: T.textDim),
                      title: Text(t.name, style: T.tx(15, FontWeight.w600, T.text)),
                      onTap: () => edit(s.rename, t.name, (v) => repo.renameTag(t.id, v), () => repo.deleteTag(t.id)),
                    ),
                ]),
        ),
        SectionLabel(s.payees),
        Panel(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: payees.isEmpty
              ? Padding(padding: const EdgeInsets.all(16), child: Text(s.noPayees, style: T.tx(13, FontWeight.w500, T.textDim)))
              : Column(children: [
                  for (final p in payees)
                    ListTile(
                      leading: Icon(Icons.storefront_rounded, color: T.textDim),
                      title: Text(p.name, style: T.tx(15, FontWeight.w600, T.text)),
                      onTap: () => edit(s.rename, p.name, (v) => repo.renamePayee(p.id, v), () => repo.deletePayee(p.id)),
                    ),
                ]),
        ),
      ]),
    );
  }
}

/// Conciliar una cuenta con el banco: tocar cada movimiento que aparece en el extracto.
class ReconcilePage extends ConsumerStatefulWidget {
  final Account account;
  const ReconcilePage({super.key, required this.account});

  @override
  ConsumerState<ReconcilePage> createState() => _ReconcilePageState();
}

class _ReconcilePageState extends ConsumerState<ReconcilePage> {
  final bank = TextEditingController();

  @override
  void dispose() {
    bank.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final locale = Localizations.localeOf(context).languageCode;
    final repo = ref.read(repositoryProvider);
    final a = widget.account;
    return Scaffold(
      appBar: AppBar(backgroundColor: T.bg, title: Text('${s.reconcile} · ${a.name}', style: T.tx(19, FontWeight.w800, T.text))),
      body: StreamBuilder<int>(
        stream: repo.watchClearedBalance(a.id),
        builder: (ctx, cleared) => StreamBuilder<List<TxnView>>(
          stream: repo.watchAccountTxns(a.id, limit: 400),
          builder: (ctx, snap) {
            final list = (snap.data ?? const <TxnView>[]).where((v) => v.txn.status == 'paid').toList();
            bool isCleared(TxnView v) => v.lines.any((l) => l.accountId == a.id && l.cleared);
            final pending = list.where((v) => !isCleared(v)).toList();
            final done = list.where(isCleared).take(30).toList();
            final c = cleared.data ?? 0;
            final target = parseUserNumber(bank.text);
            final diff = target == null ? null : Money.fromDecimal(target, a.currency) - c;
            Widget row(TxnView v) => CheckboxListTile(
                  value: isCleared(v),
                  onChanged: (x) => repo.setCleared(v.txn.id, a.id, x ?? false),
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(v.txn.note.isNotEmpty ? v.txn.note : (v.category?.name ?? s.transfer), maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: T.tx(14, FontWeight.w600, T.text)),
                  subtitle: Text(s.shortDate(parseDateKey(v.txn.date)), style: T.tx(12, FontWeight.w500, T.textDim)),
                  secondary: Text(
                      Money.format(v.lines.where((l) => l.accountId == a.id).fold(0, (x, l) => x + l.amountMinor), a.currency, locale: locale, signed: true),
                      style: T.tx(14, FontWeight.w700, T.text)),
                );
            return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
              Panel(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(s.clearedBalance, style: T.tx(13, FontWeight.w500, T.textDim)),
                  Text(Money.format(c, a.currency, locale: locale), style: T.tx(28, FontWeight.w800, T.text)),
                  const SizedBox(height: 8),
                  TextField(
                    controller: bank,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                    decoration: InputDecoration(labelText: s.bankBalance, suffixText: Currencies.symbolOf(a.currency)),
                    onChanged: (_) => setState(() {}),
                  ),
                  if (diff != null) ...[
                    const SizedBox(height: 6),
                    Text(diff == 0 ? s.reconcileOk : s.reconcileDiff(Money.format(diff, a.currency, locale: locale, signed: true)),
                        style: T.tx(14, FontWeight.w700, diff == 0 ? T.income : T.warning)),
                  ],
                ]),
              ),
              Padding(padding: const EdgeInsets.fromLTRB(4, 12, 4, 6), child: Text(s.reconcileHint, style: T.tx(13, FontWeight.w500, T.textDim))),
              SectionLabel('${s.unclearedLabel} · ${pending.length}'),
              Panel(padding: const EdgeInsets.symmetric(vertical: 4), child: Column(children: [for (final v in pending) row(v)])),
              if (done.isNotEmpty) ...[
                SectionLabel(s.reconciled),
                Panel(padding: const EdgeInsets.symmetric(vertical: 4), child: Column(children: [for (final v in done) row(v)])),
              ],
            ]);
          },
        ),
      ),
    );
  }
}

/// Fotos y adjuntos de un movimiento: ver, añadir y quitar.
Future<void> showAttachmentsSheet(BuildContext context, WidgetRef ref, TxnView v) async {
  final s = context.s;
  final repo = ref.read(repositoryProvider);
  final base = await attachmentsBase();
  if (!context.mounted) return;
  Future<void> add(ImageSource src) async {
    final x = await ImagePicker().pickImage(source: src, imageQuality: 80, maxWidth: 2000);
    if (x != null) await repo.addAttachment(v.txn.jarId, v.txn.id, File(x.path), base);
  }

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: T.surf1,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
        child: StreamBuilder<List<Attachment>>(
          stream: repo.watchAttachments(v.txn.id),
          builder: (ctx, snap) {
            final list = snap.data ?? const <Attachment>[];
            return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(s.viewAttachments, style: T.tx(18, FontWeight.w800, T.text)),
              const SizedBox(height: 10),
              if (list.isNotEmpty)
                SizedBox(
                  height: 140,
                  child: ListView(scrollDirection: Axis.horizontal, children: [
                    for (final a in list)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: GestureDetector(
                          onTap: () => Navigator.push(ctx, MaterialPageRoute<void>(builder: (_) => _PhotoPage(file: TxnExtras.attachmentFile(base, a)))),
                          onLongPress: () async {
                            final ok = await showOptionsSheet<bool>(ctx, title: a.filename, options: [
                              (label: s.delete, sub: null, trailing: null, value: true, selected: false),
                            ], icons: const {true: Icons.delete_outline_rounded}, danger: const {true});
                            if (ok == true) await repo.deleteAttachment(a.id);
                          },
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Image.file(TxnExtras.attachmentFile(base, a), width: 140, height: 140, fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => Container(width: 140, height: 140, color: T.surf2, child: const Icon(Icons.broken_image_rounded))),
                          ),
                        ),
                      ),
                  ]),
                ),
              Row(children: [
                TextButton.icon(onPressed: () => add(ImageSource.camera), icon: const Icon(Icons.photo_camera_rounded), label: Text(s.camera)),
                TextButton.icon(onPressed: () => add(ImageSource.gallery), icon: const Icon(Icons.photo_library_rounded), label: Text(s.gallery)),
              ]),
            ]);
          },
        ),
      ),
    ),
  );
}

class _PhotoPage extends StatelessWidget {
  final File file;
  const _PhotoPage({required this.file});

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white),
        body: Center(child: InteractiveViewer(maxScale: 6, child: Image.file(file))),
      );
}
