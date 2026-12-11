/// Ir a otra dirección: en el navegador, en la misma pestaña (cambiar entre el cliente web y el panel); en el móvil,
/// en el navegador del sistema.
library;

export 'open_url_io.dart' if (dart.library.js_interop) 'open_url_web.dart';
