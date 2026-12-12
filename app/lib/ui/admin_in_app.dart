import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../admin/app.dart';
import '../admin/client.dart';
import '../platform/pinned_http.dart';
import '../state/sync_provider.dart';
import 'guide.dart' show appLocked;

/// El panel de administración dentro de la app (Android): las mismas pantallas que en el navegador, hablando con el
/// puerto del panel con el certificado que la app ya confirmó. Hay que entrar (contraseña y, si la tiene, el código de
/// la verificación en dos pasos), como en el navegador. «Cliente» (o atrás) vuelve a la app.
class AdminInAppPage extends ConsumerStatefulWidget {
  final String url;
  const AdminInAppPage({super.key, required this.url});

  static Future<void> open(BuildContext context, String url) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AdminInAppPage(url: url)));

  @override
  ConsumerState<AdminInAppPage> createState() => _AdminInAppPageState();
}

/// La sesión del panel se guarda un rato al salir (solo en memoria): si se vuelve antes de [keepFor], no se pide otra
/// vez la contraseña ni el código. Se tira al pasar ese rato, al bloquearse la app o al cambiar de servidor.
class KeptAdminSession {
  static const keepFor = Duration(minutes: 5);
  static AdminClient? _client;
  static String? _key;
  static Timer? _timer;
  static bool _listening = false;

  /// La guardada para [url], [pin] y [user] (y deja de contar el tiempo), o una nueva. Con otra cuenta (tras
  /// desconectar y entrar con otra) no vale la de antes.
  static AdminClient take(String url, String? pin, String? user) {
    _timer?.cancel();
    _timer = null;
    final key = '$url|$pin|$user';
    if (_client != null && _key == key) {
      final c = _client!;
      _client = null;
      return c;
    }
    drop();
    if (!_listening) {
      _listening = true;
      appLocked.addListener(() {
        if (appLocked.value) drop();
      });
    }
    _key = key;
    return AdminClient(pinnedHttpClient(pin), Uri.parse(url));
  }

  /// Al salir del panel: se guarda [keepFor].
  static void keep(AdminClient c) {
    _client = c;
    _timer?.cancel();
    _timer = Timer(keepFor, drop);
  }

  static void drop() {
    _timer?.cancel();
    _timer = null;
    _client?.close();
    _client = null;
  }
}

class _AdminInAppPageState extends ConsumerState<AdminInAppPage> {
  late final AdminClient client;

  @override
  void initState() {
    super.initState();
    final session = ref.read(syncProvider).session;
    client = KeptAdminSession.take(widget.url, session?.pin, session?.userId);
  }

  @override
  void dispose() {
    KeptAdminSession.keep(client);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AdminApp(
        client: client,
        username: ref.read(syncProvider).session?.username,
        onClient: () => Navigator.of(context).maybePop(),
      );
}
