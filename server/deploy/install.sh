#!/bin/sh
# Instala el servidor de TupuCash como servicio de systemd (sin Docker).
# Uso, desde la carpeta descomprimida:  sudo ./install.sh
set -eu
here=$(cd "$(dirname "$0")" && pwd)
[ "$(id -u)" = 0 ] || { echo "Ejecútalo con sudo."; exit 1; }
id tupucash >/dev/null 2>&1 || useradd --system --home-dir /var/lib/tupucash --shell /usr/sbin/nologin tupucash
install -d -o tupucash -g tupucash -m 700 /var/lib/tupucash
rm -rf /opt/tupucash.new && mkdir -p /opt/tupucash.new
cp -r "$here/bin" "$here/lib" /opt/tupucash.new/
# La web del panel de administración (el servidor la busca en /opt/tupucash/web/admin).
[ -d "$here/web" ] && cp -r "$here/web" /opt/tupucash.new/
rm -rf /opt/tupucash.old; [ -d /opt/tupucash ] && mv /opt/tupucash /opt/tupucash.old
mv /opt/tupucash.new /opt/tupucash
ln -sf /opt/tupucash/bin/tupucash_server /usr/local/bin/tupucash-server
install -d /etc/tupucash
[ -f /etc/tupucash/server.env ] || install -m 644 "$here/server.env" /etc/tupucash/server.env
install -m 644 "$here/tupucash-server.service" /etc/systemd/system/tupucash-server.service
# Actualizar desde el panel: el servidor deja una petición y este servicio (root) instala la última versión firmada.
install -m 644 "$here/tupucash-update.service" /etc/systemd/system/tupucash-update.service
install -m 644 "$here/tupucash-update.path" /etc/systemd/system/tupucash-update.path
install -d -m 755 /var/lib/tupucash-update
systemctl daemon-reload
systemctl enable --now tupucash-update.path
systemctl enable --now tupucash-server
systemctl restart tupucash-server
sleep 2
echo
echo "Listo. Configuración: /etc/tupucash/server.env   Datos: /var/lib/tupucash"
echo "Huella del certificado (compárala con la que te enseña la app):"
sudo -u tupucash /opt/tupucash/bin/tupucash_server fingerprint --data /var/lib/tupucash || true
echo
echo "Crear un usuario:  sudo -u tupucash tupucash-server user add <nombre> --admin"
echo "Panel de administración: https://<este servidor>:8444 (solo administradores; por defecto, solo desde tu red)"
