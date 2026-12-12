import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tupucash_core/tupucash_core.dart' show syncProtocolVersion;

import '../l10n/strings.dart';
import '../l10n/sync_strings.dart';
import '../state/providers.dart';
import '../state/sync_provider.dart';
import '../sync/background.dart';
import '../platform/kdf.dart';
import '../sync/e2e_keyring.dart';
import '../sync/sync_api.dart';
import '../sync/sync_engine.dart';
import 'debug_log_ui.dart';
import 'theme.dart';
import 'two_factor_ui.dart';
import 'widgets.dart';

/// Más → Sincronizar: conectar con un servidor propio, ver el estado, opciones, desconectar.
class SyncPage extends ConsumerStatefulWidget {
  const SyncPage({super.key});
  @override
  ConsumerState<SyncPage> createState() => _SyncPageState();
}

class _SyncPageState extends ConsumerState<SyncPage> {
  /// Opciones cambiadas y sin guardar (null: sin tocar).
  BgSync? draftBg;
  List<ServerAddress>? draftAddresses;

  bool _dirty(SyncStatus st) =>
      (draftBg != null && draftBg != st.background) ||
      (draftAddresses != null && st.session != null && !_sameList(draftAddresses!, st.session!.addresses));

  static bool _sameList(List<ServerAddress> a, List<ServerAddress> b) =>
      a.length == b.length && [for (var i = 0; i < a.length; i++) a[i] == b[i]].every((x) => x);

  Future<void> _save() async {
    final ctrl = ref.read(syncProvider.notifier);
    final st = ref.read(syncProvider);
    if (draftBg != null && draftBg != st.background) await ctrl.setBackground(draftBg!);
    if (draftAddresses != null && draftAddresses!.isNotEmpty) await ctrl.setAddresses(draftAddresses!);
    if (!mounted) return;
    setState(() {
      draftBg = null;
      draftAddresses = null;
    });
    ScaffoldMessenger.of(context).showSnackBar(notice(context.s.optionsSaved, kind: NoticeKind.success, duration: const Duration(seconds: 2)));
  }

  void _discard() => setState(() {
        draftBg = null;
        draftAddresses = null;
      });

  /// Al salir con cambios sin guardar: guardar, descartar o seguir aquí.
  Future<void> _onPop() async {
    final s = context.s;
    final r = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: T.surf2,
        title: Text(s.unsavedTitle, style: T.tx(18, FontWeight.w800, T.text)),
        content: Text(s.unsavedBody, style: T.tx(14, FontWeight.w500, T.textDim)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, 'discard'), child: Text(s.discard)),
          FilledButton(onPressed: () => Navigator.pop(ctx, 'save'), child: Text(s.save)),
        ],
      ),
    );
    if (r == null || !mounted) return;
    if (r == 'save') await _save();
    if (r == 'discard') _discard();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final st = ref.watch(syncProvider);
    final dirty = st.connected && _dirty(st);
    return PopScope(
      canPop: !dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onPop();
      },
      child: Scaffold(
        appBar: AppBar(title: Text(s.sync, style: T.tx(20, FontWeight.w800, T.text)), backgroundColor: T.bg),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            if (st.connected)
              _Connected(
                bg: draftBg ?? st.background,
                addresses: draftAddresses ?? st.session!.addresses,
                dirty: dirty,
                onBg: (v) => setState(() => draftBg = v),
                onAddresses: (v) => setState(() => draftAddresses = v),
                onSave: _save,
                onDiscard: _discard,
              )
            else
              const _Connect(),
            const SizedBox(height: 28),
            Text(s.debugLogSub, style: T.tx(12, FontWeight.w500, T.textFaint)),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => showDebugLogSheet(context, ref),
                icon: const Icon(Icons.bug_report_outlined),
                label: Text(s.debugLogExport),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Texto de estado corto (para Más).
String syncStatusLine(S s, SyncStatus st) {
  if (!st.connected) return s.syncOff;
  if (st.running) return st.phase == null ? s.syncing : s.syncProgress(st.phase!, st.done);
  if (st.error != null) {
    // Sin red: aviso corto y lo que queda por subir (se sube solo cuando vuelva la conexión).
    if (st.error!.code == 'offline') return st.pending > 0 ? '${s.syncOfflineShort} · ${s.syncPending(st.pending)}' : s.syncOfflineShort;
    return s.syncError(st.error!);
  }
  if (st.lastSync == null) return s.syncNever;
  final line = s.syncAgo(DateTime.now().difference(st.lastSync!));
  return st.pending > 0 ? '$line · ${s.syncPending(st.pending)}' : line;
}

class _Connected extends ConsumerWidget {
  final BgSync bg;
  final List<ServerAddress> addresses;
  final bool dirty;
  final ValueChanged<BgSync> onBg;
  final ValueChanged<List<ServerAddress>> onAddresses;
  final VoidCallback onSave, onDiscard;
  const _Connected(
      {required this.bg,
      required this.addresses,
      required this.dirty,
      required this.onBg,
      required this.onAddresses,
      required this.onSave,
      required this.onDiscard});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final st = ref.watch(syncProvider);
    final session = st.session!;
    final ctrl = ref.read(syncProvider.notifier);
    final host = Uri.tryParse(st.activeUrl ?? session.url)?.host ?? session.base.host;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Panel(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(st.error != null ? Icons.cloud_off_rounded : Icons.cloud_done_rounded,
                color: st.error != null ? T.warning : context.accent.light),
            const SizedBox(width: 12),
            Expanded(child: Text(s.syncOn(host), style: T.tx(16, FontWeight.w700, T.text))),
          ]),
          const SizedBox(height: 10),
          Text(s.syncUserLine(session.username), style: T.tx(13, FontWeight.w500, T.textDim)),
          const SizedBox(height: 4),
          Text(syncStatusLine(s, st), style: T.tx(13, FontWeight.w600, st.error != null ? T.warning : T.textDim)),
          if (st.running) ...[const SizedBox(height: 12), const LinearProgressIndicator()],
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: st.running ? null : ctrl.syncNow,
            icon: const Icon(Icons.sync_rounded),
            label: Text(s.syncNow),
          ),
        ]),
      ),
      const SizedBox(height: 12),
      Text(s.syncWhat, style: T.tx(12, FontWeight.w500, T.textDim)),
      const SizedBox(height: 16),
      // Entrar en una hucha que alguien te comparte.
      Panel(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: ListTile(
          leading: Icon(Icons.confirmation_number_rounded, color: context.accent.light),
          title: Text(s.haveCode, style: T.tx(15, FontWeight.w700, T.text)),
          subtitle: Text(s.haveCodeSub, style: T.tx(12, FontWeight.w500, T.textDim)),
          trailing: Icon(Icons.chevron_right_rounded, color: T.textFaint),
          onTap: () => redeemInvite(context, ref),
        ),
      ),
      const SizedBox(height: 16),
      // Opciones plegadas: con la app cerrada y direcciones del servidor; se aplican al guardar. (En el navegador no
      // hay segundo plano y el servidor es el que sirve la web.)
      if (!kIsWeb) Panel(
        padding: EdgeInsets.zero,
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            initiallyExpanded: dirty,
            tilePadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
            childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
            leading: Icon(Icons.tune_rounded, color: T.textDim),
            title: Text(s.syncOptions, style: T.tx(15, FontWeight.w700, T.text)),
            subtitle: Text(s.syncOptionsSub, style: T.tx(12, FontWeight.w500, T.textDim)),
            expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _label(s.bgTitle),
              RadioGroup<BgSync>(
                groupValue: bg,
                onChanged: (v) {
                  if (v != null) onBg(v);
                },
                child: Column(children: [
                  for (final m in BgSync.values)
                    RadioListTile<BgSync>(
                      value: m,
                      dense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                      title: Text(s.bgOption(m.name), style: T.tx(14, FontWeight.w600, T.text)),
                    ),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 4, 6, 0),
                child: Text(s.bgHint, style: T.tx(12, FontWeight.w500, T.textDim)),
              ),
              const SizedBox(height: 14),
              _label(s.addressesTitle),
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
                child: Text(s.addressesHint, style: T.tx(12, FontWeight.w500, T.textDim)),
              ),
              for (var i = 0; i < addresses.length; i++) _addressRow(context, i, st.activeUrl ?? session.url),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => _addAddress(context, session),
                  icon: const Icon(Icons.add_rounded),
                  label: Text(s.addressAdd),
                ),
              ),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: OutlinedButton(onPressed: dirty ? onDiscard : null, child: Text(s.discard))),
                const SizedBox(width: 10),
                Expanded(child: FilledButton(onPressed: dirty ? onSave : null, child: Text(s.save))),
              ]),
            ],
          ),
        ),
      ),
      const SizedBox(height: 24),
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(foregroundColor: T.expense),
        onPressed: () async {
          final ok = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              backgroundColor: T.surf2,
              title: Text(kIsWeb ? s.signOutQ : s.syncDisconnectQ, style: T.tx(18, FontWeight.w800, T.text)),
              content: Text(kIsWeb ? s.signOutWebSub : s.syncDisconnectBody, style: T.tx(14, FontWeight.w500, T.textDim)),
              actions: [
                TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.cancel)),
                FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(kIsWeb ? s.signOut : s.syncDisconnectOk)),
              ],
            ),
          );
          if (ok == true) await ctrl.disconnect();
        },
        icon: Icon(kIsWeb ? Icons.logout_rounded : Icons.link_off_rounded),
        label: Text(kIsWeb ? s.signOut : s.syncDisconnect),
      ),
    ]);
  }

  Widget _label(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(6, 4, 6, 6),
        child: Text(t, style: T.tx(14, FontWeight.w800, T.text)),
      );

  Widget _addressRow(BuildContext context, int i, String activeUrl) {
    final s = context.s;
    final a = addresses[i];
    final u = a.uri;
    final fp = a.pin == null ? (u.scheme == 'http' ? s.addressHttp : s.addressNoFingerprint) : '${a.pin!.substring(0, 23)}…';
    final tags = [if (i == 0) s.addressPrimary, if (a.url == activeUrl && addresses.length > 1) s.addressInUse];
    void move(int to) {
      final l = [...addresses];
      final x = l.removeAt(i);
      l.insert(to, x);
      onAddresses(l);
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(color: T.surf2, borderRadius: BorderRadius.circular(14)),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${u.host}${u.hasPort ? ':${u.port}' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tx(14, FontWeight.w700, T.text)),
            Text([if (tags.isNotEmpty) tags.join(' · '), fp].join(' · '),
                maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tx(11, FontWeight.w500, T.textDim)),
          ]),
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints(minWidth: 36, minHeight: 40),
          padding: EdgeInsets.zero,
          tooltip: s.addressUp,
          onPressed: i == 0 ? null : () => move(i - 1),
          icon: const Icon(Icons.arrow_upward_rounded, size: 20),
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints(minWidth: 36, minHeight: 40),
          padding: EdgeInsets.zero,
          tooltip: s.addressDown,
          onPressed: i == addresses.length - 1 ? null : () => move(i + 1),
          icon: const Icon(Icons.arrow_downward_rounded, size: 20),
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints(minWidth: 36, minHeight: 40),
          padding: EdgeInsets.zero,
          tooltip: s.addressRemove,
          onPressed: addresses.length == 1 ? null : () => onAddresses([...addresses]..removeAt(i)),
          icon: const Icon(Icons.close_rounded, size: 20),
        ),
      ]),
    );
  }

  /// Pide una dirección, comprueba que es el mismo servidor y, si su certificado es otro, que se confirme la huella.
  Future<void> _addAddress(BuildContext context, SyncSession session) async {
    final s = context.s;
    final messenger = ScaffoldMessenger.of(context);
    // Lo que no se ha podido añadir (dirección mal escrita, repetida, inaccesible u de otro servidor).
    void say(String t) => messenger.showSnackBar(notice(t, kind: NoticeKind.warning));
    final text = await askText(context, title: s.addressAdd, hint: s.syncAddressHint);
    if (text == null || text.isEmpty || !context.mounted) return;
    final Uri base;
    try {
      base = parseServerAddress(text);
    } on InsecureAddress {
      return say(s.syncInsecureAddress);
    } on FormatException {
      return say(s.syncBadAddress);
    }
    if (addresses.any((a) => a.url == base.toString())) return say(s.addressDuplicate);
    final ServerProbe probe;
    try {
      probe = await SyncApi.probe(base);
    } on SyncError catch (e) {
      return say(s.syncError(e));
    }
    if (session.serverId != null && probe.serverId != null && probe.serverId != session.serverId) {
      return say(s.syncError(const SyncError(0, 'other_server')));
    }
    if (!context.mounted) return;
    final known = addresses.any((a) => a.pin != null && a.pin == probe.fingerprint);
    if (probe.fingerprint != null && !known) {
      final ok = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          backgroundColor: T.surf2,
          title: Text(s.syncCertTitle, style: T.tx(18, FontWeight.w800, T.text)),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.syncCertBody, style: T.tx(14, FontWeight.w500, T.textDim)),
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: SelectableText(_ConnectState._grouped(probe.fingerprint!),
                  style: T.tx(13, FontWeight.w700, T.text).copyWith(fontFamily: 'monospace', height: 1.5)),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.syncCertNo)),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(s.syncCertOk)),
          ],
        ),
      );
      if (ok != true) return;
    }
    if (base.scheme == 'http' && context.mounted) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: T.surf2,
          title: Text(s.syncHttpTitle, style: T.tx(18, FontWeight.w800, T.text)),
          content: Text(s.syncHttpBody, style: T.tx(14, FontWeight.w500, T.textDim)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.cancel)),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(s.syncHttpOk)),
          ],
        ),
      );
      if (ok != true) return;
    }
    onAddresses([...addresses, ServerAddress(base.toString(), probe.fingerprint)]);
  }
}

enum _Step { address, credentials, working }

class _Connect extends ConsumerStatefulWidget {
  const _Connect();
  @override
  ConsumerState<_Connect> createState() => _ConnectState();
}

class _ConnectState extends ConsumerState<_Connect> {
  final _address = TextEditingController(), _user = TextEditingController(), _pass = TextEditingController(), _pass2 = TextEditingController();
  _Step step = _Step.address;
  bool busy = false, register = false;
  final _invite = TextEditingController();
  String? error;
  ServerProbe? probe;
  String? pin;

  @override
  void dispose() {
    for (final c in [_address, _user, _pass, _pass2]) {
      c.dispose();
    }
    _invite.dispose();
    super.dispose();
  }

  Future<bool> _ask(String title, String body, String ok, String no, {Widget? extra}) async =>
      await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          backgroundColor: T.surf2,
          title: Text(title, style: T.tx(18, FontWeight.w800, T.text)),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(body, style: T.tx(14, FontWeight.w500, T.textDim)),
            ?extra,
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(no)),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ok)),
          ],
        ),
      ) ??
      false;

  Future<void> _probe() async {
    final s = context.s;
    final Uri base;
    try {
      base = parseServerAddress(_address.text);
    } on InsecureAddress {
      setState(() => error = s.syncInsecureAddress);
      return;
    } on FormatException {
      setState(() => error = s.syncBadAddress);
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final p = await SyncApi.probe(base);
      if (!mounted) return;
      if (p.protocol != syncProtocolVersion) throw const SyncError(0, 'protocol');
      if (base.scheme == 'http' && !await _ask(s.syncHttpTitle, s.syncHttpBody, s.syncHttpOk, s.cancel)) return;
      if (p.fingerprint != null) {
        if (!mounted) return;
        final ok = await _ask(s.syncCertTitle, s.syncCertBody, s.syncCertOk, s.syncCertNo,
            extra: Padding(
              padding: const EdgeInsets.only(top: 14),
              child: SelectableText(_grouped(p.fingerprint!), style: T.tx(13, FontWeight.w700, T.text).copyWith(fontFamily: 'monospace', height: 1.5)),
            ));
        if (!ok) return;
      }
      setState(() {
        probe = p;
        pin = p.fingerprint;
        step = _Step.credentials;
      });
    } on SyncError catch (e) {
      if (mounted) setState(() => error = s.syncError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  /// La huella en cuatro líneas, más fácil de comparar a ojo.
  static String _grouped(String fp) {
    final parts = fp.split(':');
    return [for (var i = 0; i < parts.length; i += 8) parts.sublist(i, (i + 8).clamp(0, parts.length)).join(':')].join('\n');
  }

  Future<void> _login() async {
    final s = context.s;
    final p = probe!;
    final creating = p.needsSetup || register;
    if (creating && _pass.text != _pass2.text) return setState(() => error = s.syncPasswordsDiffer);
    if (creating && _pass.text.length < 8) return setState(() => error = s.syncPasswordShort);
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final api = SyncApi(p.base, pin: pin);
      await api.negotiate();
      final name = await deviceName();
      final user = _user.text.trim();
      // La contraseña no sale de aquí: se saca de ella la clave de entrar (y la que abre las huchas cifradas).
      final cred = await Credential.derive(api, user, _pass.text, masterKey);
      Map<String, dynamic> r;
      if (p.needsSetup) {
        r = await api.setup(user, cred.body, name);
      } else if (register) {
        r = await api.register(user, cred.body, name, invite: _invite.text.trim());
      } else {
        // Con verificación en dos pasos, el servidor pide el código: se pregunta (otra vez si no vale).
        String? otp;
        String? otpError;
        while (true) {
          try {
            r = await api.login(user, cred.body, name, otp: otp);
            break;
          } on SyncError catch (e) {
            if (e.code != 'otp_required' && e.code != 'bad_otp') rethrow;
            if (e.code == 'bad_otp') otpError = s.syncError(e);
            if (!mounted) return;
            otp = await askOtp(context, error: otpError);
            if (otp == null || otp.isEmpty) return;
          }
        }
      }
      final session = SyncSession.fromLogin(p.base, pin, r, serverId: p.serverId);
      final me = await session.api().me();
      final serverHasJars = (me['jars'] as List? ?? const []).isNotEmpty;
      final ctrl = ref.read(syncProvider.notifier);
      var mode = FirstSync.upload;
      if (serverHasJars) {
        mode = FirstSync.replace;
        if (await ctrl.hasLocalData()) {
          if (!mounted) return;
          final choice = await _chooseMode();
          if (choice == null) {
            await session.api().logout().catchError((Object _) {});
            return;
          }
          mode = choice;
        }
      }
      if (!mounted) return;
      setState(() => step = _Step.working);
      final rep = await ctrl.connect(session, mode, master: cred.master);
      if (mounted && rep != null) ScaffoldMessenger.of(context).showSnackBar(notice(s.syncDone, kind: NoticeKind.success));
      // A un administrador sin verificación en dos pasos se le ofrece activarla (puede decir «ahora no»).
      if (rep != null) {
        await ctrl.refreshAccess();
        if (mounted) await offerTwoFactorToAdmin(context, ref);
      }
    } on SyncError catch (e) {
      if (mounted) setState(() => error = s.syncError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<FirstSync?> _chooseMode() {
    final s = context.s;
    Widget option(FirstSync v, IconData icon, String title, String sub) => ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
          leading: Icon(icon, color: context.accent.light),
          title: Text(title, style: T.tx(15, FontWeight.w700, T.text)),
          subtitle: Text(sub, style: T.tx(12, FontWeight.w500, T.textDim)),
          onTap: () => Navigator.pop(context, v),
        );
    return showDialog<FirstSync>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: T.surf2,
        title: Text(s.syncBothTitle, style: T.tx(18, FontWeight.w800, T.text)),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(s.syncBothBody, style: T.tx(14, FontWeight.w500, T.textDim)),
          const SizedBox(height: 8),
          option(FirstSync.replace, Icons.cloud_download_rounded, s.syncReplace, s.syncReplaceSub),
          option(FirstSync.upload, Icons.merge_rounded, s.syncMerge, s.syncMergeSub),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.cancel))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final st = ref.watch(syncProvider);
    final p = probe;
    final creating = p != null && (p.needsSetup || register);
    final err = error == null
        ? null
        : Padding(padding: const EdgeInsets.only(top: 12), child: Text(error!, style: T.tx(13, FontWeight.w600, T.expense)));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(s.syncIntro, style: T.tx(14, FontWeight.w500, T.textDim)),
      const SizedBox(height: 6),
      Text(s.syncHowTo, style: T.tx(12, FontWeight.w500, T.textFaint)),
      const SizedBox(height: 18),
      if (step == _Step.address)
        Panel(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(
              controller: _address,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: InputDecoration(labelText: s.syncAddress, hintText: s.syncAddressHint),
              onSubmitted: (_) => _probe(),
            ),
            ?err,
            const SizedBox(height: 16),
            FilledButton(onPressed: busy ? null : _probe, child: busy ? const _Spinner() : Text(s.syncContinue)),
          ]),
        ),
      if (step == _Step.credentials && p != null)
        Panel(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
          child: AutofillGroup(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(p.needsSetup ? s.syncSetupTitle : (register ? s.syncRegisterTitle : s.syncLoginTitle),
                  style: T.tx(17, FontWeight.w800, T.text)),
              const SizedBox(height: 4),
              Text(p.needsSetup ? s.syncSetupBody : p.base.host, style: T.tx(12, FontWeight.w500, T.textDim)),
              const SizedBox(height: 14),
              TextField(
                controller: _user,
                autocorrect: false,
                autofillHints: const [AutofillHints.username],
                decoration: InputDecoration(labelText: s.syncUser),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _pass,
                obscureText: true,
                autofillHints: [creating ? AutofillHints.newPassword : AutofillHints.password],
                decoration: InputDecoration(labelText: s.syncPassword, helperText: creating ? s.syncPasswordShort : null),
                onSubmitted: creating ? null : (_) => _login(),
              ),
              if (creating) const SizedBox(height: 12),
              if (creating)
                TextField(
                  controller: _pass2,
                  obscureText: true,
                  decoration: InputDecoration(labelText: s.syncPassword2),
                  onSubmitted: (_) => _login(),
                ),
              // Alta con código de invitación (obligatorio si el servidor no tiene el registro abierto).
              if (register && !p.needsSetup) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: _invite,
                  textCapitalization: TextCapitalization.characters,
                  keyboardType: TextInputType.visiblePassword,
                  autocorrect: false,
                  enableSuggestions: false,
                  inputFormatters: [InviteCodeFormatter()],
                  decoration: InputDecoration(
                    labelText: p.registration ? s.inviteOptional : s.inviteRequired,
                    hintText: InviteCodeFormatter.hint,
                  ),
                ),
              ],
              ?err,
              const SizedBox(height: 16),
              FilledButton(onPressed: busy ? null : _login, child: busy ? const _Spinner() : Text(creating ? s.syncCreate : s.syncEnter)),
              // Crear cuenta: con el registro abierto o con un código de invitación.
              if (!p.needsSetup)
                TextButton(
                  onPressed: () => setState(() {
                    register = !register;
                    error = null;
                  }),
                  child: Text(register ? s.syncLoginLink : s.syncRegisterLink),
                ),
            ]),
          ),
        ),
      if (step == _Step.working)
        Panel(
          padding: const EdgeInsets.fromLTRB(18, 20, 18, 20),
          child: Column(children: [
            const LinearProgressIndicator(),
            const SizedBox(height: 14),
            Text(st.phase == null ? s.syncing : s.syncProgress(st.phase!, st.done), style: T.tx(14, FontWeight.w600, T.textDim)),
          ]),
        ),
    ]);
  }
}

class _Spinner extends StatelessWidget {
  const _Spinner();
  @override
  Widget build(BuildContext context) => const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.4));
}

/// «Tengo un código»: entrar en una hucha compartida con un código de invitación; después se baja y se abre.
Future<void> redeemInvite(BuildContext context, WidgetRef ref) async {
  final s = context.s;
  final messenger = ScaffoldMessenger.of(context);
  final code = await askText(context,
      title: s.haveCode,
      label: s.codeLabel,
      hint: InviteCodeFormatter.hint,
      ok: s.joinWithCode,
      formatters: [InviteCodeFormatter()],
      capitalization: TextCapitalization.characters,
      keyboard: TextInputType.visiblePassword);
  if (code == null || code.trim().isEmpty) return;
  final session = ref.read(syncProvider).session;
  if (session == null) return;
  try {
    final (:api, url: _) = await session.reachableApi();
    final r = await api.call('POST', '/api/invites/redeem', {'code': code.trim()});
    final ctrl = ref.read(syncProvider.notifier);
    await ctrl.syncNow();
    await ctrl.refreshAccess(api);
    final jarId = r['jarId'] as String;
    final jars = await ref.read(repositoryProvider).watchJars().first;
    if (jars.any((j) => j.id == jarId)) await ref.read(settingsProvider.notifier).setJar(jarId);
    messenger.showSnackBar(notice(s.joinedJar(r['name'] as String? ?? ''), kind: NoticeKind.success));
  } on SyncError catch (e) {
    messenger.showSnackBar(notice(s.syncError(e), kind: NoticeKind.error));
  }
}
