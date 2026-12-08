import 'package:web/web.dart' as web;

/// Descarga con el navegador (la cookie de sesión va sola: es el mismo origen).
void browserDownload(String url) {
  final a = web.document.createElement('a') as web.HTMLAnchorElement
    ..href = url
    ..download = '';
  web.document.body?.append(a);
  a.click();
  a.remove();
}

/// En el navegador se entra con `login.html`, un formulario HTML de verdad (los gestores de contraseñas lo rellenan).
const htmlLogin = true;
void goToLogin() => web.window.location.replace('login.html');

/// Recarga el panel (tras actualizar el servidor, para coger su web nueva).
void reloadPage() => web.window.location.reload();

/// Abre un enlace en otra pestaña, sin darle acceso a esta.
void openUrl(String url) => web.window.open(url, '_blank', 'noopener,noreferrer');
