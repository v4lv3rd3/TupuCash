import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../ui/kit.dart';
import '../ui/qr_view.dart';
import '../ui/theme.dart';
import 'admin_strings.dart';
import 'client.dart';
import 'pages.dart' show run, askFields;

/// Verificación en dos pasos del administrador que está en el panel: activarla (QR → código → códigos de recuperación)
/// y quitarla (contraseña y código). Devuelve si ha cambiado.
Future<bool> adminEnableTwoFactor(BuildContext context, AdminClient client) async {
  final s = context.a;
  final pw = await askFields(context, s.tfTitle, [(s.tfPassword, true, '')]);
  if (pw == null || pw[0].isEmpty || !context.mounted) return false;
  final setup = await run(context, () => client.post('me/2fa/setup', {'password': pw[0]}));
  if (setup == null || !context.mounted) return false;
  final secret = setup['secret'] as String, uri = setup['uri'] as String;
  final grouped = [for (var i = 0; i < secret.length; i += 4) secret.substring(i, (i + 4).clamp(0, secret.length))].join(' ');
  final code = await askFields(
    context,
    s.tfTitle,
    [(s.tfCode, false, '')],
    codes: const {0: false},
    header: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(s.tfScan, style: T.tx(13, FontWeight.w500, T.textDim)),
      const SizedBox(height: 12),
      Center(child: QrView(uri, size: 180)),
      const SizedBox(height: 8),
      SelectableText('${s.tfKey}: $grouped', textAlign: TextAlign.center, style: T.tx(13, FontWeight.w700, T.text)),
      const SizedBox(height: 8),
      Center(
        child: Builder(
          builder: (ctx) => OutlinedButton.icon(
            icon: const Icon(Icons.copy_rounded, size: 18),
            label: Text(s.tfCopyKey),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: secret));
              ScaffoldMessenger.of(ctx).showSnackBar(notice(s.tfKeyCopied, kind: NoticeKind.success));
            },
          ),
        ),
      ),
      const SizedBox(height: 12),
    ]),
  );
  if (code == null || code[0].isEmpty || !context.mounted) return false;
  final r = await run(context, () => client.post('me/2fa/enable', {'code': code[0]}), ok: s.tfEnabled);
  if (r == null || !context.mounted) return false;
  final codes = (r['recoveryCodes'] as List).cast<String>();
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      backgroundColor: T.surf1,
      title: Text(s.tfRecoveryTitle, style: T.tx(18, FontWeight.w800, T.text)),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(s.tfRecoverySub, style: T.tx(13, FontWeight.w500, T.textDim)),
          const SizedBox(height: 12),
          SelectableText(codes.join('\n'), style: T.tx(16, FontWeight.w700, T.text).copyWith(fontFamily: 'monospace', height: 1.6)),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Clipboard.setData(ClipboardData(text: codes.join('\n'))), child: Text(s.tfCopy)),
        FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(s.tfDone)),
      ],
    ),
  );
  return true;
}

Future<bool> adminDisableTwoFactor(BuildContext context, AdminClient client) async {
  final s = context.a;
  final r = await askFields(context, s.tfTitle, [(s.tfPassword, true, ''), (s.tfCode, false, '')], codes: const {1: true});
  if (r == null || r[0].isEmpty || r[1].isEmpty || !context.mounted) return false;
  return await run(context, () => client.post('me/2fa/disable', {'password': r[0], 'otp': r[1]})) != null;
}

/// En Resumen, a un administrador sin verificación en dos pasos (que no haya dicho «ahora no»): activarla.
class TwoFactorOfferCard extends StatefulWidget {
  final AdminClient client;
  const TwoFactorOfferCard({super.key, required this.client});

  @override
  State<TwoFactorOfferCard> createState() => _TwoFactorOfferCardState();
}

class _TwoFactorOfferCardState extends State<TwoFactorOfferCard> {
  bool show = false;

  @override
  void initState() {
    super.initState();
    widget.client.get('session').then((r) {
      final u = r['user'];
      if (mounted && u is Map && u['twoFactor'] != true && u['twoFactorSkipped'] != true) setState(() => show = true);
    }).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    if (!show) return const SizedBox.shrink();
    final s = context.a;
    final a = context.accent;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Panel(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.shield_outlined, color: a.color),
            const SizedBox(width: 10),
            Expanded(child: Text(s.tfTitle, style: T.tx(15, FontWeight.w800, T.text))),
          ]),
          const SizedBox(height: 6),
          Text(s.tfOffer, style: T.tx(13, FontWeight.w500, T.textDim)),
          const SizedBox(height: 6),
          Wrap(alignment: WrapAlignment.end, spacing: 8, children: [
            TextButton(
              onPressed: () async {
                final ok = await run(context, () => widget.client.post('me/2fa/skip'));
                if (ok != null && mounted) setState(() => show = false);
              },
              child: Text(s.tfNotNow),
            ),
            FilledButton(
              onPressed: () async {
                if (await adminEnableTwoFactor(context, widget.client) && mounted) setState(() => show = false);
              },
              child: Text(s.tfEnable),
            ),
          ]),
        ]),
      ),
    );
  }
}

/// En Configuración: la verificación en dos pasos del administrador (activar o quitar).
class TwoFactorSettingsTile extends StatefulWidget {
  final AdminClient client;
  const TwoFactorSettingsTile({super.key, required this.client});

  @override
  State<TwoFactorSettingsTile> createState() => _TwoFactorSettingsTileState();
}

class _TwoFactorSettingsTileState extends State<TwoFactorSettingsTile> {
  bool? on;

  Future<void> _load() async {
    try {
      final r = await widget.client.get('session');
      if (mounted) setState(() => on = (r['user'] as Map)['twoFactor'] == true);
    } catch (_) {}
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.a;
    final v = on;
    return ListTile(
      leading: Icon(v == true ? Icons.verified_user_rounded : Icons.shield_outlined, color: v == true ? context.accent.color : T.textDim),
      title: Text(s.tfTitle, style: T.tx(15, FontWeight.w600, T.text)),
      subtitle: Text(v == true ? s.tfOn : s.tfOff, style: T.tx(12, FontWeight.w500, T.textDim)),
      trailing: v == null
          ? null
          : TextButton(
              onPressed: () async {
                final changed = v ? await adminDisableTwoFactor(context, widget.client) : await adminEnableTwoFactor(context, widget.client);
                if (changed) await _load();
              },
              child: Text(v ? s.tfDisable : s.tfEnable),
            ),
    );
  }
}
