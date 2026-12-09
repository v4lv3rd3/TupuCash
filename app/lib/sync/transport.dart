/// Cómo llega una petición al servidor: en el móvil con `HttpClient` y la huella del certificado fijada; en el
/// navegador con `fetch` (el certificado lo comprueba el navegador, y solo se habla con el servidor que sirve la web).
library;

export 'transport_io.dart' if (dart.library.js_interop) 'transport_web.dart';
