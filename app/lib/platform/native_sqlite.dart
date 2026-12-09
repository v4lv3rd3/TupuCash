/// Abrir ficheros SQLite sueltos (copias de seguridad, copias de otras apps). En el móvil, con la librería nativa; en el
/// navegador no hay ficheros (de momento, sin esas funciones).
library;

export 'native_sqlite_io.dart' if (dart.library.js_interop) 'native_sqlite_web.dart';
