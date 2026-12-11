import 'package:shelf/shelf.dart';

/// Enlaces entre el cliente web y el panel (SPEC §10.3): la misma dirección por la que se ha llegado, con el puerto del
/// otro. Nunca se hace de túnel: si desde donde estás no llegas a ese puerto (no lo has abierto, o no quieres que se
/// llegue), el enlace no abre nada. Con un proxy delante (otro dominio u otra ruta), la dirección se pone a mano
/// (`TUPUCASH_ADMIN_URL`, `TUPUCASH_CLIENT_URL`).
/// [tls]: si el servidor cifra (si no, http: un servidor sin TLS en casa sirve los dos puertos sin cifrar).
String? sameHostUrl(Request q, int port, {String? override, bool tls = true}) {
  if (override != null) return _clean(override);
  final u = q.requestedUri;
  if (u.host.isEmpty) return null;
  return Uri(scheme: tls ? 'https' : 'http', host: u.host, port: port, path: '/').toString();
}

/// Solo direcciones http(s) completas; lo demás, nada.
String? _clean(String url) {
  final u = Uri.tryParse(url.trim());
  if (u == null || (u.scheme != 'https' && u.scheme != 'http') || u.host.isEmpty || u.userInfo.isNotEmpty) return null;
  return u.toString();
}
