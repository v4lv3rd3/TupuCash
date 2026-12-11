import 'package:url_launcher/url_launcher.dart';

/// En el móvil, la dirección se abre en el navegador (el panel de administración no está en la app).
void goTo(String url) => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
