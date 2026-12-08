import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../core/ids.dart';
import '../data/repository.dart';
import '../data/auto_backup.dart';
import '../data/backup.dart';
import '../data/exporters.dart';
import '../l10n/strings.dart';
import '../state/providers.dart';
import 'theme.dart';
import 'widgets.dart';
import 'guide.dart';

const _channel = MethodChannel('tupucash/backup');

/// Copias automáticas de este móvil: carpeta interna de la app y, si se eligió, el fichero externo (Drive…).
Future<AutoBackup> autoBackupFor(Repository repo) async => AutoBackup(
      repo,
      Directory('${(await getApplicationSupportDirectory()).path}/backups'),
      writeExternal: (uri, path) async {
        await _channel.invokeMethod<bool>('write', {'uri': uri, 'path': path});
      },
    );

/// Hace una copia (.tupucash: todos los datos y los ajustes) y abre «Compartir» para guardarla o enviarla.
Future<void> shareFullBackup(WidgetRef ref) async {
  final repo = ref.read(repositoryProvider);
  final f = await Backup(repo.db).exportTo(await getTemporaryDirectory());
  await repo.setPref('lastBackup', dateKey(DateTime.now()));
  await SharePlus.instance.share(ShareParams(files: [XFile(f.path, mimeType: 'application/octet-stream')], subject: f.uri.pathSegments.last));
}

/// Copia de seguridad: guardar en el móvil, compartir y recuperar.
class BackupPage extends ConsumerStatefulWidget {
  /// Para tests: elegir el fichero a recuperar sin el selector del sistema.
  final Future<String?> Function()? pickPath;
  const BackupPage({super.key, this.pickPath});

  @override
  ConsumerState<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends ConsumerState<BackupPage> {
  bool busy = false;
  String? last;

  @override
  void initState() {
    super.initState();
    ref.read(repositoryProvider).readPrefs().then((p) {
      if (mounted) setState(() => last = p['lastBackup']);
    });
  }

  Future<File> _make() async {
    final repo = ref.read(repositoryProvider);
    final f = await Backup(repo.db).exportTo(await getTemporaryDirectory());
    final today = dateKey(DateTime.now());
    await repo.setPref('lastBackup', today);
    if (mounted) setState(() => last = today);
    return f;
  }

  Future<void> _run(Future<void> Function() job) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await job();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _save() => _run(() async {
        final s = context.s;
        final messenger = ScaffoldMessenger.of(context);
        final f = await _make();
        final uri = await FilePicker.saveFile(fileName: f.uri.pathSegments.last, bytes: await f.readAsBytes(), dialogTitle: s.backupExport);
        if (uri != null) messenger.showSnackBar(notice(s.backupSaved, kind: NoticeKind.success));
      });

  Future<void> _share() => _run(() async {
        final f = await _make();
        await SharePlus.instance.share(ShareParams(files: [XFile(f.path, mimeType: 'application/octet-stream')], subject: f.uri.pathSegments.last));
      });

  Future<String?> _defaultPick() async {
    final files = await FilePicker.pickFiles(type: FileType.any);
    if (files.isEmpty) return null;
    // Se copia a un fichero propio: el del selector puede no tener ruta o desaparecer.
    final bytes = await files.first.readAsBytes();
    final tmp = File('${(await getTemporaryDirectory()).path}/elegida.${Backup.extension}');
    await tmp.writeAsBytes(bytes);
    return tmp.path;
  }

  Future<void> _restore() => _run(() async {
        final path = await (widget.pickPath ?? _defaultPick)();
        if (path == null || !mounted) return;
        await _restorePath(path);
      });

  Future<void> _restorePath(String path) async {
        final s = context.s;
        final messenger = ScaffoldMessenger.of(context);
        final repo = ref.read(repositoryProvider);
        try {
          Backup.inspect(path, currentSchema: repo.db.schemaVersion);
        } on BackupException catch (e) {
          messenger.showSnackBar(notice(e.kind == 'tooNew' ? s.backupTooNew : s.backupInvalid, kind: NoticeKind.error));
          return;
        }
        // Datos y ajustes (lo normal al pasar a otro móvil) o solo los datos.
        final what = await showOptionsSheet<bool>(context, title: s.restoreWhat, options: [
          (label: s.restoreAll, sub: s.restoreAllSub, trailing: null, value: true, selected: true),
          (label: s.restoreDataOnly, sub: s.restoreDataOnlySub, trailing: null, value: false, selected: false),
        ]);
        if (what == null || !mounted) return;
        final ok = await confirmTwice(context,
            title: s.backupRestoreQ(path.split('/').last),
            body: s.backupRestoreBody,
            confirm: s.backupRestoreOk,
            body2: s.cantUndo,
            confirm2: s.backupRestoreOk);
        if (!ok) return;
        final info = await Backup(repo.db).restore(path, await getTemporaryDirectory(), settings: what);
        if (what) {
          // Con sus ajustes: tema, idioma, hucha en uso… se aplican ya.
          await ref.read(settingsProvider.notifier).reloadFromPrefs();
        } else {
          // La hucha en uso puede no existir en la copia: se pasa a la primera.
          final jars = await repo.watchJars().first;
          if (jars.isNotEmpty) await ref.read(settingsProvider.notifier).setJar(jars.first.id);
        }
        await repo.recurring.runAll();
        messenger.showSnackBar(notice(s.backupRestored(info.jars, info.txns), kind: NoticeKind.success));
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    Widget tile(IconData icon, String title, String sub, VoidCallback onTap) => ListTile(
          minTileHeight: 64,
          leading: Icon(icon, color: context.accent.color),
          title: Text(title, style: T.tx(15, FontWeight.w700, T.text)),
          subtitle: Text(sub, style: T.tx(12, FontWeight.w500, T.textDim)),
          onTap: busy ? null : onTap,
        );
    return Scaffold(
      appBar: AppBar(title: Text(s.backupTitle, style: T.tx(20, FontWeight.w800, T.text)), backgroundColor: T.bg),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
          child: Text(last == null ? s.backupNever : s.backupLast(s.shortDate(parseDateKey(last!))),
              style: T.tx(13, FontWeight.w600, last == null ? T.warning : T.textDim)),
        ),
        Panel(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(children: [
            tile(Icons.save_alt_rounded, s.backupExport, s.backupExportSub, _save),
            tile(Icons.share_rounded, s.backupShare, s.backupShareSub, _share),
          ]),
        ),
        const SizedBox(height: 12),
        Panel(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: tile(Icons.settings_backup_restore_rounded, s.backupRestore, s.backupRestoreSub, _restore),
        ),
        SectionLabel(s.autoBackup),
        _AutoBackupPanel(onRestore: (path) => _run(() => _restorePath(path))),
        const SizedBox(height: 12),
        Panel(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: tile(Icons.archive_rounded, s.exportAll, s.exportAllSub, () => _run(() async {
                final repo = ref.read(repositoryProvider);
                final f = await exportAll(repo.db, await getTemporaryDirectory(), attachmentsBase: await getApplicationDocumentsDirectory());
                await SharePlus.instance.share(ShareParams(files: [XFile(f.path, mimeType: 'application/zip')], subject: f.uri.pathSegments.last));
              })),
        ),
        if (busy) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
      ]),
    );
  }
}

class _AutoBackupPanel extends ConsumerStatefulWidget {
  final void Function(String path) onRestore;
  const _AutoBackupPanel({required this.onRestore});

  @override
  ConsumerState<_AutoBackupPanel> createState() => _AutoBackupPanelState();
}

class _AutoBackupPanelState extends ConsumerState<_AutoBackupPanel> {
  ({int internalHours, int externalDays, String? externalUri, int? lastInternal, int? lastExternal})? st;
  String? externalName;
  List<File> copies = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = ref.read(repositoryProvider);
    AutoBackup? ab;
    try {
      ab = await autoBackupFor(repo);
    } catch (_) {} // sin carpeta de la app (tests): solo los ajustes
    final x = await (ab ?? AutoBackup(repo, Directory.systemTemp)).settings();
    final list = ab == null ? const <File>[] : await ab.internalCopies();
    String? name;
    if (x.externalUri != null) {
      try {
        name = await _channel.invokeMethod<String>('name', {'uri': x.externalUri});
      } catch (_) {}
    }
    if (mounted) {
      setState(() {
        st = x;
        copies = list;
        externalName = name ?? x.externalUri;
      });
    }
  }

  String _when(int? ms) {
    final s = context.s;
    if (ms == null) return s.never;
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${s.shortDate(d)} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final repo = ref.read(repositoryProvider);
    final x = st;
    if (x == null) return const SizedBox(height: 60);
    Widget dropdown(int value, List<int> options, String Function(int) label, ValueChanged<int> onChanged) => DropdownButton<int>(
          value: options.contains(value) ? value : options.first,
          dropdownColor: T.surf2,
          underline: const SizedBox.shrink(),
          items: [for (final o in options) DropdownMenuItem(value: o, child: Text(label(o)))],
          onChanged: (v) => v == null ? null : onChanged(v),
        );
    return Panel(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        GuideTarget('bk.auto', child: ListTile(
          leading: Icon(Icons.phone_android_rounded, color: T.textDim),
          title: Text(s.autoBackupInternal, style: T.tx(15, FontWeight.w600, T.text)),
          subtitle: Text(s.lastCopy(_when(x.lastInternal)), style: T.tx(12, FontWeight.w500, T.textDim)),
          trailing: dropdown(x.internalHours, const [0, 6, 12, 24, 48, 168], s.everyHours, (v) async {
            await repo.setPref('autoBackupHours', '$v');
            await _load();
          }),
        )),
        GuideTarget('bk.external', child: ListTile(
          leading: Icon(Icons.cloud_upload_rounded, color: T.textDim),
          title: Text(s.autoBackupExternal, style: T.tx(15, FontWeight.w600, T.text)),
          subtitle: Text(x.externalUri == null ? s.autoBackupExternalHint : '${externalName ?? ''} · ${s.lastCopy(_when(x.lastExternal))}',
              maxLines: 2, overflow: TextOverflow.ellipsis, style: T.tx(12, FontWeight.w500, T.textDim)),
          trailing: x.externalUri == null
              ? null
              : dropdown(x.externalDays, const [0, 1, 3, 7, 14, 30], s.everyDays, (v) async {
                  await repo.setPref('extBackupDays', '$v');
                  await _load();
                }),
          onTap: () async {
            try {
              final uri = await _channel.invokeMethod<String>('pickTarget', {'name': 'TupuCash-auto.${Backup.extension}'});
              if (uri == null) return;
              await repo.setPref('extBackupUri', uri);
              await repo.setPref('lastExtBackup', '');
              await (await autoBackupFor(repo)).runIfDue();
            } catch (_) {}
            await _load();
          },
        )),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
          child: Text(s.autoBackupNote, style: T.tx(12, FontWeight.w500, T.textDim)),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () async {
              await (await autoBackupFor(repo)).runIfDue(force: true);
              await _load();
            },
            icon: const Icon(Icons.backup_rounded),
            label: Text(s.backupNow),
          ),
        ),
        if (copies.isNotEmpty) ...[
          Divider(height: 1, color: T.surf3),
          for (final f in copies)
            ListTile(
              dense: true,
              leading: Icon(Icons.history_rounded, color: T.textDim),
              title: Text(f.uri.pathSegments.last, style: T.tx(13, FontWeight.w600, T.text)),
              trailing: TextButton(onPressed: () => widget.onRestore(f.path), child: Text(s.backupRestoreOk)),
            ),
        ],
      ]),
    );
  }
}
