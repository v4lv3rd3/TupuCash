import 'dart:convert';
import 'package:drift/drift.dart';
import 'package:drift/wasm.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:sqlite3/wasm.dart';
import 'package:web/web.dart' as web;

import 'session_store.dart';

final _sqlite3 = Uri.parse('sqlite3.wasm');
final _worker = Uri.parse('drift_worker.js');
const _name = 'tupucash';

/// En el navegador, SQLite en WebAssembly. Con «Ordenador compartido», en memoria: al cerrar la pestaña no queda nada.
/// Si no, drift elige el mejor almacenamiento que tenga el navegador (OPFS o IndexedDB).
QueryExecutor openAppDatabase() {
  if (sharedComputer) {
    return LazyDatabase(() async {
      final sqlite = await WasmSqlite3.loadFromUrl(_sqlite3);
      sqlite.registerVirtualFileSystem(InMemoryFileSystem(), makeDefault: true);
      return WasmDatabase.inMemory(sqlite);
    });
  }
  return DatabaseConnection.delayed(Future(() async {
    final probe = await WasmDatabase.probe(sqlite3Uri: _sqlite3, driftWorkerUri: _worker, databaseName: _name);
    // Por orden: OPFS compartido entre pestañas (rápido), IndexedDB compartido (la base en memoria y guardada aparte:
    // rápido), y lo demás. «opfsLocks» va el último: es correcto pero cada consulta tarda mucho (y además necesita la
    // cabecera COEP, que el servidor ya no manda porque rompía el autorrelleno de los gestores de contraseñas).
    const order = [
      WasmStorageImplementation.opfsShared,
      WasmStorageImplementation.sharedIndexedDb,
      WasmStorageImplementation.unsafeIndexedDb,
      WasmStorageImplementation.opfsLocks,
      WasmStorageImplementation.inMemory,
    ];
    final use = order.firstWhere(probe.availableStorages.contains, orElse: () => WasmStorageImplementation.inMemory);
    debugPrint('TupuCash: base de datos del navegador: ${use.name}');
    return probe.open(use, _name);
  }));
}

/// Sin sesión, a la página de entrada (formulario HTML que reconocen los gestores de contraseñas).
Future<bool> webNeedsSignIn() async {
  if (await platformSessionStore().read() != null) return false;
  web.window.location.replace('entrar.html');
  return true;
}

/// Cerrar sesión en el navegador: no se deja nada (ni la sesión ni los datos) y se vuelve a la entrada.
Future<void> webSignOut(Future<void> Function() closeDatabase) async {
  await platformSessionStore().delete();
  sharedComputer = false;
  try {
    await closeDatabase();
    final probe = await WasmDatabase.probe(sqlite3Uri: _sqlite3, driftWorkerUri: _worker, databaseName: _name);
    for (final db in probe.existingDatabases) {
      await probe.deleteDatabase(db);
    }
  } catch (_) {}
  web.window.location.replace('entrar.html');
}

void webReload() => web.window.location.reload();

const _activeKey = 'tupucash.active';

web.Storage get _activityStore => sharedComputer ? web.window.sessionStorage : web.window.localStorage;

/// Última vez que se usó el cliente web (milisegundos), para bloquearlo al volver tras un rato (también tras recargar o
/// cerrar el navegador).
int? webLastActive() => int.tryParse(_activityStore.getItem(_activeKey) ?? '');
void webSetLastActive(int ms) => _activityStore.setItem(_activeKey, '$ms');

/// La contraseña que dejó la página de entrada para abrir las huchas cifradas sin pedirla otra vez: se recoge una vez
/// (se borra al leerla) y solo vale unos minutos.
String? takeSignInPassword() {
  try {
    final raw = web.window.sessionStorage.getItem('tupucash.pw');
    web.window.sessionStorage.removeItem('tupucash.pw');
    if (raw == null) return null;
    final m = jsonDecode(raw) as Map;
    final t = (m['t'] as num?)?.toInt() ?? 0;
    if (DateTime.now().millisecondsSinceEpoch - t > const Duration(minutes: 5).inMilliseconds) return null;
    return m['p'] as String?;
  } catch (_) {
    return null;
  }
}
