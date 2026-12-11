import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../admin/app.dart';
import '../admin/client.dart';
import '../platform/pinned_http.dart';
import '../state/sync_provider.dart';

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

class _AdminInAppPageState extends ConsumerState<AdminInAppPage> {
  late final AdminClient client;

  @override
  void initState() {
    super.initState();
    final session = ref.read(syncProvider).session;
    client = AdminClient(pinnedHttpClient(session?.pin), Uri.parse(widget.url));
  }

  @override
  void dispose() {
    client.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AdminApp(
        client: client,
        username: ref.read(syncProvider).session?.username,
        onClient: () => Navigator.of(context).maybePop(),
      );
}
