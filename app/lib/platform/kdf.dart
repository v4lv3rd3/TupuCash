/// Sacar la clave maestra de la contraseña (Argon2id), sin parar la pantalla: en el móvil, en otro hilo; en el
/// navegador, en un «worker».
library;

export 'kdf_io.dart' if (dart.library.js_interop) 'kdf_web.dart';
