import 'package:material_ui/material_ui.dart';

import '../ui/kit.dart';
import '../ui/otp_field.dart';
import '../ui/theme.dart';
import 'admin_strings.dart';
import 'client.dart';
import 'download_stub.dart' if (dart.library.js_interop) 'download_web.dart';
import 'pages.dart';
import 'perf_page.dart';
import '../platform/open_url.dart';
import '../ui/app_switch.dart';

/// Color de acento del panel (se guarda en el servidor, por administrador).
final adminAccent = ValueNotifier<String>('green');

/// Panel de administración del servidor (Flutter web), con el mismo aspecto que la app.
class AdminApp extends StatefulWidget {
  final AdminClient client;

  /// Dentro de la app: el usuario ya conocido (para entrar) y cómo volver a la app (el selector «Cliente»).
  final String? username;
  final VoidCallback? onClient;
  const AdminApp({super.key, required this.client, this.username, this.onClient});

  @override
  State<AdminApp> createState() => AdminAppState();
}

class AdminAppState extends State<AdminApp> with WidgetsBindingObserver {
  final _nav = GlobalKey<NavigatorState>();
  final _shell = GlobalKey<_AdminShellState>();

  /// «Atrás» dentro de la app (Android). Ahí el panel va en una página de la app, y Flutter le da «atrás» primero a la
  /// app, que cerraría el panel entero (aunque hubiera un diálogo abierto o se pudiera volver a otra sección). La
  /// página lo para y pregunta aquí: se cierra lo que haya encima (diálogo, página, menú lateral) o se vuelve a la
  /// sección anterior; si no queda nada, se queda en el panel (al cliente solo con «Cliente»). Devuelve false solo
  /// mientras no se ha entrado (en la entrada no hay botón «Cliente»): entonces sí se sale.
  Future<bool> back() async {
    final nav = _nav.currentState;
    if (nav != null && await nav.maybePop()) return true;
    final shell = _shell.currentState;
    if (shell == null) return false;
    shell._back();
    return true;
  }
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  Map<String, dynamic>? user;
  bool checking = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.client.onUnauthorized = () {
      if (user == null) return;
      if (htmlLogin) return goToLogin();
      setState(() => user = null);
      final ctx = _nav.currentContext;
      if (ctx != null) _messenger.currentState?.showSnackBar(notice(AdminS.of(ctx).sessionExpired, kind: NoticeKind.warning));
    };
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Tema claro u oscuro según el navegador.
  @override
  void didChangePlatformBrightness() => setState(() {});

  Future<void> _check() async {
    try {
      final r = await widget.client.get('session');
      user = (r['user'] as Map).cast<String, dynamic>();
      adminAccent.value = r['accent'] as String? ?? 'green';
    } catch (_) {
      user = null;
    }
    if (user == null && htmlLogin) return goToLogin();
    if (mounted) setState(() => checking = false);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(valueListenable: adminAccent, builder: (context, accent, _) => _build(accent));

  Widget _build(String accent) {
    // En el navegador, el claro u oscuro del sistema; dentro de la app, el de la app (no se toca su ajuste).
    if (widget.onClient == null) T.light = WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.light;
    final theme = buildTheme(Accent.byKey(accent));
    return MaterialApp(
      title: 'TupuCash · Admin',
      debugShowCheckedModeBanner: false,
      navigatorKey: _nav,
      scaffoldMessengerKey: _messenger,
      theme: theme,
      darkTheme: theme,
      themeMode: T.light ? ThemeMode.light : ThemeMode.dark,
      supportedLocales: const [Locale('es'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: checking
          ? Scaffold(backgroundColor: T.bg, body: const Center(child: CircularProgressIndicator()))
          : user == null
              ? LoginPage(client: widget.client, username: widget.username, onIn: (u) => setState(() => user = u))
              : AdminShell(
                  key: _shell,
                  client: widget.client,
                  user: user!,
                  onClient: widget.onClient,
                  onOut: () async {
                    try {
                      await widget.client.post('logout');
                    } catch (_) {}
                    if (htmlLogin) return goToLogin();
                    setState(() => user = null);
                  },
                ),
    );
  }
}

/// Entrar: usuario y contraseña de un administrador.
class LoginPage extends StatefulWidget {
  final AdminClient client;
  final String? username;
  final void Function(Map<String, dynamic> user) onIn;
  const LoginPage({super.key, required this.client, this.username, required this.onIn});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  late final user = TextEditingController(text: widget.username ?? '');
  final pass = TextEditingController(), otp = TextEditingController();
  String? error;
  bool busy = false;

  /// El servidor ha pedido el código de la verificación en dos pasos; [recovery]: se escribe uno de recuperación.
  bool needOtp = false, recovery = false;

  Future<void> _go() async {
    if (busy || user.text.trim().isEmpty || pass.text.isEmpty) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final r = await widget.client.post('login', {
        'username': user.text.trim(),
        'password': pass.text,
        if (needOtp) 'otp': otp.text.trim(),
      });
      widget.onIn((r['user'] as Map).cast<String, dynamic>());
    } on AdminError catch (e) {
      if (e.code == 'otp_required' || e.code == 'bad_otp') {
        if (mounted) {
          setState(() {
            needOtp = true;
            otp.clear();
            error = e.code == 'bad_otp' ? context.a.tfBadOtp : context.a.tfNeedOtp;
          });
        }
        return;
      }
      if (mounted) setState(() => error = context.a.error(e.code, e.message));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.a;
    final ac = context.accent;
    return Scaffold(
      backgroundColor: T.bg,
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Panel(
              padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
              child: AutofillGroup(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(color: ac.container, borderRadius: BorderRadius.circular(15)),
                      child: Icon(Icons.admin_panel_settings_rounded, color: ac.color),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(s.appName, style: T.tx(22, FontWeight.w800, T.text)),
                        Text(s.title, style: T.tx(14, FontWeight.w600, T.textDim)),
                      ]),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  Text(s.loginSub, style: T.tx(13, FontWeight.w500, T.textDim)),
                  const SizedBox(height: 20),
                  TextField(
                    controller: user,
                    autofocus: widget.username == null,
                    autofillHints: const [AutofillHints.username],
                    decoration: InputDecoration(labelText: s.username),
                    textInputAction: TextInputAction.next,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: pass,
                    obscureText: true,
                    autofillHints: const [AutofillHints.password],
                    decoration: InputDecoration(labelText: s.password),
                    onSubmitted: (_) => _go(),
                  ),
                  if (needOtp) ...[
                    const SizedBox(height: 12),
                    otpField(otp,
                        label: recovery ? s.tfRecoveryCode : s.tfCode, recovery: recovery, onSubmitted: (_) => _go()),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: () => setState(() {
                          recovery = !recovery;
                          otp.clear();
                        }),
                        child: Text(recovery ? s.tfUseApp : s.tfUseRecovery),
                      ),
                    ),
                  ],
                  if (error != null) ...[
                    const SizedBox(height: 12),
                    Text(error!, style: T.tx(13, FontWeight.w600, T.expense)),
                  ],
                  const SizedBox(height: 20),
                  SizedBox(
                    height: 50,
                    child: FilledButton(
                      onPressed: busy ? null : _go,
                      child: busy
                          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                          : Text(s.login, style: T.tx(16, FontWeight.w800)),
                    ),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Las secciones del panel: raíl lateral en pantallas anchas, menú en estrechas.
class AdminShell extends StatefulWidget {
  final AdminClient client;
  final Map<String, dynamic> user;
  final VoidCallback onOut;

  /// Dentro de la app: volver a ella con el selector «Cliente» (en el navegador, la dirección del cliente).
  final VoidCallback? onClient;
  const AdminShell({super.key, required this.client, required this.user, required this.onOut, this.onClient});

  @override
  State<AdminShell> createState() => _AdminShellState();
}

/// «Atrás» del navegador (y el gesto de Android): Flutter ya cierra solo las páginas y diálogos abiertos encima; sin
/// nada encima, aquí se cierra el menú lateral o se vuelve a la sección anterior, en vez de salir del panel.
class _AdminShellState extends State<AdminShell> with WidgetsBindingObserver {
  int index = 0;

  @override
  Future<bool> didPopRoute() async {
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return false; // hay algo encima: lo cierra Flutter
    return _back();
  }

  /// Secciones por las que se ha pasado (para «atrás» del navegador).
  final _visited = <int>[];
  final _scaffold = GlobalKey<ScaffoldState>();

  void _go(int i) {
    if (i == index) return;
    // Sin repetir (ir y volver entre dos no alarga el camino de vuelta) y con un tope.
    _visited
      ..remove(index)
      ..remove(i)
      ..add(index);
    if (_visited.length > 10) _visited.removeAt(0);
    setState(() => index = i);
  }

  /// «Atrás» del navegador sin nada encima: cerrar el menú o volver a la sección anterior.
  bool _back() {
    if (_scaffold.currentState?.isDrawerOpen ?? false) {
      _scaffold.currentState!.closeDrawer();
      return true;
    }
    if (_visited.isEmpty || !mounted) return false;
    setState(() => index = _visited.removeLast());
    return true;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Enlace al cliente web (la misma dirección con su puerto), si el servidor lo sirve.
  String? clientUrl;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.client.get('session').then((r) {
      final u = Uri.tryParse(r['clientUrl'] as String? ?? '');
      if (mounted && u != null && (u.scheme == 'https' || u.scheme == 'http') && u.host.isNotEmpty) setState(() => clientUrl = u.toString());
    }).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final s = context.a;
    final ac = context.accent;
    final sections = <(IconData, String, Widget Function())>[
      (Icons.dashboard_rounded, s.summary, () => SummaryPage(client: widget.client, go: _go)),
      (Icons.people_alt_rounded, s.users, () => UsersPage(client: widget.client, me: widget.user['id'] as String)),
      (Icons.savings_rounded, s.jars, () => JarsPage(client: widget.client)),
      (Icons.confirmation_number_rounded, s.invites, () => InvitesPage(client: widget.client)),
      (Icons.backup_rounded, s.backups, () => BackupsPage(client: widget.client)),
      (Icons.bug_report_rounded, s.errorsShort, () => ErrorsPage(client: widget.client)),
      (Icons.speed_rounded, s.perf, () => PerfPage(client: widget.client)),
      (Icons.tune_rounded, s.settings, () => SettingsPage(client: widget.client)),
      (Icons.history_rounded, s.audit, () => AuditPage(client: widget.client)),
    ];
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final page = KeyedSubtree(key: ValueKey(index), child: sections[index].$3());
    final header = AppBar(
      backgroundColor: T.bg,
      title: Row(children: [
        Flexible(child: Text(sections[index].$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.tx(20, FontWeight.w800, T.text))),
      ]),
      actions: [
        // En pantallas estrechas no cabe el nombre junto a los botones.
        if (MediaQuery.sizeOf(context).width >= 400)
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Center(child: Text(widget.user['username'] as String, style: T.tx(13, FontWeight.w600, T.textDim))),
          ),
        IconButton(tooltip: s.logout, onPressed: widget.onOut, icon: const Icon(Icons.logout_rounded)),
        const SizedBox(width: 8),
      ],
    );
    Widget item(int i) {
      final (icon, label, _) = sections[i];
      final on = i == index;
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
        child: Material(
          color: on ? ac.container : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () {
              _go(i);
              if (!wide) Navigator.of(context).maybePop();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(children: [
                Icon(icon, size: 22, color: on ? ac.light : T.textDim),
                const SizedBox(width: 14),
                Expanded(child: Text(label, style: T.tx(15, on ? FontWeight.w800 : FontWeight.w600, on ? T.text : T.textDim))),
              ]),
            ),
          ),
        ),
      );
    }

    final menu = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(22, 22, 16, 18),
        child: Row(children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(color: ac.container, borderRadius: BorderRadius.circular(12)),
            child: Icon(Icons.admin_panel_settings_rounded, color: ac.color, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s.appName, style: T.tx(17, FontWeight.w800, T.text)),
              Text(s.title, style: T.tx(12, FontWeight.w600, T.textDim)),
            ]),
          ),
        ]),
      ),
      Expanded(child: SingleChildScrollView(child: Column(children: [for (var i = 0; i < sections.length; i++) item(i)]))),
      // Abajo del todo: cambiar al cliente web (misma pestaña, su puerto).
      if (clientUrl != null || widget.onClient != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
          child: Center(
            child: AppSwitch(
              inAdmin: true,
              clientLabel: s.clientApp,
              adminLabel: s.adminApp,
              onSwitch: widget.onClient ?? () => goTo(clientUrl!),
            ),
          ),
        ),
    ]);
    if (wide) {
      return Scaffold(
        backgroundColor: T.bg,
        body: Row(children: [
          Material(color: T.surf1, child: SizedBox(width: 250, child: SafeArea(child: menu))),
          Expanded(
            child: Scaffold(backgroundColor: T.bg, appBar: header, body: MaxWidth(width: 1100, child: page)),
          ),
        ]),
      );
    }
    return Scaffold(
      key: _scaffold,
      backgroundColor: T.bg,
      appBar: header,
      drawer: Drawer(backgroundColor: T.surf1, child: SafeArea(child: menu)),
      body: page,
    );
  }
}
