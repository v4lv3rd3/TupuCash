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
