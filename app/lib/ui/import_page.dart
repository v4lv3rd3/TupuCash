import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../core/money.dart';
import '../import/money_pro.dart';
import '../import/money_pro_import.dart';
import '../l10n/strings.dart';
import 'pick_file.dart';
import '../state/providers.dart';
import 'jar_picker.dart' show replaceEmptyJar;
import 'theme.dart';
import 'widgets.dart';

/// Importar una copia `.back` de Money Pro en una hucha nueva (SPEC §13).
class ImportMoneyProPage extends ConsumerStatefulWidget {
  /// Para tests: lector del fichero sin pasar por el selector del sistema.
  final Future<List<int>?> Function()? pickBytes;
  final Directory? tempDir;
  const ImportMoneyProPage({super.key, this.pickBytes, this.tempDir});

  @override
  ConsumerState<ImportMoneyProPage> createState() => _ImportMoneyProPageState();
}

enum _Stage { pick, reading, preview, importing, done }

class _ImportMoneyProPageState extends ConsumerState<ImportMoneyProPage> {
  _Stage stage = _Stage.pick;
  MoneyProBackup? backup;
  ImportResult? result;
  bool skipUnused = true;
  bool adjusted = false;
  String? error;
  String? removedJar; // hucha vacía que se quitó al importar

  Future<List<int>?> _defaultPick() async => (await pickFileBytes(context))?.$2;

  Future<void> _pick() async {
    final s = context.s;
    setState(() => error = null);
    final bytes = await (widget.pickBytes ?? _defaultPick)();
    if (bytes == null) return;
    setState(() => stage = _Stage.reading);
    try {
      final tmp = widget.tempDir ?? await getTemporaryDirectory();
      final b = await MoneyProBackup.parse(bytes is Uint8List ? bytes : Uint8List.fromList(bytes), tempDir: tmp);
      if (!mounted) return;
      setState(() {
        backup = b;
        stage = _Stage.preview;
      });
    } on FormatException {
      setState(() {
        stage = _Stage.pick;
        error = s.notABackup;
      });
    } catch (e) {
      setState(() {
        stage = _Stage.pick;
        error = '${s.notABackup}\n$e';
      });
    }
  }

  Future<void> _import() async {
    final b = backup!;
    final locale = Localizations.localeOf(context).languageCode;
    setState(() => stage = _Stage.importing);
    final repo = ref.read(repositoryProvider);
    final jars = ref.read(jarsProvider).value ?? const [];
    var name = b.profileName;
    if (jars.any((j) => j.name == name)) name = '$name (Money Pro)';
    final r = await MoneyProImporter(repo).run(b, ImportOptions(jarName: name, locale: locale, skipUnusedCategories: skipUnused));
    final removed = await replaceEmptyJar(ref, r.jarId);
    if (!mounted) return;
    setState(() {
      removedJar = removed;
      result = r;
      stage = _Stage.done;
    });
  }

  Future<void> _adjust() async {
    final r = result!;
    final repo = ref.read(repositoryProvider);
    final accounts = await repo.watchAccounts(r.jarId).first;
    for (final m in r.mismatches) {
      final acc = accounts.where((a) => a.account.name == m.account).firstOrNull;
      if (acc == null) continue;
      // Se corrige el saldo inicial: el saldo final cuadra y no aparece ningún «ajuste» en los movimientos.
      await repo.adjustOpening(
        jarId: r.jarId, accountId: acc.account.id, diff: m.expectedMinor - acc.balanceMinor, currency: acc.account.currency,
      );
    }
    if (mounted) setState(() => adjusted = true);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    return Scaffold(
      appBar: AppBar(title: Text(s.importMoneyPro, style: T.tx(20, FontWeight.w800, T.text)), backgroundColor: T.bg),
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: switch (stage) {
          _Stage.pick => _pickView(s),
          _Stage.reading => _busy(s.reading),
          _Stage.preview => _previewView(s),
          _Stage.importing => _busy(s.importing),
          _Stage.done => _doneView(s),
        }),
      ),
    );
  }

  List<Widget> _busy(String text) => [
        const SizedBox(height: 80),
        const Center(child: CircularProgressIndicator()),
        const SizedBox(height: 16),
        Center(child: Text(text, style: T.tx(15, FontWeight.w600, T.textDim))),
      ];

  List<Widget> _pickView(S s) => [
        Panel(
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.info_outline_rounded, color: T.transfer),
            const SizedBox(width: 12),
            Expanded(child: Text(s.importIntro, style: T.tx(14, FontWeight.w500, T.text).copyWith(height: 1.45))),
          ]),
        ),
        const SizedBox(height: 12),
        Text(s.intoNewJar, style: T.tx(13, FontWeight.w500, T.textDim)),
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
            label: Text(s.pickBackFile, style: T.tx(16, FontWeight.w800)),
          ),
        ),
      ];

  List<Widget> _previewView(S s) {
    final b = backup!;
    final locale = Localizations.localeOf(context).languageCode;
    final used = b.usedCategoryIds;
    final unused = b.categories.where((c) => !used.contains(c.id)).length;
    final first = b.firstDate, last = b.lastDate;
    Widget item(IconData icon, String text, {Color? color}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            Icon(icon, size: 20, color: color ?? T.textDim),
            const SizedBox(width: 12),
            Expanded(child: Text(text, style: T.tx(15, FontWeight.w600, color ?? T.text))),
          ]),
        );
    return [
      Text(b.profileName, style: T.tx(26, FontWeight.w800, T.text)),
      const SizedBox(height: 4),
      Text(s.willImport, style: T.tx(14, FontWeight.w500, T.textDim)),
      const SizedBox(height: 12),
      Panel(
        child: Column(children: [
          item(Icons.account_balance_wallet_rounded, s.nAccounts(b.accounts.length)),
          item(Icons.category_rounded, s.nCategories(b.categories.length, unused)),
          item(Icons.receipt_long_rounded,
              '${s.nMovements(b.transactions.length)}${first == null ? '' : ' · ${s.period(s.shortDate(first), '${s.shortDate(last!)} ${last.year}')}'}'),
          if (b.attachments > 0) item(Icons.photo_rounded, s.nPhotos(b.attachments), color: T.textDim),
          if (b.unsupported > 0) item(Icons.warning_amber_rounded, s.nUnsupported(b.unsupported), color: T.warning),
        ]),
      ),
      const SizedBox(height: 12),
      Panel(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(children: [
          for (final a in b.accounts)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(children: [
                Expanded(child: Text(a.name, style: T.tx(14, FontWeight.w600, T.text))),
                Text(Money.format(Money.fromDecimal(a.storedBalance, a.currency), a.currency, locale: locale),
                    style: T.tx(14, FontWeight.w700, T.textDim)),
              ]),
            ),
        ]),
      ),
      const SizedBox(height: 12),
      SwitchListTile(
        value: skipUnused,
        onChanged: (v) => setState(() => skipUnused = v),
        title: Text(s.skipUnused, style: T.tx(15, FontWeight.w600, T.text)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      ),
      Text(s.intoNewJar, style: T.tx(13, FontWeight.w500, T.textDim)),
      const SizedBox(height: 20),
      SizedBox(
        height: 56,
        child: FilledButton(onPressed: _import, child: Text(s.doImport, style: T.tx(16, FontWeight.w800))),
      ),
    ];
  }

  List<Widget> _doneView(S s) {
    final r = result!;
    final locale = Localizations.localeOf(context).languageCode;
    return [
      const SizedBox(height: 12),
      Icon(Icons.check_circle_rounded, size: 56, color: context.accent.color),
      const SizedBox(height: 12),
      Center(child: Text(s.importDone, style: T.tx(22, FontWeight.w800, T.text))),
      const SizedBox(height: 6),
      Center(child: Text(s.importedSummary(r.accounts, r.categories, r.transactions), style: T.tx(14, FontWeight.w500, T.textDim))),
      if (removedJar != null) ...[
        const SizedBox(height: 8),
        Center(child: Text(s.emptyJarRemoved(removedJar!), textAlign: TextAlign.center, style: T.tx(13, FontWeight.w500, T.textDim))),
      ],
      const SizedBox(height: 20),
      if (r.mismatches.isEmpty || adjusted)
        Panel(child: Text(adjusted ? s.adjusted : s.balancesOk, style: T.tx(15, FontWeight.w600, T.income)))
      else
        Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.balancesDiffer, style: T.tx(15, FontWeight.w700, T.warning)),
            const SizedBox(height: 10),
            for (final m in r.mismatches)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  Expanded(child: Text(m.account, style: T.tx(14, FontWeight.w700, T.text))),
                  Text('Money Pro ${Money.format(m.expectedMinor, m.currency, locale: locale)}\n'
                      'TupuCash ${Money.format(m.actualMinor, m.currency, locale: locale)}',
                      textAlign: TextAlign.end, style: T.tx(13, FontWeight.w600, T.textDim)),
                ]),
              ),
            const SizedBox(height: 10),
            Text(s.balancesDifferHint, style: T.tx(13, FontWeight.w500, T.textDim)),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: OutlinedButton(onPressed: _adjust, child: Text(s.adjustToMoneyPro, style: T.tx(14, FontWeight.w700))),
            ),
          ]),
        ),
      const SizedBox(height: 20),
      SizedBox(
        height: 56,
        child: FilledButton(
          onPressed: () async {
            await ref.read(settingsProvider.notifier).setJar(r.jarId);
            if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
          },
          child: Text(s.goToJar, style: T.tx(16, FontWeight.w800)),
        ),
      ),
    ];
  }
}
