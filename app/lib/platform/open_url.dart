/// Abrir una dirección en otra pestaña del navegador (el enlace al panel desde el cliente web). En el móvil, de momento,
/// nada: el botón solo sale en la web.
library;

export 'open_url_io.dart' if (dart.library.js_interop) 'open_url_web.dart';
