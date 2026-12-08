import 'dart:io';

import 'package:shelf/shelf.dart';

import 'admin_api.dart' show IpAllow;

/// Quién está de verdad al otro lado cuando el servidor va detrás de un proxy (Caddy, nginx, Tailscale…).
///
/// Solo se hace caso de `X-Forwarded-For` y `X-Forwarded-Proto` si la conexión viene de un proxy de confianza
/// (`TUPUCASH_TRUSTED_PROXIES`; por defecto ninguno): si no, cualquiera podría decir que es otra IP y saltarse los
/// límites de intentos o la lista de IPs del panel.
class ClientIp {
  static const _key = 'tupu.client';

  /// Pone en cada petición la IP real del cliente y si llegó por https al proxy.
  static Middleware middleware(IpAllow trusted) => (inner) => (q) {
        final peer = _peer(q);
        if (peer == null || !trusted.allows(peer)) return inner(q.change(context: {_key: (peer, false)}));
        // De derecha a izquierda: cada proxy de confianza añade al final quién le habló. La primera IP que no es de un
        // proxy de confianza es el cliente (lo que haya más a la izquierda lo pudo escribir él).
        var addr = peer;
        final chain = (q.headers['x-forwarded-for'] ?? '').split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
        for (final s in chain.reversed) {
          final a = InternetAddress.tryParse(s);
          if (a == null) break;
          addr = a;
          if (!trusted.allows(a)) break;
        }
        final proto = (q.headers['x-forwarded-proto'] ?? '').split(',').last.trim().toLowerCase();
        return inner(q.change(context: {_key: (addr, proto == 'https')}));
      };

  /// La IP real del cliente (null sin información de conexión, como en los tests).
  static InternetAddress? of(Request q) {
    final v = q.context[_key];
    return v is (InternetAddress?, bool) ? v.$1 : _peer(q);
  }

  /// Para los registros y los límites de intentos.
  static String text(Request q) => of(q)?.address ?? 'local';

  /// Si el cliente habló con un proxy de confianza por https (para la cookie `Secure` del panel).
  static bool forwardedHttps(Request q) {
    final v = q.context[_key];
    return v is (InternetAddress?, bool) && v.$2;
  }

  static InternetAddress? _peer(Request q) => (q.context['shelf.io.connection_info'] as HttpConnectionInfo?)?.remoteAddress;
}
