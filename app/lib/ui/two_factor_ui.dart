import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/strings.dart';
import '../l10n/sync_strings.dart';
import '../state/sync_provider.dart';
import '../sync/sync_api.dart';
import 'kit.dart';
import 'qr_view.dart';
import 'theme.dart';

/// El código de la verificación en dos pasos al entrar (6 cifras de la app de códigos o uno de recuperación).
Future<String?> askOtp(BuildContext context, {String? error}) {
  final s = context.s;
  final ctrl = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: T.surf2,
      title: Text(s.tfTitle, style: T.tx(18, FontWeight.w800, T.text)),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(s.tfOtpAsk, style: T.tx(13, FontWeight.w500, T.textDim)),
        const SizedBox(height: 12),
        TextField(
          controller: ctrl,
          autofocus: true,
          autofillHints: const [AutofillHints.oneTimeCode],
          inputFormatters: [LengthLimitingTextInputFormatter(16)],
          textCapitalization: TextCapitalization.characters,
          decoration: InputDecoration(labelText: s.tfCode, errorText: error),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.cancel)),
        FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: Text(s.syncContinue)),
      ],
    ),
  );
}

/// Ajustes → Seguridad: activar o quitar la verificación en dos pasos de la cuenta del servidor.
class TwoFactorTile extends ConsumerWidget {
  const TwoFactorTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final connected = ref.watch(syncProvider.select((x) => x.connected));
    final sec = ref.watch(accountSecurityProvider);
    final on = sec?.twoFactor ?? false;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 18),
      leading: Icon(on ? Icons.verified_user_rounded : Icons.shield_outlined, color: on ? context.accent.color : T.textDim),
      title: Text(s.tfTitle, style: T.tx(15, FontWeight.w600, T.text)),
      subtitle: Text(!connected ? s.tfNeedsServer : (on ? s.tfOn : s.tfOff), style: T.tx(12, FontWeight.w500, T.textDim)),
      trailing: !connected || sec == null
          ? null
          : TextButton(
              onPressed: () => on ? disableTwoFactor(context, ref) : enableTwoFactor(context, ref),
              child: Text(on ? s.tfDisable : s.tfEnable),
            ),
    );
  }
}

Future<SyncApi?> _api(WidgetRef ref) async {
  final session = ref.read(syncProvider).session;
  if (session == null) return null;
  return (await session.reachableApi()).api;
}

void _error(BuildContext context, Object e) {
  if (!context.mounted) return;
  final s = context.s;
  ScaffoldMessenger.of(context).showSnackBar(notice(e is SyncError ? s.syncError(e) : '$e', kind: NoticeKind.error));
}

/// Activar: contraseña → QR y clave (o abrir la app de códigos en este móvil) → el código de ahora → los códigos de
/// recuperación, una sola vez.
Future<void> enableTwoFactor(BuildContext context, WidgetRef ref) async {
  final s = context.s;
  final password = await askText(context, title: s.tfTitle, label: s.tfPasswordAsk, ok: s.syncContinue, obscure: true,
      autofill: const [AutofillHints.password]);
  if (password == null || password.isEmpty || !context.mounted) return;
  try {
    final api = await _api(ref);
    if (api == null) return;
    final setup = await api.twoFactorSetup(password);
    final secret = setup['secret'] as String, uri = setup['uri'] as String;
    if (!context.mounted) return;
    final codes = await showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _SetupSheet(api: api, secret: secret, uri: uri),
    );
    if (codes == null || !context.mounted) return;
    await showRecoveryCodes(context, codes);
    await ref.read(syncProvider.notifier).refreshAccess();
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(notice(s.tfEnabled, kind: NoticeKind.success));
  } catch (e) {
    if (context.mounted) _error(context, e);
  }
}

class _SetupSheet extends StatefulWidget {
  final SyncApi api;
  final String secret, uri;
  const _SetupSheet({required this.api, required this.secret, required this.uri});

  @override
  State<_SetupSheet> createState() => _SetupSheetState();
}

class _SetupSheetState extends State<_SetupSheet> {
  final code = TextEditingController();
  String? error;
  bool busy = false;

  Future<void> _confirm() async {
    final s = context.s;
    if (busy || code.text.trim().isEmpty) return;
    setState(() => (busy = true, error = null));
    try {
      final r = await widget.api.twoFactorEnable(code.text.trim());
      if (mounted) Navigator.pop(context, (r['recoveryCodes'] as List).cast<String>());
    } on SyncError catch (e) {
      if (mounted) setState(() => (busy = false, error = s.syncError(e)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final grouped = [for (var i = 0; i < widget.secret.length; i += 4) widget.secret.substring(i, (i + 4).clamp(0, widget.secret.length))].join(' ');
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(s.tfTitle, style: T.tx(18, FontWeight.w800, T.text)),
          const SizedBox(height: 8),
          Text(s.tfScan, style: T.tx(13, FontWeight.w500, T.textDim)),
          const SizedBox(height: 14),
          Center(child: QrView(widget.uri)),
          if (!kIsWeb) ...[
            const SizedBox(height: 10),
            // En el propio móvil no se puede escanear la pantalla: se abre la app de códigos con la cuenta.
            OutlinedButton.icon(
              onPressed: () => launchUrl(Uri.parse(widget.uri), mode: LaunchMode.externalApplication),
              icon: const Icon(Icons.open_in_new_rounded),
              label: Text(s.tfOpenApp),
            ),
          ],
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: SelectableText('${s.tfKey}: $grouped', style: T.tx(13, FontWeight.w700, T.text))),
            IconButton(
              tooltip: s.tfCopy,
              icon: const Icon(Icons.copy_rounded, size: 20),
              onPressed: () => Clipboard.setData(ClipboardData(text: widget.secret)),
            ),
          ]),
          const SizedBox(height: 12),
          Text(s.tfConfirmCode, style: T.tx(13, FontWeight.w600, T.text)),
          const SizedBox(height: 6),
          TextField(
            controller: code,
            keyboardType: TextInputType.number,
            autofillHints: const [AutofillHints.oneTimeCode],
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
            decoration: InputDecoration(labelText: s.tfCode, errorText: error),
            onSubmitted: (_) => _confirm(),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: busy ? null : _confirm,
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            child: Text(s.tfEnable),
          ),
        ]),
      ),
    );
  }
}

/// Los códigos de recuperación, una sola vez, para copiarlos.
Future<void> showRecoveryCodes(BuildContext context, List<String> codes) {
  final s = context.s;
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      backgroundColor: T.surf2,
      title: Text(s.tfRecoveryTitle, style: T.tx(18, FontWeight.w800, T.text)),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(s.tfRecoverySub, style: T.tx(13, FontWeight.w500, T.textDim)),
          const SizedBox(height: 12),
          SelectableText(codes.join('\n'), style: T.tx(16, FontWeight.w700, T.text).copyWith(fontFamily: 'monospace', height: 1.6)),
        ]),
      ),
      actions: [
        TextButton(
          onPressed: () {
            Clipboard.setData(ClipboardData(text: codes.join('\n')));
            ScaffoldMessenger.of(ctx).showSnackBar(notice(s.tfCopied, kind: NoticeKind.success));
          },
          child: Text(s.tfCopy),
        ),
        FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(s.tfDone)),
      ],
    ),
  );
}

/// Quitarla: contraseña y un código (o uno de recuperación).
Future<void> disableTwoFactor(BuildContext context, WidgetRef ref) async {
  final s = context.s;
  final password = await askText(context, title: s.tfTitle, label: s.tfPasswordAsk, ok: s.syncContinue, obscure: true,
      autofill: const [AutofillHints.password]);
  if (password == null || password.isEmpty || !context.mounted) return;
  final otp = await askOtp(context);
  if (otp == null || otp.isEmpty || !context.mounted) return;
  try {
    final api = await _api(ref);
    if (api == null) return;
    await api.twoFactorDisable(password, otp);
    await ref.read(syncProvider.notifier).refreshAccess();
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(notice(s.tfDisabled, kind: NoticeKind.success));
  } catch (e) {
    if (context.mounted) _error(context, e);
  }
}

/// A un administrador sin verificación en dos pasos (que no haya dicho «ahora no»): se le ofrece activarla.
Future<void> offerTwoFactorToAdmin(BuildContext context, WidgetRef ref) async {
  final sec = ref.read(accountSecurityProvider);
  if (sec == null || !sec.isAdmin || sec.twoFactor || sec.skipped) return;
  final s = context.s;
  final yes = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: T.surf2,
      title: Text(s.tfTitle, style: T.tx(18, FontWeight.w800, T.text)),
      content: Text(s.tfAdminOffer, style: T.tx(14, FontWeight.w500, T.textDim)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.tfNotNow)),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(s.tfEnable)),
      ],
    ),
  );
  if (!context.mounted || yes == null) return;
  if (yes) return enableTwoFactor(context, ref);
  try {
    await (await _api(ref))?.twoFactorSkip();
    await ref.read(syncProvider.notifier).refreshAccess();
  } catch (_) {}
}
