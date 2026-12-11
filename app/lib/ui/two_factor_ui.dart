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

/// Las 6 cifras del código, en dos grupos de 3 mientras se escriben («123 456»).
class OtpDigitsFormatter extends TextInputFormatter {
  const OtpDigitsFormatter();

  @override
  TextEditingValue formatEditUpdate(TextEditingValue old, TextEditingValue neu) {
    final d = neu.text.replaceAll(RegExp(r'\D'), '');
    final six = d.length > 6 ? d.substring(0, 6) : d;
    final t = six.length > 3 ? '${six.substring(0, 3)} ${six.substring(3)}' : six;
    return TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));
  }
}

/// Un código de recuperación mientras se escribe: mayúsculas y «ABCDE-FGHJK».
class RecoveryCodeFormatter extends TextInputFormatter {
  const RecoveryCodeFormatter();

  @override
  TextEditingValue formatEditUpdate(TextEditingValue old, TextEditingValue neu) {
    final c = neu.text.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    final ten = c.length > 10 ? c.substring(0, 10) : c;
    final t = ten.length > 5 ? '${ten.substring(0, 5)}-${ten.substring(5)}' : ten;
    return TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));
  }
}

/// El campo del código: teclado numérico y «123 456»; con [recovery], teclado de letras para un código de recuperación.
Widget otpField(TextEditingController ctrl, {required String label, String? error, bool recovery = false, bool autofocus = true,
        ValueChanged<String>? onSubmitted}) =>
    TextField(
      key: ValueKey(recovery),
      controller: ctrl,
      autofocus: autofocus,
      keyboardType: recovery ? TextInputType.text : TextInputType.number,
      autofillHints: recovery ? null : const [AutofillHints.oneTimeCode],
      autocorrect: false,
      enableSuggestions: false,
      textCapitalization: recovery ? TextCapitalization.characters : TextCapitalization.none,
      inputFormatters: [recovery ? const RecoveryCodeFormatter() : const OtpDigitsFormatter()],
      style: T.tx(22, FontWeight.w800, T.text).copyWith(letterSpacing: 2),
      decoration: InputDecoration(labelText: label, errorText: error),
      onSubmitted: onSubmitted,
    );

/// El código de la verificación en dos pasos al entrar (6 cifras de la app de códigos o uno de recuperación).
Future<String?> askOtp(BuildContext context, {String? error}) {
  final s = context.s;
  final ctrl = TextEditingController();
  var recovery = false;
  return showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        backgroundColor: T.surf2,
        title: Text(s.tfTitle, style: T.tx(18, FontWeight.w800, T.text)),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(recovery ? s.tfRecoveryAsk : s.tfOtpAsk, style: T.tx(13, FontWeight.w500, T.textDim)),
          const SizedBox(height: 12),
          otpField(ctrl, label: s.tfCode, error: error, recovery: recovery, onSubmitted: (v) => Navigator.pop(ctx, v.trim())),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => set(() {
                recovery = !recovery;
                ctrl.clear();
              }),
              child: Text(recovery ? s.tfUseApp : s.tfUseRecovery),
            ),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: Text(s.syncContinue)),
        ],
      ),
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
          SelectableText('${s.tfKey}: $grouped', textAlign: TextAlign.center, style: T.tx(14, FontWeight.w700, T.text)),
          const SizedBox(height: 6),
          // Si no se puede escanear: copiarla y pegarla en la app de códigos («Introducir clave»).
          OutlinedButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: widget.secret));
              ScaffoldMessenger.of(context).showSnackBar(notice(s.tfKeyCopied, kind: NoticeKind.success));
            },
            icon: const Icon(Icons.copy_rounded),
            label: Text(s.tfCopyKey),
          ),
          const SizedBox(height: 12),
          Text(s.tfConfirmCode, style: T.tx(13, FontWeight.w600, T.text)),
          const SizedBox(height: 6),
          otpField(code, label: s.tfCode, error: error, autofocus: false, onSubmitted: (_) => _confirm()),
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
