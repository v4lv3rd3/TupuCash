import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:tupucash_core/tupucash_core.dart' show syncProtocolVersion;

import '../core/debug_log.dart';
import '../data/updates.dart' show appVersion, updateRepo;
import '../l10n/strings.dart';
import '../l10n/sync_strings.dart';
import '../state/perf_provider.dart';
import '../state/providers.dart';
import '../state/sync_provider.dart';
import 'theme.dart';
import 'kit.dart';
import '../platform/deliver_file.dart';
import '../platform/info.dart';

/// Cabecera del registro: versión, sistema y estado de la sincronización (sin la dirección ni el usuario).
Map<String, String> debugLogHeader(WidgetRef ref) {
  final st = ref.read(syncProvider);
  final db = ref.read(repositoryProvider).db;
  return {
    'App': 'TupuCash $appVersion (esquema ${db.schemaVersion}, protocolo $syncProtocolVersion)',
    'Sistema': '$osName $osVersion',
    'Sincronización': st.connected
        ? 'conectada · dispositivo d=${st.session!.node} · última ${st.lastSync?.toIso8601String().substring(0, 19) ?? 'nunca'}'
              '${st.error != null ? ' · error ${st.error!.code}' : ''} · pendientes ${st.pending}'
        : 'no conectada',
    'Generado': DateTime.now().toIso8601String().substring(0, 19),
  };
}

/// El registro de depuración (anónimo) en un fichero, con una cabecera para situarlo.
Future<File> buildDebugLogFile(WidgetRef ref) async => DebugLog.export(await getTemporaryDirectory(), debugLogHeader(ref));

/// «Enviar errores al servidor» (de este dispositivo; sí por defecto).
class SendLogsNotifier extends Notifier<bool> {
  bool _touched = false;

  @override
  bool build() {
    ref
        .read(repositoryProvider)
        .readPrefs()
        .then((p) {
          if (!_touched && ref.mounted) state = p[sendLogsPref] != '0';
        })
        .catchError((Object _) {});
    return true;
  }

  Future<void> set(bool v) async {
    _touched = true;
    state = v;
    await ref
        .read(repositoryProvider)
        .setPref(sendLogsPref, v ? '1' : '0')
        .catchError((Object e, StackTrace st) => DebugLog.error('ajustes', e, st));
  }
}

final sendLogsProvider = NotifierProvider<SendLogsNotifier, bool>(SendLogsNotifier.new);

/// Un aviso nuevo en GitHub con la cabecera y las últimas líneas (la dirección no admite textos muy largos).
Uri githubIssueUri(Map<String, String> header, List<String> lines) {
  final head = [for (final e in header.entries) '${e.key}: ${e.value}'].join('\n');
  var tail = lines;
  String body() => 'Qué estaba haciendo:\n\n\n```\n$head\n\n${tail.join('\n')}\n```';
  while (tail.isNotEmpty && Uri.encodeComponent(body()).length > 6000) {
    tail = tail.sublist(1);
  }
  return Uri.parse('https://github.com/$updateRepo/issues/new')
      .replace(queryParameters: {'title': 'Error en TupuCash $appVersion', 'body': body()});
}

/// Registro de depuración: guardarlo en el móvil (donde elijas, p. ej. Descargas), compartirlo, enviarlo a tu
/// servidor o abrir un aviso en GitHub.
Future<void> showDebugLogSheet(BuildContext context, WidgetRef ref) {
  final s = context.s;
  Widget option(BuildContext ctx, IconData icon, String title, String sub, Future<void> Function() run) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Material(
      color: T.surf2,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () async {
          Navigator.pop(ctx);
          await run();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Icon(icon, color: context.accent.light),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: T.tx(15, FontWeight.w700, T.text)),
                    Text(sub, style: T.tx(12, FontWeight.w500, T.textDim)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  final messenger = ScaffoldMessenger.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(s.debugLogTitle, style: T.tx(18, FontWeight.w800, T.text)),
            const SizedBox(height: 6),
            Text(s.debugLogSub, style: T.tx(12, FontWeight.w500, T.textDim)),
            const SizedBox(height: 14),
            const PerfSwitch(),
            const SizedBox(height: 8),
            option(ctx, Icons.save_alt_rounded, s.debugLogSave, s.debugLogSaveSub, () async {
              // En el navegador, se descarga.
              if (kIsWeb) {
                final (name, text) = await DebugLog.exportText(debugLogHeader(ref));
                return deliverFile(name, Uint8List.fromList(utf8.encode(text)), mime: 'text/plain');
              }
              final f = await buildDebugLogFile(ref);
              final uri = await FilePicker.saveFile(
                fileName: f.uri.pathSegments.last,
                bytes: await f.readAsBytes(),
                dialogTitle: s.debugLogSave,
              );
              if (uri != null) messenger.showSnackBar(notice(s.debugLogSaved, kind: NoticeKind.success));
            }),
            if (!kIsWeb) option(ctx, Icons.ios_share_rounded, s.debugLogShare, s.debugLogShareSub, () async {
              final f = await buildDebugLogFile(ref);
              await SharePlus.instance.share(
                ShareParams(
                  files: [XFile(f.path, mimeType: 'text/plain')],
                  subject: f.uri.pathSegments.last,
                ),
              );
            }),
            if (ref.read(syncProvider).connected)
              option(ctx, Icons.cloud_upload_rounded, s.debugLogServer, s.debugLogServerSub, () async {
                try {
                  await ref.read(syncProvider.notifier).sendLogNow();
                  messenger.showSnackBar(notice(s.debugLogSent, kind: NoticeKind.success));
                } catch (_) {
                  messenger.showSnackBar(notice(s.debugLogNotSent, kind: NoticeKind.error));
                }
              }),
            option(ctx, Icons.bug_report_rounded, s.debugLogGithub, s.debugLogGithubSub, () async {
              final uri = githubIssueUri(debugLogHeader(ref), DebugLog.tail(80));
              await const MethodChannel('tupucash/update')
                  .invokeMethod<bool>('open', {'url': uri.toString()})
                  .catchError((Object _) => false);
            }),
          ],
        ),
      ),
    ),
  );
}

/// «Medir el rendimiento» (24 h; se apaga sola). Dentro del registro de depuración.
class PerfSwitch extends ConsumerWidget {
  const PerfSwitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final st = ref.watch(perfProvider);
    final on = st.until != null;
    final server = ref.watch(syncProvider.select((x) => x.connected));
    return Material(
      color: T.surf2,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: SwitchListTile(
        secondary: Icon(Icons.speed_rounded, color: context.accent.light),
        title: Text(s.perfTitle, style: T.tx(15, FontWeight.w700, T.text)),
        subtitle: Text(on ? s.perfOnSub(st.until!, st.pending, st.sent) : s.perfOffSub(server),
            style: T.tx(12, FontWeight.w500, T.textDim)),
        value: on,
        onChanged: (v) async {
          final messenger = ScaffoldMessenger.maybeOf(context);
          final n = ref.read(perfProvider.notifier);
          v ? await n.start() : await n.stop();
          messenger?.showSnackBar(notice(v ? s.perfStarted : s.perfStopped, kind: NoticeKind.success));
        },
      ),
    );
  }
}
