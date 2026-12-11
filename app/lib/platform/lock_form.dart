/// Formulario de contraseña de la pantalla de bloqueo del cliente web, en HTML de verdad (usuario y contraseña con su
/// `autocomplete`): es lo que leen Bitwarden y los gestores de contraseñas del navegador, que no ven los campos que
/// dibuja Flutter. En el móvil no se usa.
library;

export 'lock_form_io.dart' if (dart.library.js_interop) 'lock_form_web.dart';
