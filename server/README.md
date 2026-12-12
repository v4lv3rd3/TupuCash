# Servidor de TupuCash

Sincroniza tus huchas entre tus dispositivos. Lo montas tú, en tu casa o donde quieras: tus datos van a tu servidor y a
ningún otro sitio. Es un solo programa con su base de datos (SQLite): sin Docker si no quieres, sin base de datos
aparte.

> **0.9.24**: sincroniza las huchas entre tus dispositivos (también con la app cerrada, si se activa), **comparte huchas**
> con otras personas (propietario, editor o solo lectura) y trae un **panel de administración** web en su propio puerto
> (usuarios, huchas, invitaciones, copias y compactar la base). Desde la 0.9.12 sirve también el **cliente web** (la app
> en el navegador del ordenador o del iPhone).

## Instalar

### Sin Docker (Linux con systemd)

1. Descarga `tupucash-server-<versión>-linux-x64.tar.gz` (o `-linux-arm64` para Raspberry Pi y similares) de Releases.
2. Descomprime e instala:
   ```sh
   tar xzf tupucash-server-0.9.24-linux-x64.tar.gz
   cd tupucash-server-0.9.24-linux-x64
   sudo ./install.sh
   ```
   Queda en `/opt/tupucash`, con sus datos en `/var/lib/tupucash`, la configuración en `/etc/tupucash/server.env` y
   arrancando solo con el sistema (`systemctl status tupucash-server`). Al terminar enseña la **huella del certificado**.
3. Pon en `TUPUCASH_TLS_NAMES` (en `/etc/tupucash/server.env`) la IP o el nombre con el que te conectarás, y
   `sudo systemctl restart tupucash-server`.

Para probarlo sin instalar nada: `./bin/tupucash_server serve --data ./datos`.

### Con Docker

Desde la raíz del repositorio:

```sh
docker compose -f server/deploy/docker-compose.yml up -d
docker compose -f server/deploy/docker-compose.yml logs   # aquí sale la huella del certificado
```

Los datos quedan en `server/deploy/data`. Las opciones van como variables de entorno en `docker-compose.yml`.

## Actualizar

- **Desde el panel (sin Docker):** el Resumen avisa cuando hay una versión nueva, con sus novedades, y el botón
  **Actualizar ahora** la instala. Lo hace un servicio aparte (`tupucash-update`, instalado por `install.sh`), que solo
  instala versiones **firmadas con las dos claves del proyecto** (ECDSA y la postcuántica ML-DSA-65), con el SHA-256
  correcto y más nuevas que la que hay. El servidor solo puede pedir que se actualice, nunca elegir qué se instala. Se
  puede desactivar la búsqueda en Configuración; para quitar el botón, `sudo systemctl disable --now tupucash-update.path`.
- **Sin Docker, a mano:** descomprime el paquete nuevo y vuelve a ejecutar `sudo ./install.sh`. Cambia el programa y
  reinicia el servicio; los datos (`/var/lib/tupucash`), el certificado y la configuración (`/etc/tupucash/server.env`)
  se quedan.
- **Con Docker:** desde la raíz del código actualizado, `docker compose -f server/deploy/docker-compose.yml up -d --build`.

Las apps conectadas siguen funcionando: no hace falta volver a entrar.

## Conectar la app

En la app: **Más → Sincronizar**, escribe la dirección (`192.168.1.10` o `192.168.1.10:8443`) y:

1. La app enseña la **huella del certificado**: compárala con la del servidor (`tupucash-server fingerprint`). Si
   coincide, la app solo hablará con ese servidor (como SSH la primera vez).
2. Si el servidor es nuevo, la primera persona que se conecta **desde la red de casa** crea la **cuenta de
   administrador** (desde fuera no se puede, para que nadie se adelante). También se puede crear antes:
   `tupucash-server user add <nombre> --admin`.
3. Si ya tenías datos en el servidor y en el móvil, la app pregunta si **juntarlos** o **quedarse solo con los del
   servidor** (guarda antes una copia de seguridad).

Si llegas al servidor de varias formas (en casa, por VPN, con un dominio…), añádelas en *Opciones de sincronización →
Direcciones del servidor*: se prueban por orden y se usa la primera que responde. La app comprueba que todas son el
mismo servidor (y la huella de cada una).

Desde ese momento sincroniza sola: al abrir la app, al volver a ella, unos segundos después de cada cambio y cada
5 minutos. Funciona sin conexión: lo que apuntes se sube cuando haya red.

## Cliente web (ordenador e iPhone)

El servidor sirve también **la app en el navegador**, en la misma dirección y puerto que la sincronización
(`https://tu-servidor:8443/`). Se entra con usuario y contraseña (un formulario normal: el gestor de contraseñas lo
rellena) y cada navegador es un dispositivo más (se ve, se cierra y se elimina desde el panel o desde la app).

- **Tus datos, en el navegador**: como en el móvil, hay una copia local que se sincroniza; funciona sin conexión y va
  rápida. Con **«Ordenador compartido»** no se guarda nada: al cerrar la pestaña se borra todo.
- **En iPhone**: ábrela en Safari y *Compartir → Añadir a pantalla de inicio*: se abre como una app.
- **Se bloquea tras un rato sin usarla** (15 minutos por defecto; en *Ajustes → Seguridad*): se desbloquea con la
  contraseña o con un PIN propio de ese navegador. Cerrar sesión borra todo lo de ese navegador.
- En pantalla ancha: menú a la izquierda, Hoy y Saldo a dos columnas y atajos de teclado (**n** apuntar, **/** buscar,
  **Esc** cerrar; el importe se escribe con el teclado e **Intro** guarda).
- Copias, importar y exportar: los ficheros se descargan y se suben desde el navegador.
- Sin lo que es del móvil: widgets, avisos, huella, sincronizar con la app cerrada y fotos adjuntas.

**Hace falta un certificado de verdad**: el navegador no deja «fijar» la huella del certificado propio como la app, y
Safari no instala como app una web con certificado propio (ni funciona sin conexión). Lo más sencillo es un proxy con
certificado (Caddy con tu dominio, Tailscale con el suyo…), como en *Opciones* más abajo, con
`TUPUCASH_TRUSTED_PROXIES`. Con el certificado propio se puede usar en el ordenador aceptando el aviso del navegador.

Un administrador ve en el cliente web, abajo del todo de **Más**, un selector **Cliente / Admin** para pasar al **panel
de administración** en la misma pestaña (y el panel tiene el mismo selector abajo de su menú). Es solo un enlace a la
misma dirección con el puerto del otro: el servidor nunca hace de puente. Si desde
donde estás no llegas al puerto del panel, o el panel no admite esa red (`TUPUCASH_ADMIN_ALLOW`, por defecto solo la
de casa), el enlace no sale.

## Compartir una hucha

En la app, **Ajustes → Esta hucha → Miembros** (o *Más → Hucha → Miembros*):

- **Invitar por nombre de usuario** a alguien que ya tenga usuario en el servidor, o **crear un código** de invitación
  (8 letras y números, un solo uso, caduca a los 7 días) para pasarlo por mensaje. Quien lo recibe va a *Más →
  Sincronizar → «Tengo un código»*.
- Roles: **propietario** (gestiona los miembros y puede borrar la hucha), **editor** (apunta y edita) y **solo
  lectura** (solo ve; la app no deja apuntar y el servidor rechaza cualquier cambio).
- El propietario cambia roles, quita a alguien o pasa la propiedad; los demás pueden salir. A quien sale o se quita, la
  hucha le desaparece de sus dispositivos en la siguiente sincronización (sin tocar sus otras huchas).
- En una hucha compartida se ve quién apuntó cada movimiento, y cada uno elige el color con el que la ve.

Con el registro cerrado, alguien nuevo se da de alta con un **código de alta** (se crean en el panel): en la app, al
conectar, *Crear cuenta* y escribe el código.

## Panel de administración

En el navegador: **`https://<servidor>:8444`** (otro puerto que la sincronización, para no tener que exponerlo). Entran
solo los **administradores**, con su usuario y contraseña. Tiene el mismo aspecto que la app y está en español e inglés.

- **Resumen**: versión, tiempo encendido, espacio libre, tamaño de la base, usuarios, dispositivos, huchas, última copia
  y errores nuevos de las apps.
- **Usuarios**: crear, renombrar, cambiar la contraseña, dar o quitar administrador, desactivar, borrar (sus huchas
  compartidas pasan a otro miembro; las que solo son suyas se borran, avisando antes), cerrar sesión en sus
  dispositivos y quitar de la lista los que ya tienen la sesión cerrada.
- **Huchas**: todas, con sus miembros y roles; añadir o quitar miembros, cambiar roles, pasar la propiedad y borrar.
- **Invitaciones**: códigos de alta (con o sin hucha) y para entrar en una hucha; anularlos.
- **Copias**: hacer una ahora, descargar, subir y **recuperar en caliente** (sin parar el servidor); cuántas se
  guardan y a qué hora; y **compactar la base de datos**.
- **Errores de las apps**: lo que envían las apps cuando algo falla (anónimo), por dispositivo.
- **Rendimiento**: lo que mide cada app con «Medir el rendimiento» (tiempos, tirones, memoria), por dispositivo y en
  JSON para descargar (ver [Rendimiento de las apps](#rendimiento-de-las-apps)).
- **Configuración**: registro abierto, nivel de registro, copias (cuántas y a qué hora), caducidad de las invitaciones,
  buscar versiones nuevas y el color del panel (de cada administrador).
  Las variables de entorno son solo el valor inicial: lo que cambies en el panel manda (y se guarda en la base).
- **Registro**: quién hizo qué y cuándo en el panel.

Por defecto **solo se entra desde la red de casa** (IPs privadas, VPN incluidas). Con `TUPUCASH_ADMIN_ALLOW` se elige:
`private`, una lista de IPs o rangos (`192.168.1.0/24,10.8.0.5`), `any` u `off` (panel apagado). Usa el mismo
certificado que la sincronización: el navegador avisará de que es propio la primera vez.

## Opciones

| Opción | Variable | Por defecto | |
|---|---|---|---|
| `--port` | `TUPUCASH_PORT` | `8443` | Puerto |
| `--bind` | `TUPUCASH_BIND` | `0.0.0.0` | Dirección en la que escucha |
| `--data` | `TUPUCASH_DATA` | `./data` | Carpeta de datos (base, certificado, copias) |
| `--tls` | `TUPUCASH_TLS` | `self-signed` | `self-signed`: certificado propio · `files`: el tuyo · `off`: sin cifrar |
| `--cert`, `--key` | `TUPUCASH_TLS_CERT`, `TUPUCASH_TLS_KEY` | | Certificado y clave PEM (con `files`) |
| `--name` | `TUPUCASH_TLS_NAMES` | `localhost` | Nombres o IPs para el certificado propio |
| `--registration` | `TUPUCASH_REGISTRATION` | no | Que cualquiera pueda crearse una cuenta (o desde el panel) |
| `--backup-keep` | `TUPUCASH_BACKUP_KEEP` | `14` | Copias diarias que se guardan (o desde el panel) |
| `--backup-hour` | `TUPUCASH_BACKUP_HOUR` | `3` | Hora de la copia diaria (o desde el panel) |
| `--log` | `TUPUCASH_LOG` | `info` | Registro: `off`, `info` (una línea por petición) o `debug` (con desglose por tabla); o desde el panel |
| `--admin-port` | `TUPUCASH_ADMIN_PORT` | `8444` | Puerto del panel de administración |
| `--admin-bind` | `TUPUCASH_ADMIN_BIND` | `0.0.0.0` | Dirección del panel |
| `--admin-allow` | `TUPUCASH_ADMIN_ALLOW` | `private` | Quién entra al panel: `private`, IPs/rangos, `any` u `off` |
| | `TUPUCASH_ADMIN_URL`, `TUPUCASH_CLIENT_URL` | la misma dirección con el otro puerto | Enlaces entre el cliente web y el panel, si hay un proxy delante (otro dominio o ruta) |
| | `TUPUCASH_ADMIN_USER`, `TUPUCASH_ADMIN_PASSWORD` | | Crea el administrador al arrancar si no hay usuarios |
| | `TUPUCASH_SETUP_ALLOW` | `private` | Desde dónde se puede crear la primera cuenta desde la app: `private`, IPs/rangos o `any` |
| `--trusted-proxies` | `TUPUCASH_TRUSTED_PROXIES` | ninguno | IPs o rangos de tus proxies: solo de ellos se cree `X-Forwarded-For` y `X-Forwarded-Proto` |

**Acceso desde fuera de casa**: lo que prefieras. Con una VPN (WireGuard, Tailscale…) no hay que abrir nada. Si lo
expones a internet, mejor detrás de un proxy con un certificado de verdad (Caddy, nginx, Traefik) con `--tls off`
escuchando solo en local (`--bind 127.0.0.1`), o con `--tls files` y tu certificado. En la app, una dirección con
`https://` y sin puerto usa el 443. La app **solo se conecta cifrada** (`https`): `--tls off` es para ponerlo detrás de
un proxy con HTTPS, no para conectarse sin cifrar.

**Detrás de un proxy**, pon su IP en `TUPUCASH_TRUSTED_PROXIES` (p. ej. `127.0.0.1` si está en la misma máquina, o la
IP del contenedor del proxy). Así el servidor ve la IP real de cada cliente: los límites de intentos fallidos van por
cliente (si no, unos pocos fallos de cualquiera bloquearían a todos), la lista de IPs del panel mira quién se conecta
de verdad (si no, todo lo que llega por el proxy parece de casa) y la cookie del panel va marcada `Secure` cuando se
entra por https. De cualquier otra IP esas cabeceras se ignoran, para que nadie pueda fingir ser otro. Ejemplo con
Caddy, que saca el certificado solo:

```
finanzas.example.com {
    reverse_proxy 127.0.0.1:8443
}
```

con `TUPUCASH_TLS=off`, `TUPUCASH_BIND=127.0.0.1` y `TUPUCASH_TRUSTED_PROXIES=127.0.0.1`. El panel, mejor no
exponerlo: déjalo solo para la red de casa o la VPN.

## Administrar

```sh
tupucash-server user add <nombre> [--admin]   # pide la contraseña (o --password-stdin)
tupucash-server user passwd <nombre>
tupucash-server user list
tupucash-server user disable <nombre>          # y cierra todas sus sesiones
tupucash-server backup                          # copia ahora
tupucash-server restore [copia.sqlite]          # recuperar una copia (con el servidor parado); sin indicarla, elegir
tupucash-server logs [--device <id>]            # errores que han enviado las apps
tupucash-server fingerprint
```

Casi todo esto se hace también desde el **panel de administración**. Con systemd:
`sudo -u tupucash tupucash-server <orden>` (encuentra solo los datos en `/var/lib/tupucash`). Con Docker:
`docker compose -f server/deploy/docker-compose.yml exec tupucash /opt/tupucash/bin/tupucash_server <orden>`.

## Registro (para depurar)

`journalctl -u tupucash-server` (o `docker compose … logs`) enseña una línea por petición:

```
2026-12-07T09:30:01 POST /api/sync/push 200 35ms u=703e3a84 d=e5a90db3 subida: 3 filas, 3 con cambios, 0 rechazadas
```

Con `TUPUCASH_LOG=debug` añade el desglose por tabla y los motivos de los rechazos. **Nunca** apunta contraseñas,
tokens, nombres de usuario ni el contenido de las filas (importes, notas, nombres): usuarios (`u=`) y dispositivos
(`d=`) van con un identificador corto, el mismo que sale en el registro de depuración de la app. Solo los accesos
fallidos llevan la IP, por seguridad. Se puede compartir tal cual para pedir ayuda.

## Rendimiento de las apps

Para buscar qué va lento en un dispositivo (por ejemplo, el cliente web en un iPhone): en la app, *Ajustes → Ayuda →
Registro de depuración → Medir el rendimiento*. Durante 24 horas mide el arranque, lo que tarda cada pantalla, los
fotogramas lentos (tirones), la memoria (Safari no la da), la base de datos y la sincronización, y cada 5 minutos envía
un resumen al servidor. En el panel, la sección **Rendimiento** lo enseña por dispositivo y permite descargarlo en JSON.
Es anónimo como el registro de depuración: solo números y nombres de pantallas y tablas. Se guarda 30 días (como mucho
600 resúmenes por dispositivo).

## Copias de seguridad

Cada día hace una copia de la base en `<datos>/backups` y guarda las 14 últimas. Lo más cómodo para volver a una es el
**panel de administración** (*Copias → Recuperar*), sin parar el servidor. Desde la terminal:

```sh
sudo systemctl stop tupucash-server
sudo -u tupucash tupucash-server restore --data /var/lib/tupucash   # enseña las copias y eliges una (o --latest)
sudo systemctl start tupucash-server
```

`restore` comprueba que la copia está bien, guarda antes lo que hay ahora (`backups/antes-de-recuperar-….sqlite`) y
quita los ficheros de escrituras pendientes. **No copies la copia a mano encima de `tupucash.sqlite`**: si el servidor se
cortó de golpe, junto a la base quedan `tupucash.sqlite-wal` y `-shm`, y SQLite los aplicaría encima de la copia.

Además, cada dispositivo sigue teniendo todos sus datos y sus propias copias: lo que esté en un móvil y no en la copia
recuperada se vuelve a subir desde él.

## Seguridad

- Contraseñas con **Argon2id**, calculadas aparte del resto de peticiones (muchos intentos a la vez no paran la
  sincronización); tras 5 intentos fallidos en 15 minutos (por usuario o por IP) hay que esperar. También hay tope de
  altas por IP, de códigos de invitación probados a ciegas y de intentos de cambiar la contraseña.
- Cambiar la contraseña cierra las sesiones de los demás dispositivos.
- Verificación en dos pasos opcional (TOTP, cualquier app de códigos) para entrar en la app, el cliente web y el panel,
  con 10 códigos de recuperación de un solo uso; un código no vale dos veces y los fallos cuentan para el bloqueo por
  intentos. A los administradores se les ofrece activarla (se puede decir «ahora no»); un administrador puede
  quitársela a un usuario que haya perdido el móvil (queda en el registro). Los secretos se guardan en la base de datos
  del servidor (solo legible por el usuario del servidor) y viajan en sus copias.
- Todo lo que llega tiene tope: tamaño de cada petición (muy pequeño sin sesión), de lo que se descomprime (una «bomba»
  de gzip se corta enseguida), de cada fila, de filas por hucha, de huchas, sesiones e invitaciones por cuenta y de
  peticiones a la vez.
- Cada fila va en el alcance de su hucha: el servidor rechaza las que dicen ser de otra, y la app ignora (y lo apunta en
  el registro) una fila que no puede leer en vez de quedarse atascada.
- Detrás de un proxy, solo se cree `X-Forwarded-For` de los proxies que indiques (`TUPUCASH_TRUSTED_PROXIES`).
- La primera cuenta (administrador) solo se crea desde la red de casa.
- Cifrado de extremo a extremo (huchas personales y compartidas): el servidor guarda sus datos cifrados, las claves
  envueltas y las claves públicas de cada cuenta, sin poder abrir nada; la app de Android entra con una clave sacada de la contraseña (no la manda). Lo que se sustituye o se
  borra en la base se sobrescribe con ceros (`secure_delete`). En el panel, esas huchas salen como «Hucha cifrada».
  Si cambias la contraseña de alguien que cifra, el panel avisa: abrirá sus huchas con un dispositivo que ya las tenga
  abiertas o con su clave de recuperación.
- Actualizar desde el panel: solo versiones firmadas con las dos claves del proyecto (ECDSA P-256 y ML-DSA-65 sobre
  `SHA256SUMS.txt`), comprobadas por un servicio aparte; nunca a una versión anterior. Comprobar si hay versión nueva consulta la lista
  pública de versiones de GitHub una vez al día, sin enviar nada tuyo (se puede desactivar).
- Inflación: si alguna app la usa (Ajustes → Inflación, «Mi servidor» o «Automático»), el servidor pide al INE la serie
  pública del IPC cuando toca (unas pocas veces al mes como mucho) y la guarda en `inflation.json`; no envía nada tuyo.
  Si ninguna app la pide, el servidor no habla con el INE.
- Cada dispositivo tiene su propia sesión; en el servidor solo se guarda la huella (SHA-256) de cada token.
- Cada usuario solo ve sus huchas (y las que le comparten, con el rol que le den) y sus ajustes.
- Panel de administración en otro puerto, solo para administradores y por defecto solo desde la red de casa; sesión en
  una cookie segura de 12 h, protección contra peticiones falsificadas y registro de cada acción.
- Certificado propio ECDSA P-256 que la app fija la primera vez: si cambiara, la app deja de conectarse y avisa. Solo
  TLS 1.2 o superior, y la app no acepta conexiones sin cifrar.
- Datos, copias y clave del certificado solo legibles por el usuario del servidor. Las copias subidas al panel se
  comprueban antes de usarlas (y no pueden traer vistas ni disparadores); el panel solo sirve los ficheros de su web.
- En el móvil, la sesión se guarda aparte de la base de datos: no viaja en las copias de seguridad ni en la copia del
  sistema de Android.
- Sin cifrado de extremo a extremo (de momento): quien administra el servidor puede leer los datos que hay en él.

## Cómo funciona

El servidor guarda cada fila como un documento JSON por hucha, sin conocer las tablas de la app. Cada campo lleva un
reloj lógico híbrido (HLC); al juntar dos versiones de una fila gana, campo a campo, la edición más reciente (por la
hora en que se hizo, no en la que se sincronizó). En la app, triggers de SQLite apuntan cada cambio; nada se escapa.
El código compartido entre la app y el servidor está en `packages/core`.

## Compilar

```sh
cd server
dart pub get
dart test
dart build cli -t bin/tupucash_server.dart      # build/cli/linux_x64/bundle
docker build -f server/deploy/Dockerfile -t tupucash-server .   # desde la raíz
```
