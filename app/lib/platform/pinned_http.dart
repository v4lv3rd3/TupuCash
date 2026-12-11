/// Un cliente HTTP que solo acepta el certificado del servidor que la app ya confirmó (su huella), o uno de una
/// autoridad conocida: para hablar con el panel de administración desde la app. En el navegador, el normal (el
/// certificado lo comprueba el navegador).
library;

export 'pinned_http_io.dart' if (dart.library.js_interop) 'pinned_http_web.dart';
