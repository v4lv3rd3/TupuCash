// El «worker» de drift para el cliente web: abre la base de datos (SQLite en WebAssembly sobre OPFS o IndexedDB) fuera
// del hilo de la interfaz. Lo compila `server/tool/build_client_web.sh` a `drift_worker.js`.
import 'package:drift/wasm.dart';

void main() => WasmDatabase.workerMainForOpen();
