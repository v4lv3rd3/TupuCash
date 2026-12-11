/// Ir a otra dirección del navegador en la misma pestaña (cambiar entre el cliente web y el panel). En el móvil, de
/// momento, nada: solo sale en la web.
library;

export 'open_url_io.dart' if (dart.library.js_interop) 'open_url_web.dart';
