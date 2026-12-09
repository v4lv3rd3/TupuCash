#!/bin/bash
# Compila el panel de administración (Flutter web) en <salida> (por defecto server/build/admin_web) para empaquetarlo
# con el servidor. Sin CDN (el motor va dentro) y sin las fuentes de iconos de la app que el panel no usa.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="${1:-$ROOT/server/build/admin_web}"
cd "$ROOT/app"
flutter build web -t lib/admin_main.dart -o "$OUT" --no-web-resources-cdn --no-wasm-dry-run --csp
# Las fuentes de Material Symbols (unos 35 MB) son de la app; el panel usa los iconos normales.
dart "$ROOT/server/tool/strip_admin_fonts.dart" "$OUT"
rm -f "$OUT"/*.map "$OUT"/canvaskit/*.symbols "$OUT"/canvaskit/*/*.symbols "$OUT"/sqlite3.wasm "$OUT"/flutter_service_worker.js
du -sh "$OUT"
