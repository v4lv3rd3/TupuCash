import 'dart:io';

import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../data/updates.dart';
import '../l10n/strings.dart';
import '../state/providers.dart';
import 'theme.dart';
import 'widgets.dart';

const _channel = MethodChannel('tupucash/update');

/// Aviso en Hoy cuando hay una versión nueva: «Actualizar» o «Ahora no» (no vuelve a salir para esa versión).
class UpdateBanner extends ConsumerWidget {
  const UpdateBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = ref.watch(updateProvider);
    if (r == null) return const SizedBox.shrink();
    final s = context.s;
    final a = context.accent;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Panel(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.system_update_rounded, color: a.color),
            const SizedBox(width: 10),
            Expanded(child: Text(s.updateAvailable(r.version), style: T.tx(15, FontWeight.w800, T.text))),
          ]),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            TextButton(onPressed: () => ref.read(updateProvider.notifier).skip(), child: Text(s.notNow)),
            const SizedBox(width: 4),
            FilledButton(onPressed: () => showUpdateSheet(context, r), child: Text(s.updateNow)),
          ]),
        ]),
      ),
    );
  }
}

/// Novedades de la versión, descarga con progreso y el instalador de Android.
Future<void> showUpdateSheet(BuildContext context, AppRelease r) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _UpdateSheet(release: r),
    );

class _UpdateSheet extends StatefulWidget {
  final AppRelease release;
  const _UpdateSheet({required this.release});

  @override
  State<_UpdateSheet> createState() => _UpdateSheetState();
}

class _UpdateSheetState extends State<_UpdateSheet> {
  double? progress;
  String? message;
  bool busy = false;

  Future<void> _update() async {
    final s = context.s;
    setState(() {
      busy = true;
      message = null;
      progress = 0;
    });
    try {
      final abis = (await _channel.invokeListMethod<String>('abis')) ?? const <String>[];
      final apk = widget.release.apkFor(abis);
      if (apk == null) throw StateError('sin APK');
      final dir = Directory('${(await getTemporaryDirectory()).path}/updates');
      // Se comprueba que lo descargado es exactamente lo publicado (SHA-256) antes de instalarlo.
      final sha = await Updates.expectedSha256(widget.release, apk);
      final file = await Updates.download(apk, dir, sha256: sha, onProgress: (p) {
        if (mounted) setState(() => progress = p);
      });
      if (!mounted) return;
      setState(() => message = s.updateInstalling);
      final r = await _channel.invokeMethod<String>('install', {'path': file.path});
      if (mounted && r == 'permission') setState(() => message = s.updateNeedsPermission);
    } on UpdateIntegrityException {
      if (mounted) setState(() => message = s.updateCorrupt);
    } catch (_) {
      if (mounted) setState(() => message = s.updateFailed);
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          progress = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final r = widget.release;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(s.updateAvailable(r.version), style: T.tx(20, FontWeight.w800, T.text)),
            const SizedBox(height: 4),
            Text('${s.currentVersion(appVersion)} · ${s.updateDataSafe}', style: T.tx(13, FontWeight.w500, T.textDim)),
            const SizedBox(height: 12),
            if (r.notes.trim().isNotEmpty) ...[
              // Las notas suelen empezar con su propio título («Novedades»): solo se pone si no lo traen.
              if (!r.notes.trimLeft().startsWith('#')) ...[
                Text(s.whatsNew, style: T.tx(14, FontWeight.w800, T.text)),
                const SizedBox(height: 6),
              ],
              Flexible(
                child: SingleChildScrollView(
                  child: Text(_plain(r.notes), style: T.tx(13.5, FontWeight.w500, T.textDim).copyWith(height: 1.45)),
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (progress != null) ...[
              LinearProgressIndicator(value: progress, minHeight: 6, borderRadius: BorderRadius.circular(99)),
              const SizedBox(height: 6),
              Text(s.updateDownloading(((progress ?? 0) * 100).round()), style: T.tx(13, FontWeight.w600, T.textDim)),
              const SizedBox(height: 8),
            ],
            if (message != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(message!, style: T.tx(13.5, FontWeight.w600, T.text))),
            Row(children: [
              TextButton(
                onPressed: () => _channel.invokeMethod('open', {'url': r.pageUrl}).catchError((Object _) => null),
                child: Text(s.openReleasePage),
              ),
              const Spacer(),
              FilledButton.icon(
                onPressed: busy ? null : _update,
                icon: const Icon(Icons.system_update_rounded),
                label: Text(s.updateNow),
              ),
            ]),
          ]),
        ),
      ),
    );
  }

  /// Las notas vienen en Markdown: se muestran como texto sencillo.
  static String _plain(String md) => md
      .replaceAll(RegExp(r'^#+\s*', multiLine: true), '')
      .replaceAll('**', '')
      .replaceAll('`', '')
      .replaceAll(RegExp(r'^\s*-\s+', multiLine: true), '• ')
      .trim();
}

/// Ajustes → Actualizaciones: cada cuánto buscar, «Buscar ahora» y la versión instalada.
class UpdatesPanel extends ConsumerStatefulWidget {
  const UpdatesPanel({super.key});

  @override
  ConsumerState<UpdatesPanel> createState() => _UpdatesPanelState();
}

class _UpdatesPanelState extends ConsumerState<UpdatesPanel> {
  UpdateEvery? every;
  bool checking = false;
  String? result;

  @override
  void initState() {
    super.initState();
    ref.read(repositoryProvider).readPrefs().then((p) {
      if (mounted) setState(() => every = updateEveryOf(p['updateEvery']));
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final available = ref.watch(updateProvider);
    final e = every;
    return Panel(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ListTile(
          leading: Icon(Icons.update_rounded, color: T.textDim),
          title: Text(s.updatesEvery, style: T.tx(15, FontWeight.w600, T.text)),
          subtitle: Text(s.updatesEverySub, style: T.tx(12, FontWeight.w500, T.textDim)),
        ),
        if (e != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              for (final v in UpdateEvery.values)
                ChoiceChip(
                  label: Text(s.updateEveryLabel(v.name)),
                  selected: v == e,
                  onSelected: (_) async {
                    await ref.read(repositoryProvider).setPref('updateEvery', v.name);
                    setState(() => every = v);
                  },
                ),
            ]),
          ),
        ListTile(
          leading: Icon(Icons.system_update_rounded, color: T.textDim),
          title: Text(s.checkNow, style: T.tx(15, FontWeight.w600, T.text)),
          subtitle: Text(result ?? s.currentVersion(appVersion), style: T.tx(12, FontWeight.w500, T.textDim)),
          trailing: checking ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)) : null,
          onTap: checking
              ? null
              : () async {
                  setState(() => checking = true);
                  final ok = await ref.read(updateProvider.notifier).check(force: true);
                  if (!mounted) return;
                  final r = ref.read(updateProvider);
                  setState(() {
                    checking = false;
                    result = !ok ? s.updateCheckFailed : (r == null ? s.upToDate : s.updateAvailable(r.version));
                  });
                  if (r != null && context.mounted) await showUpdateSheet(context, r);
                },
        ),
        if (available != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: FilledButton.icon(
              onPressed: () => showUpdateSheet(context, available),
              icon: const Icon(Icons.system_update_rounded),
              label: Text('${s.updateNow} · ${available.version}'),
            ),
          ),
      ]),
    );
  }
}

/// Actualizaciones de la app (desde Más): buscar versión nueva, cada cuánto e instalarla.
class UpdatesPage extends StatelessWidget {
  const UpdatesPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(context.s.updates, style: T.tx(20, FontWeight.w800, T.text)), backgroundColor: T.bg),
        body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: const [UpdatesPanel()]),
      );
}
