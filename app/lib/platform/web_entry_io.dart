import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

/// La base de datos de la app: un fichero SQLite en la carpeta privada.
QueryExecutor openAppDatabase() => driftDatabase(name: 'tupucash', native: const DriftNativeOptions(shareAcrossIsolates: true));

/// ¿Hay que pasar antes por la página de entrada? (Solo en el navegador.)
Future<bool> webNeedsSignIn() async => false;

/// Cerrar sesión en el navegador: borra sus datos y vuelve a la entrada. En el móvil no hace nada.
Future<void> webSignOut(Future<void> Function() closeDatabase) async {}

/// Recargar la página (en el móvil no hace nada).
void webReload() {}

/// Última vez que se usó el cliente web (para bloquearlo al volver tras un rato). En el móvil, nada.
int? webLastActive() => null;
void webSetLastActive(int ms) {}

/// La contraseña de la página de entrada del cliente web (para abrir las huchas cifradas). En el móvil, nada.
String? takeSignInPassword() => null;
