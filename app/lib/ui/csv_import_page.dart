import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../core/money.dart';
import '../data/repository.dart' show AccountBalance;
import '../import/csv.dart';
import '../import/csv_import.dart';
import '../import/bank_formats.dart';
import '../import/monefy_backup.dart';
import '../l10n/strings.dart';
import '../state/providers.dart';
import 'import_page.dart';
import 'jar_picker.dart' show replaceEmptyJar;
import 'money_pro_repair_page.dart';
import 'balance.dart';
import 'theme.dart';
import 'widgets.dart';
import 'guide.dart';

typedef PickFile = Future<(String name, List<int> bytes)?> Function();

Future<(String, List<int>)?> _defaultPick() async {
  final files = await FilePicker.pickFiles(type: FileType.any);
  if (files.isEmpty) return null;
  return (files.first.name, await files.first.readAsBytes());
}

/// Más → Importar: CSV genérico o desde otra app (Money Pro, Monefy).
class ImportPage extends StatelessWidget {
  const ImportPage({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    Widget row(String icon, String title, String sub, Widget page) => ListTile(
          minTileHeight: 64,
          leading: TonalIcon(icon, context.accent.color),
          title: Text(title, style: T.tx(15, FontWeight.w700, T.text)),
          subtitle: Text(sub, style: T.tx(12, FontWeight.w500, T.textDim)),
          trailing: Icon(Icons.chevron_right_rounded, color: T.textFaint),
          onTap: () => Navigator.push(context, appPageRoute(builder: (_) => page)),
        );
    return Scaffold(
      appBar: AppBar(title: Text(s.importTitle, style: T.tx(20, FontWeight.w800, T.text)), backgroundColor: T.bg),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
        GuideTarget('imp.list', child: Panel(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(children: [
            row('receipt', s.csvGeneric, s.csvGenericSub, const CsvImportPage()),
            row('bank', 'OFX / QFX', s.ofxSub, const CsvImportPage(app: 'ofx')),
            row('bank', 'QIF', s.qifSub, const CsvImportPage(app: 'qif')),
          ]),
        )),
        SectionLabel(s.fromOtherApp),
        Panel(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(children: [
            row('savings', 'Money Pro', s.importMoneyProSub, const ImportMoneyProPage()),
            row('chart', 'Monefy', s.monefySub, const CsvImportPage(app: 'monefy')),
            row('coin', 'Bluecoins', s.bluecoinsSub, const CsvImportPage(app: 'bluecoins')),
            row('chart', 'Firefly III', s.fireflySub, const CsvImportPage(app: 'firefly')),
          ]),
        ),
        SectionLabel(s.repairs),
        Panel(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: row('build', s.repairMoneyPro, s.repairMoneyProSub, const RepairMoneyProPage()),
        ),
      ]),
    );
  }
}

enum _Stage { pick, configure, importing, done }

/// Importar un CSV: genérico (se elige qué es cada columna) o de Monefy (formato conocido, hucha nueva).
class CsvImportPage extends ConsumerStatefulWidget {
  /// null = CSV genérico; 'monefy' | 'bluecoins' = formato conocido de esa app (hucha nueva, sin elegir columnas).
  final String? app;
  final PickFile? pickFile; // para tests
  final Directory? tempDir; // para tests
  const CsvImportPage({super.key, this.app, this.pickFile, this.tempDir});

  bool get monefy => app == 'monefy';
  bool get fromApp => app != null;

  /// Extracto del banco en OFX/QIF: filas ya hechas de una cuenta; se elige destino como en el CSV genérico.
  bool get bankFile => app == 'ofx' || app == 'qif';
  String get appName => switch (app) { 'bluecoins' => 'Bluecoins', 'firefly' => 'Firefly III', 'ofx' => 'OFX', 'qif' => 'QIF', _ => 'Monefy' };

  @override
  ConsumerState<CsvImportPage> createState() => _CsvImportPageState();
}

class _CsvImportPageState extends ConsumerState<CsvImportPage> {
  _Stage stage = _Stage.pick;
  String? error;
  String fileName = '';
  CsvTable? table;
  CsvMapping? mapping;
  List<CsvRow>? fixedRows; // formatos de app que ya dan las filas hechas (Bluecoins, copia de Monefy)
  Map<String, (double, String)> openings = const {}; // saldos iniciales (copia de Monefy)
  bool monefyBackup = false;
  String? preset; // nombre de la configuración aplicada
  bool newJar = false;
  String? accountId; // null = cuenta nueva
  final jarName = TextEditingController();
  final accountName = TextEditingController();
  CsvImportResult? result;
  String? removedJar;

  @override
  void initState() {
    super.initState();
    newJar = widget.fromApp && !widget.bankFile;
  }

  @override
  void dispose() {
    jarName.dispose();
    accountName.dispose();
    super.dispose();
  }

  Future<Map<String, dynamic>> _presets() async {
    final raw = (await ref.read(repositoryProvider).readPrefs())['csvPresets'];
    if (raw == null) return {};
    try {
      return (jsonDecode(raw) as Map).cast<String, dynamic>();
    } catch (_) {
      return {};
    }
  }

  Future<void> _pick() async {
    final s = context.s;
    setState(() => error = null);
    final f = await (widget.pickFile ?? _defaultPick)();
    if (f == null) return;
    final text = decodeCsvBytes(f.$2);
    final base = f.$1.replaceAll(RegExp(r'\.[^.]*$'), '');
    if (widget.bankFile || widget.app == 'firefly') {
      final List<CsvRow>? rows;
      String? acct;
      if (widget.app == 'firefly') {
        rows = fireflyRows(text);
      } else {
        final b = widget.app == 'ofx' ? ofxRows(text) : qifRows(text);
        rows = b?.rows;
        acct = b?.accountName;
      }
      if (rows == null || rows.isEmpty) {
        setState(() => error = s.notThisFormat(widget.appName));
        return;
      }
      jarName.text = widget.appName;
      accountName.text = acct ?? base;
      final accounts = ref.read(accountsProvider).value ?? const <AccountBalance>[];
      setState(() {
        fileName = f.$1;
        fixedRows = rows;
        table = const CsvTable(',', []);
        mapping = const CsvMapping(hasHeader: true, roles: [], dateFormat: 'yyyy-MM-dd', decimalComma: false);
        accountId = widget.bankFile ? accounts.where((a) => !a.account.hidden).firstOrNull?.account.id : null;
        stage = _Stage.configure;
      });
      return;
    }
    if (widget.app == 'bluecoins') {
      final rows = bluecoinsRows(text);
      if (rows == null) {
        setState(() => error = s.notBluecoins);
        return;
      }
      jarName.text = 'Bluecoins';
      setState(() {
        fileName = f.$1;
        fixedRows = rows;
        table = const CsvTable(',', []);
        mapping = const CsvMapping(hasHeader: true, roles: [], dateFormat: 'yyyy-MM-dd', decimalComma: false);
        stage = _Stage.configure;
      });
      return;
    }
    if (widget.monefy) {
      // Copia de seguridad de Monefy (cifrada): trae los saldos iniciales. Si no lo es, se lee como CSV.
      if (MonefyBackup.decrypt(f.$2) != null) {
        final b = await MonefyBackup.read(f.$2, tempDir: widget.tempDir ?? await getTemporaryDirectory());
        if (b != null && mounted) {
          jarName.text = 'Monefy';
          setState(() {
            fileName = f.$1;
            fixedRows = b.rows;
            openings = b.openings;
            monefyBackup = true;
            table = const CsvTable(',', []);
            mapping = const CsvMapping(hasHeader: true, roles: [], dateFormat: 'yyyy-MM-dd', decimalComma: false);
            stage = _Stage.configure;
          });
          return;
        }
      }
      final m = monefyMapping(text);
      if (m == null) {
        setState(() => error = s.notMonefy);
        return;
      }
      jarName.text = 'Monefy';
      setState(() {
        fileName = f.$1;
        table = m.$1;
        mapping = m.$2;
        stage = _Stage.configure;
      });
      return;
    }
    final t = parseCsv(text);
    if (t.rows.isEmpty || t.columns < 2) {
      setState(() => error = s.notACsv);
      return;
    }
    var m = guessMapping(t);
    String? used;
    final sig = headerSignature(t);
    for (final e in (await _presets()).entries) {
      final p = (e.value as Map).cast<String, dynamic>();
      if (p['sig'] == sig) {
        m = CsvMapping.fromJson((p['mapping'] as Map).cast<String, dynamic>());
        used = e.key;
        break;
      }
    }
    if (m.roles.length < t.columns) m = m.copyWith(roles: [...m.roles, ...List.filled(t.columns - m.roles.length, ColumnRole.ignore)]);
    jarName.text = base;
    accountName.text = base;
    final accounts = ref.read(accountsProvider).value ?? const <AccountBalance>[];
    if (!mounted) return;
    setState(() {
      fileName = f.$1;
      table = t;
      mapping = m;
      preset = used;
      accountId = accounts.where((a) => !a.account.hidden).firstOrNull?.account.id;
      stage = _Stage.configure;
    });
  }

  Future<void> _savePreset() async {
    final s = context.s;
    final name = await askText(context, title: s.savePreset, hint: s.presetName, initial: preset ?? fileName.replaceAll(RegExp(r'\.[^.]*$'), ''));
    if (name == null || name.isEmpty) return;
    final all = await _presets();
    all[name] = {'sig': headerSignature(table!), 'mapping': mapping!.toJson()};
    await ref.read(repositoryProvider).setPref('csvPresets', jsonEncode(all));
    if (!mounted) return;
    setState(() => preset = name);
    ScaffoldMessenger.of(context).showSnackBar(notice(s.presetSaved, kind: NoticeKind.success));
  }

  Future<void> _import() async {
    final rows = fixedRows ?? applyMapping(table!, mapping!);
    final locale = Localizations.localeOf(context).languageCode;
    final jar = ref.read(currentJarProvider);
    setState(() => stage = _Stage.importing);
    final repo = ref.read(repositoryProvider);
    final hasAccountCol = mapping!.roles.contains(ColumnRole.account);
    final r = await CsvImporter(repo).run(
      rows,
      jarId: newJar ? null : jar?.id,
      newJarName: jarName.text.trim().isEmpty ? 'CSV' : jarName.text.trim(),
      accountId: newJar || hasAccountCol ? null : accountId,
      newAccountName: accountName.text.trim().isEmpty ? 'CSV' : accountName.text.trim(),
      locale: locale,
      baseCurrency: jar?.baseCurrency ?? 'EUR',
      transfersFromCategory: widget.fromApp,
      openings: openings,
    );
    String? removed;
    if (newJar) removed = await replaceEmptyJar(ref, r.jarId);
    if (!mounted) return;
    setState(() {
      result = r;
      removedJar = removed;
      stage = _Stage.done;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    return Scaffold(
      appBar: AppBar(title: Text(widget.fromApp ? widget.appName : s.csvGeneric, style: T.tx(20, FontWeight.w800, T.text)), backgroundColor: T.bg),
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: switch (stage) {
          _Stage.pick => _pickView(s),
          _Stage.configure => _configView(s),
          _Stage.importing => [
              const SizedBox(height: 80),
              const Center(child: CircularProgressIndicator()),
              const SizedBox(height: 16),
              Center(child: Text(s.importing, style: T.tx(15, FontWeight.w600, T.textDim))),
            ],
          _Stage.done => _doneView(s),
        }),
      ),
    );
  }

  List<Widget> _pickView(S s) => [
        Panel(
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.info_outline_rounded, color: T.transfer),
            const SizedBox(width: 12),
            Expanded(
                child: Text(
                    switch (widget.app) {
                      'bluecoins' => s.bluecoinsIntro,
                      'monefy' => s.monefyIntro,
                      'firefly' => s.fireflyIntro,
                      'ofx' || 'qif' => s.ofxIntro,
                      _ => s.csvIntro,
                    },
                    style: T.tx(14, FontWeight.w500, T.text).copyWith(height: 1.45))),
          ]),
        ),
        if (error != null) ...[
          const SizedBox(height: 12),
          Text(error!, style: T.tx(14, FontWeight.w600, T.expense)),
        ],
        const SizedBox(height: 20),
        SizedBox(
          height: 56,
          child: FilledButton.icon(
            onPressed: _pick,
            icon: const Icon(Icons.folder_open_rounded),
            label: Text(widget.monefy ? s.pickMonefyFile : (widget.bankFile ? s.pickAnyFile : s.pickCsvFile), style: T.tx(16, FontWeight.w800)),
          ),
        ),
      ];

  List<Widget> _configView(S s) {
    final t = table!, m = mapping!;
    final locale = Localizations.localeOf(context).languageCode;
    final rows = fixedRows ?? applyMapping(t, m);
    final valid = rows.where((r) => r.isValid).toList();
    final header = m.hasHeader && t.rows.isNotEmpty ? t.rows.first : const <String>[];
    final body = m.hasHeader ? t.rows.skip(1).toList() : t.rows;
    final jar = ref.watch(currentJarProvider);
    final hasAccountCol = m.roles.contains(ColumnRole.account);
    final cur = jar?.baseCurrency ?? 'EUR';
    Widget label(String text) => Padding(padding: const EdgeInsets.fromLTRB(4, 18, 4, 8), child: Text(text, style: T.tx(13, FontWeight.w700, T.textDim)));

    return [
      Text(fileName, style: T.tx(18, FontWeight.w800, T.text), maxLines: 1, overflow: TextOverflow.ellipsis),
      if (preset != null) Text(s.usingPreset(preset!), style: T.tx(13, FontWeight.w600, context.accent.color)),
      if (monefyBackup) Text(s.monefyBackupRead, style: T.tx(13, FontWeight.w600, context.accent.color)),
      if (widget.fromApp)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(s.monefyFound(valid.length, {for (final r in valid) r.account}.length), style: T.tx(14, FontWeight.w600, T.textDim)),
        ),
      if (!widget.fromApp) ...[
        SwitchListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
          title: Text(s.firstRowHeader, style: T.tx(15, FontWeight.w600, T.text)),
          value: m.hasHeader,
          onChanged: (v) => setState(() => mapping = m.copyWith(hasHeader: v)),
        ),
        label(s.columns),
        Panel(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(children: [
            for (var i = 0; i < t.columns; i++)
              ListTile(
                title: Text(i < header.length && header[i].isNotEmpty ? header[i] : s.columnN(i + 1),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tx(14, FontWeight.w700, T.text)),
                subtitle: Text([for (final r in body.take(2)) if (i < r.length) r[i]].join(' · '),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tx(12, FontWeight.w500, T.textDim)),
                trailing: DropdownButton<ColumnRole>(
                  value: m.roles[i],
                  underline: const SizedBox.shrink(),
                  dropdownColor: T.surf2,
                  style: T.tx(13, FontWeight.w700, m.roles[i] == ColumnRole.ignore ? T.textDim : context.accent.color),
                  items: [for (final r in ColumnRole.values) DropdownMenuItem(value: r, child: Text(s.roleLabel(r.name)))],
                  onChanged: (v) {
                    if (v == null) return;
                    final roles = [...m.roles];
                    // Cada papel (salvo «no importar») solo en una columna.
                    if (v != ColumnRole.ignore) {
                      for (var j = 0; j < roles.length; j++) {
                        if (roles[j] == v) roles[j] = ColumnRole.ignore;
                      }
                    }
                    roles[i] = v;
                    setState(() => mapping = m.copyWith(roles: roles));
                  },
                ),
              ),
          ]),
        ),
        label(s.dateFormat),
        Panel(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: DropdownButton<String>(
            isExpanded: true,
            value: m.dateFormat,
            underline: const SizedBox.shrink(),
            dropdownColor: T.surf2,
            style: T.tx(15, FontWeight.w600, T.text),
            items: [for (final f in dateFormats) DropdownMenuItem(value: f, child: Text(f.toLowerCase().replaceAll('yyyy', 'aaaa').replaceAll('yy', 'aa')))],
            onChanged: (v) => v == null ? null : setState(() => mapping = m.copyWith(dateFormat: v)),
          ),
        ),
        label(s.decimals),
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const [ButtonSegment(value: true, label: Text('1.234,56')), ButtonSegment(value: false, label: Text('1,234.56'))],
          selected: {m.decimalComma},
          onSelectionChanged: (v) => setState(() => mapping = m.copyWith(decimalComma: v.first)),
        ),
        SwitchListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
          title: Text(s.invertSign, style: T.tx(15, FontWeight.w600, T.text)),
          value: m.invertSign,
          onChanged: (v) => setState(() => mapping = m.copyWith(invertSign: v)),
        ),
      ],
      // Destino: también para extractos OFX/QIF (una sola cuenta: a cuál va).
      if (!widget.fromApp || widget.bankFile) ...[
        label(s.destination),
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: [
            ButtonSegment(value: false, label: Text(s.currentJarOpt(jar?.name ?? ''), maxLines: 1, overflow: TextOverflow.ellipsis)),
            ButtonSegment(value: true, label: Text(s.newJarOpt)),
          ],
          selected: {newJar},
          onSelectionChanged: (v) => setState(() => newJar = v.first),
        ),
        const SizedBox(height: 10),
        if (newJar) TextField(controller: jarName, decoration: InputDecoration(labelText: s.jarName)),
        if (!hasAccountCol) ...[
          const SizedBox(height: 10),
          if (!newJar)
            AccountPickerField(
              label: s.targetAccount,
              value: accountId,
              noneLabel: s.newAccountOpt,
              onChanged: (v) => setState(() => accountId = v),
            ),
          if (newJar || accountId == null) ...[
            const SizedBox(height: 10),
            TextField(controller: accountName, decoration: InputDecoration(labelText: s.accountName)),
          ],
        ],
      ],
      label(s.preview),
      Text(s.readyRows(valid.length, rows.length - valid.length), style: T.tx(13, FontWeight.w600, T.textDim)),
      const SizedBox(height: 8),
      Panel(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(children: [
          for (final r in valid.take(5))
            ListTile(
              dense: true,
              title: Text(r.note.isNotEmpty ? r.note : (r.category.isNotEmpty ? r.category : '—'),
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tx(14, FontWeight.w600, T.text)),
              subtitle: Text('${s.shortDate(r.date!)} ${r.date!.year}${r.category.isNotEmpty ? ' · ${r.category}' : ''}${r.account.isNotEmpty ? ' · ${r.account}' : ''}',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tx(12, FontWeight.w500, T.textDim)),
              trailing: Text(Money.format(Money.fromDecimal(r.amount!, r.currency.isEmpty ? cur : r.currency), r.currency.isEmpty ? cur : r.currency,
                      locale: locale, signed: true),
                  style: T.tx(14, FontWeight.w800, r.amount! < 0 ? T.text : T.income)),
            ),
        ]),
      ),
      // Bluecoins y la copia de Monefy ya traen las filas hechas: no hay columnas que indicar.
      if (fixedRows == null && !m.isUsable) ...[
        const SizedBox(height: 12),
        Text(s.needDateAmount, style: T.tx(14, FontWeight.w600, T.warning)),
      ],
      const SizedBox(height: 20),
      SizedBox(
        height: 56,
        child: FilledButton(
          onPressed: (fixedRows != null || m.isUsable) && valid.isNotEmpty ? _import : null,
          child: Text(s.importN(valid.length), style: T.tx(16, FontWeight.w800)),
        ),
      ),
      if (!widget.fromApp) ...[
        const SizedBox(height: 8),
        TextButton.icon(onPressed: m.isUsable ? _savePreset : null, icon: const Icon(Icons.bookmark_add_rounded), label: Text(s.savePreset)),
      ],
    ];
  }

  List<Widget> _doneView(S s) {
    final r = result!;
    return [
      const SizedBox(height: 12),
      Icon(Icons.check_circle_rounded, size: 56, color: context.accent.color),
      const SizedBox(height: 12),
      Center(child: Text(s.importDone, style: T.tx(22, FontWeight.w800, T.text))),
      const SizedBox(height: 16),
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(s.csvImported(r.imported, r.transfers), style: T.tx(15, FontWeight.w700, T.text)),
          if (r.duplicates > 0) ...[const SizedBox(height: 6), Text(s.duplicatesSkipped(r.duplicates), style: T.tx(14, FontWeight.w500, T.textDim))],
          if (r.invalid > 0) ...[
            const SizedBox(height: 6),
            Text(s.invalidSkipped(r.invalid), style: T.tx(14, FontWeight.w500, T.warning)),
            for (final row in r.invalidRows)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(s.invalidRowLine(row.line, row.raw.isEmpty ? '—' : row.raw),
                    maxLines: 2, overflow: TextOverflow.ellipsis, style: T.tx(12, FontWeight.w500, T.textDim)),
              ),
          ],
          const SizedBox(height: 6),
          Text(s.createdSummary(r.newAccounts, r.newCategories), style: T.tx(14, FontWeight.w500, T.textDim)),
          if (removedJar != null) ...[const SizedBox(height: 6), Text(s.emptyJarRemoved(removedJar!), style: T.tx(14, FontWeight.w500, T.textDim))],
        ]),
      ),
      if (r.accountIds.isNotEmpty) ...[
        const SizedBox(height: 12),
        ImportedBalances(jarId: r.jarId, accountIds: r.accountIds, app: widget.fromApp ? widget.appName : null),
      ],
      const SizedBox(height: 20),
      SizedBox(
        height: 56,
        child: FilledButton(
          onPressed: () async {
            if (newJar) await ref.read(settingsProvider.notifier).setJar(r.jarId);
            if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
          },
          child: Text(newJar ? s.goToJar : s.done, style: T.tx(16, FontWeight.w800)),
        ),
      ),
    ];
  }
}

/// Tras importar un CSV: el saldo con el que ha quedado cada cuenta. Tocar una permite escribir su saldo real
/// y la diferencia va al saldo inicial (en la fecha de su primer movimiento), porque los CSV no lo traen.
class ImportedBalances extends ConsumerStatefulWidget {
  final String jarId;
  final List<String> accountIds;
  final String? app;
  const ImportedBalances({super.key, required this.jarId, required this.accountIds, this.app});

  @override
  ConsumerState<ImportedBalances> createState() => _ImportedBalancesState();
}

class _ImportedBalancesState extends ConsumerState<ImportedBalances> {
  final fixed = <String>{};

  Future<void> _fix(AccountBalance b) async {
    final s = context.s;
    final locale = Localizations.localeOf(context).languageCode;
    final v = await askText(context,
        title: s.realBalanceOf(b.account.name),
        initial: (b.balanceMinor / 100).toStringAsFixed(2).replaceAll('.', locale == 'en' ? '.' : ','));
    final target = v == null ? null : parseAmount(v, decimalComma: locale == 'en' ? false : null);
    if (target == null) return;
    final diff = Money.fromDecimal(target, b.account.currency) - b.balanceMinor;
    if (diff == 0) return;
    await ref.read(repositoryProvider).adjustOpening(jarId: widget.jarId, accountId: b.account.id, diff: diff, currency: b.account.currency);
    if (mounted) setState(() => fixed.add(b.account.id));
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final locale = Localizations.localeOf(context).languageCode;
    final repo = ref.read(repositoryProvider);
    return StreamBuilder<List<AccountBalance>>(
      stream: repo.watchAccounts(widget.jarId),
      builder: (ctx, snap) {
        final list = [for (final id in widget.accountIds) ...?snap.data?.where((b) => b.account.id == id)];
        if (list.isEmpty) return const SizedBox.shrink();
        return Panel(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(s.checkBalances, style: T.tx(16, FontWeight.w800, T.text)),
            const SizedBox(height: 4),
            Text(s.checkBalancesHint(widget.app), style: T.tx(13, FontWeight.w500, T.textDim).copyWith(height: 1.4)),
            const SizedBox(height: 6),
            for (final b in list)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(b.account.name, style: T.tx(15, FontWeight.w600, T.text)),
                subtitle: fixed.contains(b.account.id)
                    ? Text(s.openingFixed, style: T.tx(12, FontWeight.w600, T.income))
                    : (b.balanceMinor < 0 && b.account.group == 'available'
                        ? Text(s.maybeMissingOpening, style: T.tx(12, FontWeight.w600, T.warning))
                        : null),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(Money.format(b.balanceMinor, b.account.currency, locale: locale),
                      style: T.tx(15, FontWeight.w700, b.balanceMinor < 0 ? T.expense : T.text)),
                  const SizedBox(width: 4),
                  Icon(Icons.edit_rounded, size: 18, color: T.textDim),
                ]),
                onTap: () => _fix(b),
              ),
          ]),
        );
      },
    );
  }
}
