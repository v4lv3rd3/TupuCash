import 'dart:io';

import 'package:shelf/shelf.dart';

/// Sirve una web compilada (Flutter web) desde una carpeta: el panel de administración o el cliente web.
///
/// Nada fuera de la carpeta: solo nombres normales (sin «..», ocultos, barras invertidas, «%» ni nulos) y la ruta real
/// (siguiendo enlaces) tiene que quedar dentro. Lo que no existe es una ruta de la propia web: su `index.html`.
class StaticSite {
  /// Carpeta con la web (null o sin `index.html`: se enseña [missing]).
  final String? dir;

  /// Página que se enseña si falta la web.
  final String missing;
  const StaticSite(this.dir, {required this.missing});

  bool get available => dir != null && File('$dir/index.html').existsSync();

  static const types = {
    'html': 'text/html; charset=utf-8',
    'js': 'text/javascript; charset=utf-8',
    'mjs': 'text/javascript; charset=utf-8',
    'json': 'application/json; charset=utf-8',
    'webmanifest': 'application/manifest+json',
    'css': 'text/css; charset=utf-8',
    'wasm': 'application/wasm',
    'png': 'image/png',
    'ico': 'image/x-icon',
    'svg': 'image/svg+xml',
    'ttf': 'font/ttf',
    'otf': 'font/otf',
    'map': 'application/json',
    'symbols': 'text/plain; charset=utf-8',
  };

  Response serve(Request q) {
    final dir = this.dir;
    if (dir == null || !File('$dir/index.html').existsSync()) {
      return Response.ok(missing, headers: {'content-type': 'text/html; charset=utf-8'});
    }
    final root = Directory(dir).resolveSymbolicLinksSync();
    var rel = q.url.path;
    if (rel.isEmpty) rel = 'index.html';
    final segs = rel.split('/');
    final clean = rel.length < 512 && segs.every((s) => s.isNotEmpty && !s.startsWith('.') && !s.contains(RegExp(r'[\\%\x00:]')));
    File target = File('$root/index.html');
    if (clean) {
      final f = File('$root/$rel');
      if (f.existsSync()) {
        final real = f.resolveSymbolicLinksSync();
        if (real.startsWith('$root/') && FileSystemEntity.isFileSync(real)) target = File(real);
      }
    }
    final ext = target.path.split('.').last.toLowerCase();
    // Los ficheros de la web se llaman igual en cada versión (main.dart.js…): el navegador los puede guardar, pero
    // tiene que preguntar cada vez si han cambiado (ETag); si no, tras actualizar seguiría enseñando la web vieja.
    final stat = target.statSync();
    final etag = '"${stat.modified.millisecondsSinceEpoch.toRadixString(36)}-${stat.size.toRadixString(36)}"';
    final headers = {'cache-control': 'no-cache', 'etag': etag};
    if (q.headers['if-none-match'] == etag) return Response.notModified(headers: headers);
    return Response.ok(q.method == 'HEAD' ? null : target.openRead(), headers: {
      ...headers,
      'content-type': types[ext] ?? 'application/octet-stream',
      'content-length': '${stat.size}',
    });
  }
}
