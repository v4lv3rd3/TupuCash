/// Entregar un fichero hecho por la app (exportación, copia, registro): en el móvil se abre «Compartir»; en el navegador
/// se descarga.
library;

export 'deliver_file_io.dart' if (dart.library.js_interop) 'deliver_file_web.dart';
