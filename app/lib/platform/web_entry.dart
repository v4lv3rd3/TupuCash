/// Lo propio del cliente web al arrancar y al cerrar sesión (en el móvil no hace nada).
library;

export 'web_entry_io.dart' if (dart.library.js_interop) 'web_entry_web.dart';
