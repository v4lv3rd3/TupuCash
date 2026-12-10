/// Copias de seguridad como bytes (para descargarlas o subirlas): en el móvil con ficheros temporales y la librería
/// nativa; en el navegador, con SQLite en WebAssembly en memoria.
library;

export 'backup_bytes_io.dart' if (dart.library.js_interop) 'backup_bytes_web.dart';
