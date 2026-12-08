import 'package:material_ui/material_ui.dart';

import 'admin/app.dart';
import 'admin/client.dart';

/// Panel de administración del servidor (Flutter web). Se compila aparte:
/// `flutter build web -t lib/admin_main.dart -o build/admin_web` y lo sirve el propio servidor en su puerto del panel.
void main() => runApp(AdminApp(client: AdminClient()));
