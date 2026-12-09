import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../core/money.dart';
import '../data/db.dart';
import '../data/txn_extras.dart';
import '../l10n/strings.dart';
import '../state/providers.dart';
import 'fund.dart' show parseUserNumber;
import 'theme.dart';
import 'widgets.dart';

/// Carpeta base de los adjuntos (la de documentos de la app).
Future<Directory> attachmentsBase() => getApplicationDocumentsDirectory();

/// Reparto de un gasto o ingreso entre varias categorías.
/// Devuelve null si se cancela, una lista vacía para quitar el reparto o las partes (categoría, céntimos).
Future<List<(String, int)>?> showSplitSheet(BuildContext context, WidgetRef ref,
    {required String kind, required String firstCategoryId, required int totalCents, required String currency, List<(String, int)>? current}) {
  return showModalBottomSheet<List<(String, int)>>(
    context: context,
    isScrollControlled: true,
    backgroundColor: T.surf1,
    builder: (ctx) => _SplitSheet(kind: kind, firstCategoryId: firstCategoryId, totalCents: totalCents, currency: currency, current: current),
  );
}

class _SplitSheet extends ConsumerStatefulWidget {
  final String kind;
  final String firstCategoryId;
  final int totalCents;
  final String currency;
  final List<(String, int)>? current;
  const _SplitSheet({required this.kind, required this.firstCategoryId, required this.totalCents, required this.currency, this.current});

  @override
  ConsumerState<_SplitSheet> createState() => _SplitSheetState();
}

class _SplitSheetState extends ConsumerState<_SplitSheet> {
  late final List<(String, TextEditingController)> rows = [
    for (final (id, cents) in (widget.current ?? const []).skip(1)) (id, TextEditingController(text: _fmt(cents))),
  ];
  late String first = widget.current?.firstOrNull?.$1 ?? widget.firstCategoryId;

  String _fmt(int cents) => (cents / 100).toStringAsFixed(2).replaceAll('.', ',');

  int _cents(TextEditingController c) => ((parseUserNumber(c.text) ?? 0) * 100).round();
  int get _rest => widget.totalCents - rows.fold(0, (a, r) => a + _cents(r.$2));

  @override
  void dispose() {
    for (final r in rows) {
      r.$2.dispose();
    }
    super.dispose();
  }

  Future<String?> _pickCategory(List<Category> cats) async {
    final s = context.s;
    final byId = {for (final c in cats) c.id: c};
    final used = {first, ...rows.map((r) => r.$1)};
    final list = cats.where((c) => c.kind == widget.kind && !used.contains(c.id)).toList()
      ..sort((a, b) => _label(a, byId).toLowerCase().compareTo(_label(b, byId).toLowerCase()));
    return showOptionsSheet<String>(context, title: s.addCategory, options: [
      for (final c in list) (label: _label(c, byId), sub: null, trailing: null, value: c.id, selected: false),
    ]);
  }

  static String _label(Category c, Map<String, Category> byId) => c.parentId == null ? c.name : '${byId[c.parentId]?.name ?? ''} › ${c.name}';

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final locale = Localizations.localeOf(context).languageCode;
    final cats = ref.watch(categoriesProvider).value ?? const <Category>[];
    final byId = {for (final c in cats) c.id: c};
    final rest = _rest;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(s.splitTitle, style: T.tx(18, FontWeight.w800, T.text)),
        const SizedBox(height: 4),
        Text(s.splitHint(Money.format(widget.totalCents, widget.currency, locale: locale)), style: T.tx(13, FontWeight.w500, T.textDim)),
        const SizedBox(height: 10),
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.45),
          child: ListView(shrinkWrap: true, children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(byId[first] == null ? '—' : _label(byId[first]!, byId), style: T.tx(15, FontWeight.w700, T.text)),
              subtitle: Text(s.splitRest, style: T.tx(12, FontWeight.w500, T.textDim)),
              trailing: Text(Money.format(rest, widget.currency, locale: locale), style: T.tx(15, FontWeight.w800, rest < 0 ? T.expense : T.text)),
            ),
            for (var i = 0; i < rows.length; i++)
              Row(children: [
                Expanded(child: Text(byId[rows[i].$1] == null ? '—' : _label(byId[rows[i].$1]!, byId), style: T.tx(15, FontWeight.w600, T.text))),
                SizedBox(
                  width: 110,
                  child: TextField(
                    controller: rows[i].$2,
                    textAlign: TextAlign.end,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(isDense: true, suffixText: Currencies.symbolOf(widget.currency)),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                IconButton(
                  tooltip: s.delete,
                  icon: Icon(Icons.close_rounded, color: T.textDim),
                  onPressed: () => setState(() => rows.removeAt(i).$2.dispose()),
                ),
              ]),
          ]),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () async {
              final id = await _pickCategory(cats);
              if (id != null) setState(() => rows.add((id, TextEditingController())));
            },
            icon: const Icon(Icons.add_rounded),
            label: Text(s.addCategory),
          ),
        ),
        if (rest < 0) Text(s.splitTooMuch, style: T.tx(13, FontWeight.w600, T.expense)),
        const SizedBox(height: 8),
        Row(children: [
          if (widget.current != null)
            TextButton(onPressed: () => Navigator.pop(context, const <(String, int)>[]), child: Text(s.splitRemove)),
          const Spacer(),
          FilledButton(
            onPressed: rest < 0 || rows.isEmpty || rows.any((r) => _cents(r.$2) <= 0) ? null
                : () => Navigator.pop(context, [(first, rest), for (final r in rows) (r.$1, _cents(r.$2))].where((p) => p.$2 > 0).toList()),
            child: Text(s.apply),
          ),
        ]),
      ]),
    );
  }
}

/// Detalles opcionales de un movimiento: beneficiario, etiquetas y fotos (ticket, factura).
class EntryDetails {
  final String payee;
  final Set<String> tagIds;
  final List<File> newFiles;
  const EntryDetails({this.payee = '', this.tagIds = const {}, this.newFiles = const []});
  int get count => (payee.isEmpty ? 0 : 1) + tagIds.length + newFiles.length;
}

Future<EntryDetails?> showDetailsSheet(BuildContext context, WidgetRef ref, EntryDetails current) => showModalBottomSheet<EntryDetails>(
      context: context,
      isScrollControlled: true,
      backgroundColor: T.surf1,
      builder: (ctx) => _DetailsSheet(current),
    );

class _DetailsSheet extends ConsumerStatefulWidget {
  final EntryDetails current;
  const _DetailsSheet(this.current);

  @override
  ConsumerState<_DetailsSheet> createState() => _DetailsSheetState();
}

class _DetailsSheetState extends ConsumerState<_DetailsSheet> {
  late String payee = widget.current.payee;
  late final Set<String> tags = {...widget.current.tagIds};
  late final List<File> files = [...widget.current.newFiles];

  Future<void> _photo(ImageSource src) async {
    final x = await ImagePicker().pickImage(source: src, imageQuality: 80, maxWidth: 2000);
    if (x != null) setState(() => files.add(File(x.path)));
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final payees = ref.watch(payeesProvider).value ?? const <Payee>[];
    final allTags = ref.watch(tagsProvider).value ?? const <Tag>[];
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(s.details, style: T.tx(18, FontWeight.w800, T.text)),
          const SizedBox(height: 10),
          Autocomplete<String>(
            initialValue: TextEditingValue(text: payee),
            optionsBuilder: (v) {
              final q = v.text.trim().toLowerCase();
              return payees.map((p) => p.name).where((n) => q.isNotEmpty && n.toLowerCase().contains(q));
            },
            onSelected: (v) => payee = v,
            fieldViewBuilder: (ctx, ctrl, focus, onSubmit) => TextField(
              controller: ctrl,
              focusNode: focus,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(labelText: s.payee, prefixIcon: const Icon(Icons.storefront_rounded)),
              onChanged: (v) => payee = v,
            ),
          ),
          const SizedBox(height: 16),
          Text(s.tags, style: T.tx(13, FontWeight.w700, T.textDim)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final t in allTags)
              FilterChip(
                label: Text(t.name),
                selected: tags.contains(t.id),
                onSelected: (v) => setState(() => v ? tags.add(t.id) : tags.remove(t.id)),
              ),
            ActionChip(
              avatar: const Icon(Icons.add_rounded, size: 18),
              label: Text(s.newTag),
              onPressed: () async {
                final name = await askText(context, title: s.newTag);
                if (name == null || name.trim().isEmpty) return;
                final id = await ref.read(repositoryProvider).createTag(ref.read(currentJarIdProvider), name);
                if (mounted) setState(() => tags.add(id));
              },
            ),
          ]),
          const SizedBox(height: 16),
          Text(s.attachments, style: T.tx(13, FontWeight.w700, T.textDim)),
          const SizedBox(height: 6),
          if (files.isNotEmpty)
            SizedBox(
              height: 84,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                for (var i = 0; i < files.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Stack(children: [
                      ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.file(files[i], width: 84, height: 84, fit: BoxFit.cover)),
                      Positioned(
                        right: 0,
                        top: 0,
                        child: IconButton(
                          tooltip: s.delete,
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.cancel_rounded, color: Colors.white),
                          onPressed: () => setState(() => files.removeAt(i)),
                        ),
                      ),
                    ]),
                  ),
              ]),
            ),
          // Fotos: solo en el móvil (los adjuntos son ficheros suyos).
          if (!kIsWeb) Row(children: [
            TextButton.icon(onPressed: () => _photo(ImageSource.camera), icon: const Icon(Icons.photo_camera_rounded), label: Text(s.camera)),
            TextButton.icon(onPressed: () => _photo(ImageSource.gallery), icon: const Icon(Icons.photo_library_rounded), label: Text(s.gallery)),
          ]),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: () => Navigator.pop(context, EntryDetails(payee: payee.trim(), tagIds: tags, newFiles: files)),
            child: Text(s.apply),
          ),
        ]),
      ),
    );
  }
}
