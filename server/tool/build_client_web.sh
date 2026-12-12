#!/bin/bash
# Compila el cliente web (la app de TupuCash para el navegador) en <salida> (por defecto server/build/client_web) para
# empaquetarlo con el servidor, que lo sirve en «/» del puerto de sincronización. Sin CDN: todo lo sirve el servidor.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${1:-$ROOT/server/build/client_web}"
cd "$ROOT/app"
flutter build web -t lib/main.dart -o "$OUT" --no-web-resources-cdn --no-wasm-dry-run --csp
# El «worker» de drift (la base de datos, fuera del hilo de la interfaz).
dart compile js -O4 tool/drift_worker.dart -o "$OUT/drift_worker.js"
# El de la clave maestra del cifrado (Argon2id tarda segundos en el navegador: fuera del hilo de la interfaz).
dart compile js -O4 tool/kdf_worker.dart -o "$OUT/kdf_worker.js"
# SQLite en WebAssembly: el de la release oficial de sqlite3.dart para la versión que usa la app.
echo "e7451780e78c56ff864fe9317a0fbcd6aeb2e8de3beba7f5efd963202f7ec3d9  $OUT/sqlite3.wasm" | sha256sum -c -
# Lo propio del cliente web: la página de entrada y el service worker (abrir sin conexión).
cp "$ROOT"/app/web_client/* "$OUT"/
# index.html para el móvil (sobre todo iPhone, «Añadir a pantalla de inicio»): la app ocupa toda la pantalla y respeta
# las zonas seguras (notch, barra de abajo) ella misma; y se registra el service worker.
python3 - "$OUT/index.html" <<'PY'
import sys
p = sys.argv[1]
s = open(p, encoding='utf-8').read()
s = s.replace('<meta name="viewport" content="width=device-width, initial-scale=1.0">',
              '<meta name="viewport" content="width=device-width, initial-scale=1.0, viewport-fit=cover">', 1)
s = s.replace('<meta name="apple-mobile-web-app-status-bar-style" content="black">',
              '<meta name="apple-mobile-web-app-capable" content="yes">\n  <meta name="apple-mobile-web-app-status-bar-style" content="black-translucent">', 1)
s = s.replace('</body>', '  <script src="sw-registrar.js" defer></script>\n</body>', 1)
assert 'viewport-fit=cover' in s and 'sw-registrar.js' in s
open(p, 'w', encoding='utf-8').write(s)
PY
# Lo que es del panel no va aquí (ni el service worker obsoleto de Flutter).
rm -f "$OUT"/login.html "$OUT"/login.js "$OUT"/flutter_service_worker.js "$OUT"/*.map "$OUT"/canvaskit/*.symbols "$OUT"/canvaskit/*/*.symbols "$OUT"/drift_worker.js.deps "$OUT"/kdf_worker.js.deps
du -sh "$OUT"
