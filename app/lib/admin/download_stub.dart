import 'package:url_launcher/url_launcher.dart';

/// Fuera del navegador (tests) no hay descargas.
void browserDownload(String url) {}

/// Fuera del navegador se entra con la pantalla de Flutter.
const htmlLogin = false;
void goToLogin() {}

/// Fuera del navegador (el panel dentro de la app) no hay página que recargar; las direcciones se abren con el sistema.
void reloadPage() {}
void openUrl(String url) => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
