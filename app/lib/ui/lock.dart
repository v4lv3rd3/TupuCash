import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pointycastle/export.dart' show SHA256Digest;

import '../core/debug_log.dart';
import '../data/repository.dart';
import '../l10n/strings.dart';
import '../state/providers.dart';
import 'theme.dart';
import 'widgets.dart';
import 'guide.dart';

/// Bloqueo de la app (SPEC §14): PIN propio (guardado como hash con sal, nunca en claro) y, si el móvil la tiene,
/// huella o cara. Se pide al abrir y al volver tras 1 minuto fuera.
///
/// Contra quien prueba PIN a ciegas: el PIN solo se comprueba entero (se guarda su longitud) y, tras [freeTries]
/// fallos seguidos, cada fallo obliga a esperar el doble que el anterior (30 s, 1 min, 2 min… hasta [maxWait]).
/// Los fallos y la espera se guardan, así que cerrar la app no los borra.
class AppLock {
  /// Fallos seguidos permitidos sin esperar.
  static const freeTries = 5;

  /// Espera máxima entre intentos.
  static const maxWait = Duration(hours: 1);

  /// Espera tras [fails] fallos seguidos.
  static Duration waitAfter(int fails) {
    if (fails < freeTries) return Duration.zero;
    final seconds = 30 * (1 << min(fails - freeTries, 7));
    return Duration(seconds: min(seconds, maxWait.inSeconds));
  }

  static String _hash(String salt, String pin) {
    final d = SHA256Digest().process(Uint8List.fromList(utf8.encode('$salt:$pin')));
    return d.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  static Future<void> setPin(Repository repo, String pin) async {
    final r = Random.secure();
    final salt = List.generate(16, (_) => r.nextInt(256)).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    await repo.setPref('lockSalt', salt);
    await repo.setPref('lockPin', _hash(salt, pin));
    await repo.setPref('lockLen', '${pin.length}');
    await _clearFails(repo);
  }

  static Future<bool> check(Repository repo, String pin) async {
    final p = await repo.readPrefs();
    final salt = p['lockSalt'], hash = p['lockPin'];
    return salt != null && hash != null && _hash(salt, pin) == hash;
  }

  /// Cifras del PIN; null si se eligió con una versión anterior, que no la guardaba.
  static Future<int?> pinLength(Repository repo) async => int.tryParse((await repo.readPrefs())['lockLen'] ?? '');

  /// Hasta cuándo hay que esperar para volver a probar un PIN (null si ya se puede).
  static Future<DateTime?> blockedUntil(Repository repo, {DateTime? now}) async {
    final ms = int.tryParse((await repo.readPrefs())['lockUntil'] ?? '') ?? 0;
    if (ms == 0) return null;
    final t = now ?? DateTime.now();
    var until = DateTime.fromMillisecondsSinceEpoch(ms);
    if (until.difference(t) > maxWait) {
      // El reloj del móvil se atrasó: la espera no pasa nunca del máximo.
      until = t.add(maxWait);
      await repo.setPref('lockUntil', '${until.millisecondsSinceEpoch}');
    }
    return until.isAfter(t) ? until : null;
  }

  /// Un intento con el PIN completo. Si falla, cuenta el fallo y fija la espera que toque; mientras haya que esperar,
  /// no se comprueba ninguno (ni el bueno). Devuelve si es correcto.
  static Future<bool> attempt(Repository repo, String pin, {DateTime? now}) async {
    final t = now ?? DateTime.now();
    if (await blockedUntil(repo, now: t) != null) return false;
    if (await check(repo, pin)) {
      await unlocked(repo, pinLength: pin.length);
      return true;
    }
    final fails = (int.tryParse((await repo.readPrefs())['lockFails'] ?? '') ?? 0) + 1;
    await repo.setPref('lockFails', '$fails');
    final wait = waitAfter(fails);
    if (wait > Duration.zero) await repo.setPref('lockUntil', '${t.add(wait).millisecondsSinceEpoch}');
    return false;
  }

  /// Desbloqueo correcto (con PIN o huella): se olvidan los fallos. Con PIN se guarda su longitud (por si era de una
  /// versión anterior, que no la guardaba).
  static Future<void> unlocked(Repository repo, {int? pinLength}) async {
    await _clearFails(repo);
    if (pinLength != null) await repo.setPref('lockLen', '$pinLength');
  }

  static Future<void> _clearFails(Repository repo) async {
    await repo.setPref('lockFails', '0');
    await repo.setPref('lockUntil', '0');
  }

  /// ¿Hay huella o cara configurada en el móvil?
  static Future<bool> biometricsAvailable() async {
    try {
      final a = LocalAuthentication();
      return await a.canCheckBiometrics && await a.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  /// Pide la huella. Devuelve null si es correcta; si no, el motivo (`userCanceled`, `systemCanceled`, `uiUnavailable`,
  /// `authInProgress`, `temporaryLockout`…). Sin `persistAcrossBackgrounding`: una petición que se quede colgando al
  /// salir de la app podría tapar la pantalla de bloqueo sin verse.
  static Future<String?> biometric(String reason) async {
    try {
      final ok = await LocalAuthentication().authenticate(localizedReason: reason, biometricOnly: true);
      return ok ? null : 'failed';
    } on LocalAuthException catch (e) {
      return e.code.name;
    } catch (e) {
      return e.runtimeType.toString();
    }
  }

  /// Cancela una petición de huella en curso (al salir de la app).
  static Future<void> stopBiometric() async {
    try {
      await LocalAuthentication().stopAuthentication();
    } catch (_) {}
  }
}

/// La app volvió a primer plano: la pantalla de bloqueo vuelve a ofrecer la huella (si la petición anterior se canceló).
final lockResumed = ValueNotifier<int>(0);

/// Envuelve la app: si el bloqueo está activo, la tapa hasta que se desbloquea.
///
/// Va en `MaterialApp.builder`, por encima del `Navigator`: así tapa también las pantallas abiertas encima de Inicio
/// (el apunte rápido que abre el widget, informes, cuentas…) y los diálogos. Ahí no hay `Overlay`: la pantalla de
/// bloqueo no puede usar nada que lo necesite (p. ej. `Tooltip`).
class LockGate extends ConsumerStatefulWidget {
  final Widget child;
  const LockGate({super.key, required this.child});

  @override
  ConsumerState<LockGate> createState() => _LockGateState();
}

class _LockGateState extends ConsumerState<LockGate> with WidgetsBindingObserver {
  late bool locked = ref.read(settingsProvider).lock;
  DateTime? leftAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!ref.read(settingsProvider).lock) return;
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      leftAt ??= DateTime.now();
      if (locked) AppLock.stopBiometric();
    } else if (state == AppLifecycleState.resumed) {
      final away = leftAt == null ? Duration.zero : DateTime.now().difference(leftAt!);
      leftAt = null;
      if (away >= const Duration(minutes: 1) && !locked) {
        DebugLog.add('bloqueo', 'se bloquea al volver (${away.inMinutes} min fuera)');
        setState(() => locked = true);
      } else if (locked) {
        lockResumed.value++;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    appLocked.value = locked; // la guía no se dibuja encima del bloqueo
    return Stack(children: [
      // Bloqueada: lo de debajo ni se lee (lectores de pantalla), ni recibe toques, ni conserva el foco (un campo de
      // texto abierto debajo no puede seguir recibiendo lo que se teclea).
      ExcludeSemantics(
        excluding: locked,
        child: IgnorePointer(ignoring: locked, child: ExcludeFocus(excluding: locked, child: widget.child)),
      ),
      if (locked)
        Positioned.fill(
          child: LockScreen(onUnlocked: () {
            DebugLog.add('bloqueo', 'desbloqueada');
            setState(() => locked = false);
          }),
        ),
    ]);
  }
}

class LockScreen extends ConsumerStatefulWidget {
  final VoidCallback onUnlocked;

  /// Debajo del teclado (cliente web: usar la contraseña, cerrar sesión).
  final Widget? footer;
  const LockScreen({super.key, required this.onUnlocked, this.footer});

  @override
  ConsumerState<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends ConsumerState<LockScreen> {
  String pin = '';
  bool wrong = false;
  bool bio = false;
  bool busy = false; // comprobando un intento: no se aceptan más teclas

  /// Cifras del PIN (se comprueba al llegar a ellas). null: PIN de una versión anterior, sin longitud guardada.
  int? pinLength;

  /// Demasiados fallos: hasta cuándo hay que esperar (null si se puede probar).
  DateTime? waitUntil;
  Timer? _tick;

  /// Aviso de que algo no ha funcionado (huella no disponible, PIN que no se ha podido comprobar…).
  String? problem;

  /// Plazo para leer o guardar el estado del bloqueo: si se pasa, se avisa en vez de quedarse esperando sin más.
  static const _limit = Duration(seconds: 6);

  @override
  void initState() {
    super.initState();
    lockResumed.addListener(_onResumed);
    DebugLog.add('bloqueo', 'pantalla de bloqueo');
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _loadState();
      await _tryBio(auto: true);
    });
  }

  @override
  void dispose() {
    lockResumed.removeListener(_onResumed);
    _tick?.cancel();
    super.dispose();
  }

  /// Al volver a la app con la pantalla de bloqueo puesta: se ofrece otra vez la huella.
  void _onResumed() => _tryBio(auto: true);

  Future<void> _loadState() async {
    final repo = ref.read(repositoryProvider);
    try {
      final len = await AppLock.pinLength(repo).timeout(_limit);
      final until = await AppLock.blockedUntil(repo).timeout(_limit);
      if (!mounted) return;
      setState(() {
        pinLength = len;
        if (problem == _s.lockCheckFailed) problem = null;
      });
      _waitTill(until);
    } catch (e, st) {
      DebugLog.error('bloqueo', e, st, 'no se pudo leer el estado');
      if (mounted) setState(() => problem = _s.lockCheckFailed);
    }
  }

  S get _s => context.s;

  /// Cuenta atrás de la espera (se redibuja cada segundo hasta que se puede volver a probar).
  void _waitTill(DateTime? until) {
    _tick?.cancel();
    setState(() => waitUntil = until);
    if (until == null) return;
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        if (!DateTime.now().isBefore(until)) {
          _tick?.cancel();
          waitUntil = null;
          wrong = false;
        }
      });
    });
  }

  int get _secondsLeft => waitUntil == null ? 0 : max(1, (waitUntil!.difference(DateTime.now()).inMilliseconds / 1000).ceil());

  bool _bioRunning = false;

  /// [auto]: al aparecer la pantalla o al volver a la app. Se espera un momento a que la app esté de verdad delante
  /// (si se pide mientras el móvil aún se desbloquea, Android la cancela sin avisar).
  Future<void> _tryBio({bool auto = false}) async {
    if (!mounted || _bioRunning) return;
    final repo = ref.read(repositoryProvider);
    try {
      final prefs = await repo.readPrefs().timeout(_limit);
      if (prefs['lockBio'] != '1' || !await AppLock.biometricsAvailable()) return;
    } catch (_) {
      return;
    }
    if (mounted) setState(() => bio = true);
    if (auto) {
      await Future<void>.delayed(const Duration(milliseconds: 600));
      if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) return;
    }
    if (!mounted) return;
    _bioRunning = true;
    final why = await AppLock.biometric(context.s.unlockReason);
    _bioRunning = false;
    DebugLog.add('bloqueo', 'huella: ${why ?? 'correcta'}');
    if (why == null) {
      // Primero se entra; lo de olvidar los fallos se guarda después (si la base tardara, no deja fuera a nadie).
      widget.onUnlocked();
      AppLock.unlocked(repo).timeout(_limit).catchError((Object e) => DebugLog.error('bloqueo', e, null, 'al guardar el desbloqueo'));
      return;
    }
    // Cancelada por la persona: nada que decir. Cualquier otro motivo se explica (y queda el PIN).
    if (why != 'userCanceled' && mounted) {
      setState(() => problem = why == 'temporaryLockout' || why == 'biometricLockout' ? context.s.bioLocked : context.s.bioUnavailable);
    }
  }

  Future<void> _key(String k) async {
    if (busy || waitUntil != null) return;
    HapticFeedback.selectionClick();
    setState(() {
      wrong = false;
      pin = k == '⌫' ? (pin.isEmpty ? '' : pin.substring(0, pin.length - 1)) : (pin.length < 8 ? pin + k : pin);
    });
    if (k == '⌫') return;
    final repo = ref.read(repositoryProvider);
    final len = pinLength;
    if (len != null) {
      if (pin.length >= len) await _attempt(repo, pin);
    } else if (pin.length >= 4 && await _legacyCheck(repo, pin)) {
      // PIN de una versión anterior: se acepta en cuanto se completa y desde entonces se guarda su longitud.
      await _attempt(repo, pin);
    } else if (pin.length == 8) {
      await _attempt(repo, pin);
    }
  }

  /// PIN de una versión anterior (sin longitud guardada): se mira si lo escrito ya es el PIN. Si no se puede comprobar,
  /// se avisa y se vacía lo escrito (para no sumar cifras al reintentar).
  Future<bool> _legacyCheck(Repository repo, String tried) async {
    try {
      return await AppLock.check(repo, tried).timeout(_limit);
    } catch (e, st) {
      DebugLog.error('bloqueo', e, st, 'no se pudo comprobar el PIN');
      if (mounted) {
        setState(() {
          pin = '';
          problem = context.s.lockCheckFailed;
        });
      }
      return false;
    }
  }

  /// Comprueba el PIN escrito: si es correcto desbloquea; si no, lo borra y, si toca, empieza la espera.
  Future<void> _attempt(Repository repo, String tried) async {
    setState(() {
      busy = true;
      problem = null;
    });
    final bool ok;
    try {
      ok = await AppLock.attempt(repo, tried).timeout(_limit);
    } catch (e, st) {
      DebugLog.error('bloqueo', e, st, 'no se pudo comprobar el PIN');
      if (mounted) {
        setState(() {
          busy = false;
          pin = '';
          problem = context.s.lockCheckFailed;
        });
      }
      return;
    }
    DebugLog.add('bloqueo', 'PIN ${ok ? 'correcto' : 'incorrecto'}');
    if (ok) {
      if (mounted) setState(() => busy = false);
      widget.onUnlocked();
      return;
    }
    DateTime? until;
    try {
      until = await AppLock.blockedUntil(repo).timeout(_limit);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      busy = false;
      wrong = true;
      pin = '';
    });
    _waitTill(until);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final a = context.accent;
    return Material(
      color: T.bg,
      child: Focus(autofocus: true, onKeyEvent: _physicalKey, child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.lock_rounded, size: 40, color: a.color),
                const SizedBox(height: 12),
                Text(s.enterPin, style: T.tx(20, FontWeight.w800, T.text)),
                const SizedBox(height: 16),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  for (var i = 0; i < (pin.length < 4 ? 4 : pin.length); i++)
                    Container(
                      width: 14,
                      height: 14,
                      margin: const EdgeInsets.symmetric(horizontal: 6),
                      decoration: BoxDecoration(shape: BoxShape.circle, color: i < pin.length ? a.color : T.surf3),
                    ),
                ]),
                if (problem != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Column(children: [
                      Text(problem!, textAlign: TextAlign.center, style: T.tx(13, FontWeight.w700, T.warning)),
                      if (problem == context.s.lockCheckFailed)
                        TextButton(onPressed: _loadState, child: Text(context.s.retry)),
                    ]),
                  ),
                SizedBox(
                  height: 28,
                  child: waitUntil != null
                      ? Center(child: Text(s.pinWait(_secondsLeft), style: T.tx(13, FontWeight.w700, T.expense)))
                      : wrong
                          ? Center(child: Text(s.wrongPin, style: T.tx(13, FontWeight.w700, T.expense)))
                          : null,
                ),
                PinPad(onKey: _key, bioIcon: bio ? _tryBio : null, enabled: waitUntil == null),
                ?widget.footer,
              ]),
            ),
          ),
        ),
      )),
    );
  }

  /// Con teclado (ordenador): las cifras y borrar también valen.
  KeyEventResult _physicalKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final ch = e.character;
    if (ch != null && RegExp(r'^[0-9]$').hasMatch(ch)) {
      _key(ch);
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.backspace) {
      _key('⌫');
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }
}

/// Teclado numérico del PIN.
class PinPad extends StatelessWidget {
  final ValueChanged<String> onKey;
  final VoidCallback? bioIcon;

  /// false: teclas apagadas (hay que esperar tras demasiados fallos). La huella sigue disponible.
  final bool enabled;
  const PinPad({super.key, required this.onKey, this.bioIcon, this.enabled = true});

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    Widget key(String k) => Padding(
          padding: const EdgeInsets.all(6),
          child: Opacity(
            opacity: enabled ? 1 : 0.35,
            child: Material(
              color: T.surf2,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: enabled ? () => onKey(k) : null,
                child: SizedBox(
                  width: 72,
                  height: 72,
                  child: Center(
                    child: k == '⌫'
                        ? Icon(Icons.backspace_outlined, color: T.text, semanticLabel: s.delete)
                        : Text(k, style: T.tx(26, FontWeight.w700, T.text)),
                  ),
                ),
              ),
            ),
          ),
        );
    return Column(children: [
      for (final row in const [['1', '2', '3'], ['4', '5', '6'], ['7', '8', '9']]) Row(mainAxisAlignment: MainAxisAlignment.center, children: [for (final k in row) key(k)]),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        SizedBox(
          width: 84,
          height: 84,
          // Sin `tooltip`: la pantalla de bloqueo está por encima del Navigator, donde no hay Overlay. El nombre para
          // lectores de pantalla va en el propio icono.
          child: bioIcon == null
              ? null
              : IconButton(onPressed: bioIcon, icon: Icon(Icons.fingerprint_rounded, size: 36, semanticLabel: s.useBiometrics)),
        ),
        key('0'),
        key('⌫'),
      ]),
    ]);
  }
}

/// Elegir un PIN nuevo (dos veces). Devuelve el PIN o null.
Future<String?> askNewPin(BuildContext context) => Navigator.push<String>(context, appPageRoute(name: 'NewPinPage', builder: (_) => const _NewPinPage()));

class _NewPinPage extends StatefulWidget {
  const _NewPinPage();

  @override
  State<_NewPinPage> createState() => _NewPinPageState();
}

class _NewPinPageState extends State<_NewPinPage> {
  String first = '', pin = '';
  bool confirming = false, mismatch = false;

  void _key(String k) {
    setState(() {
      mismatch = false;
      pin = k == '⌫' ? (pin.isEmpty ? '' : pin.substring(0, pin.length - 1)) : (pin.length < 8 ? pin + k : pin);
    });
  }

  void _next() {
    if (pin.length < 4) return;
    if (!confirming) {
      setState(() {
        first = pin;
        pin = '';
        confirming = true;
      });
    } else if (pin == first) {
      Navigator.pop(context, pin);
    } else {
      setState(() {
        mismatch = true;
        confirming = false;
        first = '';
        pin = '';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final a = context.accent;
    return Scaffold(
      appBar: AppBar(backgroundColor: T.bg, title: Text(s.setPin, style: T.tx(20, FontWeight.w800, T.text))),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(confirming ? s.repeatPin : s.newPinHint, textAlign: TextAlign.center, style: T.tx(16, FontWeight.w700, T.text)),
            const SizedBox(height: 16),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (var i = 0; i < (pin.length < 4 ? 4 : pin.length); i++)
                Container(
                  width: 14,
                  height: 14,
                  margin: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(shape: BoxShape.circle, color: i < pin.length ? a.color : T.surf3),
                ),
            ]),
            SizedBox(height: 28, child: mismatch ? Center(child: Text(s.pinMismatch, style: T.tx(13, FontWeight.w700, T.expense))) : null),
            PinPad(onKey: _key),
            const SizedBox(height: 12),
            FilledButton(onPressed: pin.length >= 4 ? _next : null, child: Text(confirming ? s.save : s.next)),
            const SizedBox(height: 12),
            Text(s.pinWarning, textAlign: TextAlign.center, style: T.tx(12, FontWeight.w500, T.textDim)),
          ]),
        ),
      ),
    );
  }
}

/// Más → Seguridad: activar el bloqueo (pide un PIN), huella y cambiar el PIN.
class SecurityPanel extends ConsumerStatefulWidget {
  const SecurityPanel({super.key});

  @override
  ConsumerState<SecurityPanel> createState() => _SecurityPanelState();
}

class _SecurityPanelState extends ConsumerState<SecurityPanel> {
  bool bioAvailable = false;
  bool bio = false;

  @override
  void initState() {
    super.initState();
    final repo = ref.read(repositoryProvider);
    () async {
      final av = await AppLock.biometricsAvailable();
      final p = await repo.readPrefs();
      if (mounted) {
        setState(() {
          bioAvailable = av;
          bio = p['lockBio'] == '1';
        });
      }
    }();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final repo = ref.read(repositoryProvider);
    final on = ref.watch(settingsProvider.select((x) => x.lock));
    return Panel(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(children: [
        SwitchListTile(
          secondary: Icon(Icons.lock_rounded, color: T.textDim),
          title: Text(s.lockApp, style: T.tx(15, FontWeight.w600, T.text)),
          subtitle: Text(s.lockAppSub, style: T.tx(12, FontWeight.w500, T.textDim)),
          value: on,
          onChanged: (v) async {
            if (v) {
              final pin = await askNewPin(context);
              if (pin == null) return;
              await AppLock.setPin(repo, pin);
            }
            await ref.read(settingsProvider.notifier).setLock(v);
          },
        ),
        if (on && bioAvailable)
          SwitchListTile(
            secondary: Icon(Icons.fingerprint_rounded, color: T.textDim),
            title: Text(s.useBiometrics, style: T.tx(15, FontWeight.w600, T.text)),
            // La cara solo si el móvil deja usarla en apps (muchos Android solo la usan para desbloquear el propio móvil).
            subtitle: Text(s.useBiometricsSub, style: T.tx(12, FontWeight.w500, T.textDim)),
            value: bio,
            onChanged: (v) async {
              await repo.setPref('lockBio', v ? '1' : '0');
              setState(() => bio = v);
            },
          ),
        if (on)
          ListTile(
            leading: Icon(Icons.pin_rounded, color: T.textDim),
            title: Text(s.changePin, style: T.tx(15, FontWeight.w600, T.text)),
            onTap: () async {
              final pin = await askNewPin(context);
              if (pin != null) await AppLock.setPin(repo, pin);
            },
          ),
      ]),
    );
  }
}
