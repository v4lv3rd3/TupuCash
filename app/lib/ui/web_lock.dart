import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/debug_log.dart';
import '../l10n/strings.dart';
import '../platform/lock_form.dart';
import '../l10n/sync_strings.dart';
import '../platform/web_entry.dart';
import '../state/providers.dart';
import '../state/sync_provider.dart';
import '../sync/sync_api.dart';
import 'lock.dart';
import 'theme.dart';
import 'guide.dart';
import 'kit.dart';

/// Minutos sin usar el cliente web tras los que se bloquea (0: nunca). Es de cada navegador (no se sincroniza).
class WebLockMinutes extends Notifier<int> {
  static const pref = 'webLockMin', fallback = 15;
  static const options = [5, 15, 30, 60, 0];

  @override
  int build() {
    ref.read(repositoryProvider).readPrefs().then((p) {
      final v = int.tryParse(p[pref] ?? '');
      if (v != null && v != state) state = v;
    }).catchError((Object _) {});
    return fallback;
  }

  Future<void> set(int minutes) async {
    state = minutes;
    await ref.read(repositoryProvider).setPref(pref, '$minutes');
  }
}

final webLockMinutesProvider = NotifierProvider<WebLockMinutes, int>(WebLockMinutes.new);

/// Cliente web: tapa la app tras un rato sin usarla (también al volver a la pestaña o al abrir el navegador otro día).
/// Se desbloquea con la contraseña (la comprueba el servidor) o, si se puso, con el PIN de este navegador.
class WebLockGate extends ConsumerStatefulWidget {
  final Widget child;
  const WebLockGate({super.key, required this.child});

  @override
  ConsumerState<WebLockGate> createState() => _WebLockGateState();
}

class _WebLockGateState extends ConsumerState<WebLockGate> with WidgetsBindingObserver {
  bool locked = false;
  DateTime last = DateTime.now();
  DateTime _saved = DateTime(2000);
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    HardwareKeyboard.instance.addHandler(_onKey);
    final stored = webLastActive();
    if (stored != null) last = DateTime.fromMillisecondsSinceEpoch(stored);
    // Al abrir: si la última vez fue hace rato, empieza bloqueada (los minutos llegan de la base enseguida).
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final p = await ref.read(repositoryProvider).readPrefs();
      final m = int.tryParse(p[WebLockMinutes.pref] ?? '') ?? WebLockMinutes.fallback;
      _check(minutes: m);
      if (!locked) _touch();
    });
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _check());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    HardwareKeyboard.instance.removeHandler(_onKey);
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  bool _onKey(KeyEvent e) {
    if (!locked) _touch();
    return false; // la tecla sigue su camino
  }

  void _touch() {
    if (locked) return;
    last = DateTime.now();
    // Se guarda como mucho cada medio minuto (para el próximo arranque).
    if (last.difference(_saved) > const Duration(seconds: 30)) {
      _saved = last;
      webSetLastActive(last.millisecondsSinceEpoch);
    }
  }

  void _check({int? minutes}) {
    final int m = minutes ?? ref.read(webLockMinutesProvider);
    if (locked || m <= 0 || !mounted) return;
    final idle = DateTime.now().difference(last);
    if (idle >= Duration(minutes: m)) {
      DebugLog.add('bloqueo', 'web: se bloquea (${idle.inMinutes} min sin usar)');
      setState(() => locked = true);
    }
  }

  void _unlocked() {
    DebugLog.add('bloqueo', 'web: desbloqueada');
    setState(() => locked = false);
    _saved = DateTime(2000);
    _touch();
  }

  @override
  Widget build(BuildContext context) {
    appLocked.value = locked;
    return Listener(
      onPointerDown: (_) => _touch(),
      onPointerSignal: (_) => _touch(),
      onPointerHover: (_) => _touch(),
      behavior: HitTestBehavior.translucent,
      child: Stack(children: [
        ExcludeSemantics(
          excluding: locked,
          child: IgnorePointer(ignoring: locked, child: ExcludeFocus(excluding: locked, child: widget.child)),
        ),
        // Su propia capa (Overlay): esto va por encima del Navigator, y el campo de la contraseña la necesita para sus
        // controles de selección (sin ella fallaba al bloquearse: «pantalla ERROR»).
        if (locked)
          Positioned.fill(
            child: Overlay(initialEntries: [OverlayEntry(builder: (_) => _WebLockScreen(onUnlocked: _unlocked))]),
          ),
      ]),
    );
  }
}

/// La pantalla de bloqueo del navegador: el PIN (si lo hay) o la contraseña, y cerrar sesión.
class _WebLockScreen extends ConsumerStatefulWidget {
  final VoidCallback onUnlocked;
  const _WebLockScreen({required this.onUnlocked});

  @override
  ConsumerState<_WebLockScreen> createState() => _WebLockScreenState();
}

class _WebLockScreenState extends ConsumerState<_WebLockScreen> {
  bool usePassword = false;

  @override
  Widget build(BuildContext context) {
    final pin = ref.watch(settingsProvider.select((x) => x.lock));
    final s = context.s;
    Widget signOut() => TextButton(
          onPressed: () => ref.read(syncProvider.notifier).disconnect(),
          child: Text(s.signOut, style: T.tx(14, FontWeight.w700, T.textDim)),
        );
    if (pin && !usePassword) {
      return LockScreen(
        onUnlocked: widget.onUnlocked,
        footer: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Wrap(alignment: WrapAlignment.center, spacing: 8, children: [
            TextButton(onPressed: () => setState(() => usePassword = true), child: Text(s.usePassword)),
            signOut(),
          ]),
        ),
      );
    }
    return _PasswordLock(
      onUnlocked: widget.onUnlocked,
      footer: Wrap(alignment: WrapAlignment.center, spacing: 8, children: [
        if (pin) TextButton(onPressed: () => setState(() => usePassword = false), child: Text(s.webPin)),
        signOut(),
      ]),
    );
  }
}

/// Desbloquear con la contraseña de la cuenta (la comprueba el servidor; tras muchos fallos cierra la sesión).
class _PasswordLock extends ConsumerStatefulWidget {
  final VoidCallback onUnlocked;
  final Widget footer;
  const _PasswordLock({required this.onUnlocked, required this.footer});

  @override
  ConsumerState<_PasswordLock> createState() => _PasswordLockState();
}

class _PasswordLockState extends ConsumerState<_PasswordLock> {
  final ctrl = TextEditingController();
  final focus = FocusNode();
  String? error;
  bool busy = false;

  @override
  void dispose() {
    ctrl.dispose();
    focus.dispose();
    super.dispose();
  }

  /// El formulario HTML (en el navegador): lo que leen Bitwarden y los gestores de contraseñas.
  HtmlLockForm? form;

  Future<void> _go([String? typed]) async {
    final s = context.s;
    final session = ref.read(syncProvider).session;
    final password = typed ?? ctrl.text;
    if (busy || password.isEmpty || session == null) return;
    setState(() {
      busy = true;
      error = null;
    });
    form?.setBusy(true);
    try {
      await session.api().call('POST', '/api/auth/verify', {'password': password});
      ctrl.clear();
      form?.clear();
      widget.onUnlocked();
      return;
    } on SyncError catch (e) {
      DebugLog.add('bloqueo', 'web: contraseña ${e.code}');
      if (e.status == 401 || e.status == 429) {
        // La sesión se ha cerrado (demasiados fallos o desde otro sitio): fuera, sin dejar nada.
        if (mounted) setState(() => error = e.status == 429 ? s.unlockTooMany : s.webSessionClosed);
        await Future<void>.delayed(const Duration(seconds: 2));
        await ref.read(syncProvider.notifier).disconnect();
        return;
      }
      error = e.status == 403 ? s.wrongPassword : s.unlockOffline;
    } catch (_) {
      error = s.unlockOffline;
    }
    if (mounted) {
      setState(() => busy = false);
      form?.setBusy(false);
      // Lo escrito queda seleccionado (al teclear se sustituye) y el campo sigue con el foco.
      if (form != null) {
        form!.selectAll();
      } else {
        ctrl.selection = TextSelection(baseOffset: 0, extentOffset: ctrl.text.length);
        focus.requestFocus();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // El usuario de la sesión (al recargar, llega un poco después que esta pantalla): al formulario HTML.
    final username = ref.watch(syncProvider.select((x) => x.session?.username ?? ''));
    form?.setUsername(username);
    final s = context.s;
    final a = context.accent;
    return Material(
      color: T.bg,
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.lock_rounded, size: 40, color: a.color),
                const SizedBox(height: 12),
                Text(s.lockedTitle, textAlign: TextAlign.center, style: T.tx(20, FontWeight.w800, T.text)),
                const SizedBox(height: 6),
                Text(s.lockedPasswordSub, textAlign: TextAlign.center, style: T.tx(13, FontWeight.w500, T.textDim)),
                const SizedBox(height: 20),
                if (HtmlLockForm.supported) ...[
                  (form ??= HtmlLockForm(
                    username: username,
                    userLabel: s.syncUser,
                    passwordLabel: s.syncPassword,
                    buttonLabel: s.unlock,
                    colors: LockFormColors(field: _css(T.surf2), text: _css(T.text), dim: _css(T.textDim), accent: _css(a.color), onAccent: _css(a.ink)),
                    onSubmit: _go,
                  ))
                      .build(context),
                  if (error != null) Text(error!, textAlign: TextAlign.center, style: T.tx(13, FontWeight.w600, T.expense)),
                ] else ...[
                  AutofillGroup(
                    child: TextField(
                      controller: ctrl,
                      focusNode: focus,
                      autofocus: true,
                      obscureText: true,
                      readOnly: busy,
                      autofillHints: const [AutofillHints.password],
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _go(),
                      decoration: InputDecoration(labelText: s.syncPassword, errorText: error),
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(onPressed: busy ? null : _go, child: Text(s.unlock)),
                  ),
                ],
                const SizedBox(height: 8),
                widget.footer,
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

String _css(Color c) => 'rgba(${(c.r * 255).round()},${(c.g * 255).round()},${(c.b * 255).round()},${c.a.toStringAsFixed(3)})';

/// Ajustes → Seguridad en el cliente web: tras cuánto sin usar se bloquea y el PIN de este navegador.
class WebSecurityPanel extends ConsumerWidget {
  const WebSecurityPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.s;
    final repo = ref.read(repositoryProvider);
    final minutes = ref.watch(webLockMinutesProvider);
    final pin = ref.watch(settingsProvider.select((x) => x.lock));
    return Panel(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(s.webLockAfter, style: T.tx(15, FontWeight.w600, T.text)),
        const SizedBox(height: 2),
        Text(s.webLockAfterSub, style: T.tx(12, FontWeight.w500, T.textDim)),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final m in WebLockMinutes.options)
            ChoiceChip(
              label: Text(m == 0 ? s.lockNever : s.minutesShort(m)),
              selected: minutes == m,
              onSelected: (_) => ref.read(webLockMinutesProvider.notifier).set(m),
            ),
        ]),
        const SizedBox(height: 6),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(s.webPin, style: T.tx(15, FontWeight.w600, T.text)),
          subtitle: Text(s.webPinSub, style: T.tx(12, FontWeight.w500, T.textDim)),
          value: pin,
          onChanged: (v) async {
            if (v) {
              final p = await askNewPin(context);
              if (p == null) return;
              await AppLock.setPin(repo, p);
            }
            await ref.read(settingsProvider.notifier).setLock(v);
          },
        ),
        if (pin)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.pin_rounded, color: T.textDim),
            title: Text(s.changePin, style: T.tx(15, FontWeight.w600, T.text)),
            onTap: () async {
              final p = await askNewPin(context);
              if (p != null) await AppLock.setPin(repo, p);
            },
          ),
      ]),
    );
  }
}
