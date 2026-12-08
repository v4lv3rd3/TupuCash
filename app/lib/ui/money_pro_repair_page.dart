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
import 'theme.dart';
import 'widgets.dart';

/// Reparar una hucha importada de Money Pro con una versión anterior a la 0.8.3: quita los movimientos que eran
/// plantillas de programados y lo que los compensaba, sin tocar lo apuntado después.
class RepairMoneyProPage extends ConsumerStatefulWidget {
  final Future<List<int>?> Function()? pickBytes; // para tests
  final Directory? tempDir;
  const RepairMoneyProPage({super.key, this.pickBytes, this.tempDir});

  @override
  ConsumerState<RepairMoneyProPage> createState() => _RepairMoneyProPageState();
}

class _RepairMoneyProPageState extends ConsumerState<RepairMoneyProPage> {
  bool busy = false;
  MoneyProRepair? plan;
  bool done = false;
  String? error;

  Future<List<int>?> _defaultPick() async => (await pickFileBytes(context))?.$2;

  Future<void> _pick() async {
    final s = context.s;
    final bytes = await (widget.pickBytes ?? _defaultPick)();
    if (bytes == null) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final b = await MoneyProBackup.parse(bytes is Uint8List ? bytes : Uint8List.fromList(bytes), tempDir: widget.tempDir ?? await getTemporaryDirectory());
      final jar = ref.read(currentJarIdProvider);
      final p = await MoneyProRepairer(ref.read(repositoryProvider)).plan(jar, b);
      if (mounted) setState(() => plan = p);
    } on FormatException {
      if (mounted) setState(() => error = s.notMoneyPro);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _apply() async {
    setState(() => busy = true);
    await MoneyProRepairer(ref.read(repositoryProvider)).apply(plan!);
    await ref.read(investmentsProvider).refreshAll().catchError((Object _) {});
    if (mounted) {
      setState(() {
        busy = false;
        done = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final locale = Localizations.localeOf(context).languageCode;
    final jar = ref.watch(currentJarProvider);
    final p = plan;
    return Scaffold(
      appBar: AppBar(title: Text(s.repairMoneyPro, style: T.tx(20, FontWeight.w800, T.text)), backgroundColor: T.bg),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
        Panel(
          child: Text(s.repairMoneyProIntro(jar?.name ?? ''), style: T.tx(14, FontWeight.w500, T.text).copyWith(height: 1.45)),
        ),
        const SizedBox(height: 16),
        if (error != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(error!, style: T.tx(14, FontWeight.w600, T.expense))),
        if (busy) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
        if (!busy && p == null)
          SizedBox(
            height: 56,
            child: FilledButton.icon(onPressed: _pick, icon: const Icon(Icons.folder_open_rounded), label: Text(s.pickMoneyProFile, style: T.tx(16, FontWeight.w800))),
          ),
        if (!busy && p != null && !done) ...[
          if (p.isEmpty)
            Panel(child: Text(s.repairNothing, style: T.tx(15, FontWeight.w600, T.income)))
          else ...[
            Panel(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(s.repairFound(p.txnIds.length), style: T.tx(15, FontWeight.w700, T.text)),
                const SizedBox(height: 6),
                for (final e in p.byAccount.entries)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(children: [
                      Expanded(child: Text(e.key, style: T.tx(14, FontWeight.w600, T.text))),
                      Text(Money.format(-e.value, jar?.baseCurrency ?? 'EUR', locale: locale, signed: true), style: T.tx(14, FontWeight.w700, T.textDim)),
                    ]),
                  ),
                const SizedBox(height: 6),
                Text(p.adjustmentIds.isEmpty && p.openingFix.isEmpty ? s.repairNoCompensation : s.repairCompensation,
                    style: T.tx(13, FontWeight.w500, T.textDim).copyWith(height: 1.4)),
              ]),
            ),
            const SizedBox(height: 16),
            SizedBox(height: 56, child: FilledButton(onPressed: _apply, child: Text(s.repairDo, style: T.tx(16, FontWeight.w800)))),
          ],
        ],
        if (done) Panel(child: Text(s.repairDone, style: T.tx(15, FontWeight.w600, T.income))),
      ]),
    );
  }
}
