#!/bin/bash
# Empaqueta el servidor para Linux x64 y arm64: tupucash-server-<versión>-linux-<arch>.tar.gz en build/dist.
# arm64: la compilación cruzada de `dart build cli` deja el lanzador de la máquina que compila (x64), así que se
# sustituye por el `dartcliruntime` del SDK oficial de Dart para arm64 de la MISMA versión (se comprueba su SHA-256).
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION=$(sed -n "s/^const serverVersion = '\(.*\)';/\1/p" lib/src/version.dart)
DART_VERSION=$(dart --version 2>&1 | sed -n 's/.*version: \([0-9.]*\).*/\1/p')
OUT=build/dist
rm -rf build/cli build/arm64 "$OUT" && mkdir -p "$OUT"
# El panel (Flutter web) se compila una vez y va en los dos paquetes.
tool/build_admin_web.sh "$PWD/build/admin_web"
# Y el cliente web (la app en el navegador).
tool/build_client_web.sh "$PWD/build/client_web"
pack() { # $1 arch, $2 bundle
  local name="tupucash-server-$VERSION-linux-$1" d
  d=$(mktemp -d)
  mkdir "$d/$name"
  cp -r "$2/bin" "$2/lib" "$d/$name/"
  cp deploy/install.sh deploy/tupucash-server.service deploy/tupucash-update.service deploy/tupucash-update.path deploy/server.env README.md ../LICENSE "$d/$name/"
  # La web del panel de administración (el servidor la busca en <paquete>/web/admin).
  mkdir -p "$d/$name/web" && cp -r build/admin_web "$d/$name/web/admin"
  # Y la del cliente web (<paquete>/web/client).
  cp -r build/client_web "$d/$name/web/client"
  tar -C "$d" -czf "$OUT/$name.tar.gz" "$name"
  rm -rf "$d"
}
dart build cli -t bin/tupucash_server.dart
pack x64 build/cli/linux_x64/bundle
dart build cli -t bin/tupucash_server.dart --target-os linux --target-arch arm64 -o build/arm64
SDK=$(mktemp -d)
URL=https://storage.googleapis.com/dart-archive/channels/stable/release/$DART_VERSION/sdk/dartsdk-linux-arm64-release.zip
curl -sSfL "$URL" -o "$SDK/sdk.zip"
EXPECTED=$(curl -sSfL "$URL.sha256sum" | cut -d' ' -f1)
echo "$EXPECTED  $SDK/sdk.zip" | sha256sum -c -
unzip -q -o "$SDK/sdk.zip" dart-sdk/bin/dartcliruntime -d "$SDK"
install -m 755 "$SDK/dart-sdk/bin/dartcliruntime" build/arm64/bundle/bin/tupucash_server
rm -rf "$SDK"
file build/arm64/bundle/bin/tupucash_server | grep -q aarch64
pack arm64 build/arm64/bundle
(cd "$OUT" && sha256sum *.tar.gz)
