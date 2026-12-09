/// Dónde se guarda la sesión con el servidor (fuera de la base de datos, para que no viaje en las copias): en el móvil,
/// un fichero en la carpeta privada de la app; en el navegador, su almacenamiento local (o solo el de la pestaña con
/// «Ordenador compartido»).
library;

export 'session_store_io.dart' if (dart.library.js_interop) 'session_store_web.dart';

/// Guarda un texto (el JSON de la sesión).
abstract class SessionStore {
  Future<String?> read();
  Future<void> write(String value);
  Future<void> delete();
}

/// En memoria (tests).
class MemorySessionStore implements SessionStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String v) async => value = v;
  @override
  Future<void> delete() async => value = null;
}
