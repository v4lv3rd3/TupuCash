<p align="center"><img src="docs/brand/logo-512.png" width="96" alt="TupuCash"></p>

<h1 align="center">TupuCash</h1>

<p align="center">Contabilidad personal para Android: rápida, privada y sin cuentas de usuario.<br>
Tus datos se guardan en tu móvil, no en la nube de nadie.</p>

<p align="center"><a href="../../releases/latest"><b>⬇ Descargar la última versión</b></a></p>

<p align="center"><a href="../../actions/workflows/build.yml"><img src="../../actions/workflows/build.yml/badge.svg" alt="Compilar y probar"></a></p>

---

## Estado

| Parte | Estado |
|---|---|
| **App Android** | ✅ Disponible (0.9.25) |
| **Servidor autoalojable**: tus huchas en todos tus dispositivos | ✅ Disponible (0.9.25) · [cómo montarlo](server/README.md) |
| **Compartir una hucha** con otras personas (propietario, editor o solo lectura) | ✅ Disponible (0.9.25) |
| **Panel de administración** web del servidor | ✅ Disponible (0.9.25) |
| **Cliente web** (ordenador e iPhone, en el propio servidor) | ✅ Disponible (0.9.25) · [cómo usarlo](server/README.md#cliente-web-ordenador-e-iphone) |

La app funciona sola, sin servidor y sin registrarse. Si quieres tus datos en varios dispositivos, monta el servidor en
tu propia máquina (un programa sin dependencias o Docker) y conecta la app en *Más → Sincronizar*.

## Capturas

Con datos de demostración.

<table>
<tr>
<td align="center"><img src="docs/screenshots/01-hoy.png" width="220" alt="Hoy"><br><sub>Hoy</sub></td>
<td align="center"><img src="docs/screenshots/05-importe.png" width="220" alt="Apuntar"><br><sub>Apuntar</sub></td>
<td align="center"><img src="docs/screenshots/06-saldo.png" width="220" alt="Saldo"><br><sub>Saldo</sub></td>
</tr>
<tr>
<td align="center"><img src="docs/screenshots/08-presupuesto.png" width="220" alt="Presupuesto"><br><sub>Presupuesto</sub></td>
<td align="center"><img src="docs/screenshots/09-informes.png" width="220" alt="Informes"><br><sub>Informes</sub></td>
<td align="center"><img src="docs/screenshots/13-fondo.png" width="220" alt="Fondo de inversión"><br><sub>Inversiones</sub></td>
</tr>
<tr>
<td align="center"><img src="docs/screenshots/02-calendario.png" width="220" alt="Calendario"><br><sub>Calendario</sub></td>
<td align="center"><img src="docs/screenshots/15-deudas.png" width="220" alt="Deudas"><br><sub>Deudas</sub></td>
<td align="center"><img src="docs/screenshots/12-mas.png" width="220" alt="Más"><br><sub>Más</sub></td>
</tr>
</table>

<p align="center"><img src="docs/screenshots/16-panel.png" width="720" alt="Panel de administración del servidor"><br>
<sub>Panel de administración del servidor (en el navegador)</sub></p>

## Qué puedes hacer

**Apuntar**
- Gastos, ingresos y transferencias en pocos toques, con un teclado que también suma y resta.
- Dividir un pago entre varias categorías, añadir comercio, etiquetas y la foto del ticket.
- Programar recibos, nómina o cualquier cosa que se repita (con hora si quieres) y recibir avisos.
- Cada categoría puede tener su cuenta por defecto.

**Organizar**
- Varias **huchas** (personal, pareja, negocio…), cada una con sus cuentas, categorías y color.
- Saldo por secciones, buscador, papelera de 30 días y conciliación con el extracto del banco.
- Deudas con personas y préstamos con su cuadro de amortización.

**Entender tu dinero**
- Presupuesto por categoría con lo que te queda cada mes.
- 15 informes: gastos por categoría, evolución, flujo de caja, tasa de ahorro, patrimonio, inversiones… Cada uno
  explica cómo leerlo. Se exportan a PDF, CSV o QIF.

**Inversiones y cripto**
- Fondos, ETF y cripto por participaciones o unidades, con precios automáticos y rentabilidad.
- Apuntar en la moneda de la cripto (0,0001 BTC) guardando también su valor en euros de ese día.
- Aportaciones periódicas y carteras con varias posiciones.

**Tus datos**
- Importa desde **Money Pro, Monefy, Bluecoins, Firefly III** o extractos del banco (**CSV, OFX, QIF**).
- Copia de seguridad automática en el móvil y en Google Drive (o donde elijas); exportar e importar tus datos con sus ajustes.
- Sincronización con **tu propio servidor**: funciona sin conexión y junta los cambios de cada dispositivo campo a campo.
- **Huchas compartidas**: invita por nombre o con un código; cada uno con su rol, se ve quién apuntó qué.
- **Panel de administración** en el navegador para usuarios, huchas, invitaciones, copias y errores.
- Bloqueo con PIN o huella (cubre toda la app y frena a quien prueba PINs) y modo privado para ocultar los importes.

**Cómoda de usar**
- Tutoriales guiados sobre la propia app, tema claro y oscuro, modo sencillo, español e inglés, móvil y tablet.

## Instalar

1. Descarga la APK desde **[Releases](../../releases/latest)**:
   - `TupuCash-<versión>-arm64.apk` → la mayoría de móviles.
   - `TupuCash-<versión>-universal.apk` → si la anterior no se instala.
2. Ábrela en el móvil y permite instalar desde tu navegador o gestor de archivos.

Para comprobar que la APK es auténtica, mira [Seguridad](#seguridad).

**Actualizar:** la propia app avisa cuando hay una versión nueva y la instala encima, sin perder datos.
Se configura en *Más → Ajustes → Actualizaciones* (al abrirla, cada día, semana, mes o solo a mano).
La comprobación solo consulta la lista pública de versiones de este repositorio.

## Privacidad

- Sin registro, sin anuncios y sin estadísticas de uso.
- Todo se guarda en el móvil. La app solo se conecta a internet para los precios de fondos y cripto (Yahoo Finance
  y CoinGecko), los tipos de cambio, la inflación del INE (si la tienes activada), para comprobar si hay versión nueva
  (si lo tienes activado) y, si lo configuras, con tu propio servidor de sincronización.

## Seguridad

**Las versiones publicadas van firmadas con la clave del proyecto.** Huella SHA-256 del certificado:

```
86:F5:C0:85:10:63:3D:A2:B7:4F:03:63:5F:6D:8C:7B:D7:75:9B:DE:99:D9:41:5D:4F:3D:07:EC:29:38:8A:E7
```

Puedes comprobarlo con `apksigner verify --print-certs TupuCash-<versión>-arm64.apk` (de las Android build-tools):
debe salir esa huella. Android solo instala una actualización si va firmada con la misma clave que la app que ya
tienes, así que nadie puede colarte otra app como si fuera una actualización.

**Cada versión publica el SHA-256 de sus APK** (en `SHA256SUMS.txt` y en GitHub). Al actualizarse desde la app, se
comprueba antes de instalar: si lo descargado no coincide exactamente, se borra y no se instala. A mano:
`sha256sum TupuCash-<versión>-arm64.apk`.

**`SHA256SUMS.txt` va firmado dos veces** con las claves de versiones del proyecto: `SHA256SUMS.txt.sig` (ECDSA P-256)
y, desde la 0.9.22, `SHA256SUMS.txt.mldsa65.sig` (ML-DSA-65, postcuántica). El servidor comprueba **las dos** antes de
actualizarse solo. A mano, con las claves públicas [`tupucash-release.pub`](server/deploy/tupucash-release.pub) y
[`tupucash-release-mldsa65.pub`](server/deploy/tupucash-release-mldsa65.pub) (la segunda, con OpenSSL 3.5 o más nuevo):

```sh
openssl dgst -sha256 -verify tupucash-release.pub -signature SHA256SUMS.txt.sig SHA256SUMS.txt
openssl pkeyutl -verify -rawin -pubin -inkey tupucash-release-mldsa65.pub -in SHA256SUMS.txt -sigfile SHA256SUMS.txt.mldsa65.sig
```

**El código se compila y se prueba en público** con [GitHub Actions](../../actions/workflows/build.yml) en cada
versión: puedes ver que este código compila, pasa los tests y descargar la APK resultante. Esa APK va firmada con una
clave de depuración, así que no es idéntica a la oficial; si prefieres no fiarte de nadie, compílala tú (abajo).

**Conexiones a internet** (solo estas):

| Para qué | Servidor |
|---|---|
| Precios de fondos, ETF, acciones y tipos de cambio | Yahoo Finance |
| Precios de cripto | CoinGecko |
| Comprobar si hay versión nueva (configurable o desactivable) | GitHub (lista pública de versiones de este repositorio) |
| Inflación (IPC) para la calculadora y su informe (desactivable; con servidor, la pide él) | INE (servicios.ine.es) |
| Sincronizar (solo si lo conectas) | Tu servidor, el que tú montes |

Ninguna de las cuatro primeras lleva datos tuyos: solo se pide el precio de lo que sigues o la última versión publicada.
Tus datos solo van a tu servidor, si conectas uno, y siempre cifrados (la app no admite conexiones sin cifrar). Con su
certificado propio, la app enseña su huella la primera vez y después solo habla con ese servidor; la sesión se guarda
aparte y no viaja en las copias de seguridad.

**Permisos de Android:**

| Permiso | Para qué |
|---|---|
| Internet | Las conexiones de arriba |
| Notificaciones, alarmas exactas, iniciar al arrancar | Avisos de recibos y cobros a su hora, también tras reiniciar el móvil |
| Huella / biometría | Desbloquear la app (si activas el bloqueo) |
| Instalar aplicaciones | Instalar las actualizaciones que descarga la propia app (Android lo pregunta la primera vez) |
| Estado de la red, segundo plano, vibración | Los añaden las librerías de notificaciones; no se usan para nada más |

**Verificación en dos pasos** (con servidor): en Ajustes → Seguridad, con cualquier app de códigos (Aegis, Google
Authenticator…; si no puedes escanear el QR, copia la clave). Al entrar en un dispositivo o navegador nuevo, y en el panel, se pide además el código. Al activarla
se dan 10 códigos de recuperación de un solo uso; si pierdes el móvil, un administrador te la puede quitar desde el
panel (queda en el registro).

### Criptografía postcuántica

Un ordenador cuántico suficientemente grande podría romper la criptografía de clave pública de hoy (curvas elípticas y
RSA), y lo que se graba ahora se podría descifrar entonces. La Unión Europea pide empezar la transición en 2026 y
tener lo crítico migrado en 2030. TupuCash la hace por fases; esta tabla dice, sin adornos, cómo está cada pieza:

| Pieza | Hoy | ¿Resiste un ordenador cuántico? | Plan |
|---|---|---|---|
| Contraseñas en el servidor | Argon2id | Sí | — |
| Códigos de un solo uso (2 pasos) | TOTP (HMAC) | Sí | — |
| Huellas y comprobación de descargas | SHA-256 | Sí | — |
| Conexión con el servidor (TLS 1.3): intercambio de claves | Híbrido X25519MLKEM768 (X25519 + ML-KEM-768) con la app, Chrome/Edge y Safari desde iOS/macOS 26; X25519 con clientes más antiguos | **Sí** con los clientes actuales: lo grabado hoy no se podrá descifrar mañana | Hecho (0.9.22, comprobado: ver abajo) |
| Conexión con el servidor: certificado | ECDSA P-256 | No, pero solo importa en el momento de conectar (no se puede «grabar ahora y romper después») | Cuando los navegadores admitan certificados postcuánticos |
| Firma de las versiones | Doble: ECDSA P-256 + ML-DSA-65 | **Sí**: para colar una versión hay que romper las dos | Hecho (0.9.22) |
| Instalar la APK como actualización | Firma de Android de la APK | No (depende de Android) | Cuando Android lo admita |
| Datos de las huchas personales en el servidor | **Cifrado de extremo a extremo** (0.9.23): AES-256-GCM campo a campo, claves de Argon2id y HKDF-SHA256 | **Sí** (solo criptografía simétrica: AES-256 y Argon2id resisten) | Hecho (ver abajo) |
| Datos de las huchas compartidas en el servidor | **Cifrado de extremo a extremo** (0.9.24): la clave de la hucha, envuelta para cada miembro con X25519 + ML-KEM-768 | **Sí**: el intercambio híbrido resiste (hay que romper X25519 y ML-KEM) | Hecho (ver abajo) |

Fases: 1) verificación en dos pasos y esta tabla (0.9.19); 2) firma doble de las versiones y TLS postcuántico (0.9.22);
3) cifrado de extremo a extremo de las huchas personales (0.9.23); 4) de las huchas compartidas (0.9.24).

Cómo quedó la fase 2:

- **TLS**: no hizo falta escribir nada. El BoringSSL (de Google) que traen Dart y Flutter ya hace el intercambio híbrido
  X25519MLKEM768, en el servidor y en la app. Comprobado con un servidor que **solo** acepta ese intercambio: la app de
  Android y Chrome conectan; y el servidor de TupuCash lo negocia con OpenSSL 3.5 (una prueba lo vigila en cada
  versión). Safari lo hace desde iOS/macOS 26, según Apple. Los clientes antiguos siguen entrando con X25519.
- **Firma de las versiones**: se firma con OpenSSL 3.5. Para **comprobar** la firma ML-DSA en el servidor no hay
  librería de Dart con buena reputación, así que la comprobación está escrita siguiendo la norma FIPS 204, paso a paso
  (solo comprobar: no maneja nada secreto). Pasa los vectores de prueba oficiales de NIST (las firmas buenas y las
  manipuladas) y firmas hechas con OpenSSL. Y como la firma ECDSA sigue siendo obligatoria, aunque esa comprobación
  tuviera un fallo, la seguridad nunca bajaría de la de antes. Con el cifrado de extremo a extremo, el servidor (y sus copias)
solo guarda datos cifrados: ve cuántas filas hay, de qué tabla y cuándo cambian, pero no qué dicen.

### Cifrado de extremo a extremo

Con servidor, cada hucha (personal o compartida) se cifra **en tu dispositivo** antes de subir (Ajustes → Seguridad → Cifrado de
extremo a extremo; la app lo ofrece una vez y las huchas nuevas se cifran solas). Quien administra el servidor, o quien
tenga su base de datos o sus copias, ve cuántas filas hay, de qué tipo y cuándo cambian, pero no qué dicen: ni
nombres, ni importes, ni notas.

- **La contraseña no sale de la app de Android.** De ella salen, con Argon2id y la sal de tu cuenta, una clave para
  entrar (lo único que recibe el servidor) y otra que abre tus huchas. Las cuentas de antes se pasan solas la primera
  vez que entras.
- **Claves:** cada hucha tiene la suya (al azar), envuelta con la de tu cuenta, que a su vez va envuelta con tu
  contraseña y con una **clave de recuperación** que se enseña una vez. Cada campo va con AES-256-GCM y atado a su sitio
  (hucha, tabla, fila, columna). Solo van en claro el identificador, la hucha a la que pertenece y si está borrada.
- **Si se olvida la contraseña** (o un administrador la cambia): se abren con un dispositivo que ya las tenga abiertas
  o con la clave de recuperación. Sin ninguna de las dos, no hay forma: ni el administrador puede.
- **Dejar de cifrar** una hucha deja una marca firmada con la clave de tu cuenta. Si la clave de una hucha desaparece
  del servidor sin esa marca, tus dispositivos siguen cifrando y lo avisan: el servidor no puede hacer que vuelvan a
  subir los datos a la vista.
- **Límites, sin adornos:** el cliente web y el panel los sirve el propio servidor, así que ahí hay que fiarse de él
  (entran con la contraseña). La primera vez que una cuenta de antes entra desde la app, la contraseña viaja una vez
  más (para pasarla a la clave). Un servidor malintencionado no puede leer las huchas cifradas, pero sí podría borrar
  filas o meter alguna sin cifrar. Las copias que el servidor hizo antes de cifrar siguen sin cifrar hasta que caducan.
  Las apps anteriores a la 0.9.23 tienen que actualizarse para sincronizar si hay huchas cifradas (no pierden nada).
- **Huchas compartidas** (0.9.24): cada cuenta tiene un par X25519 y otro ML-KEM-768 (sacados de la clave de la
  cuenta) y publica su parte pública. El propietario envuelve la clave de la hucha para cada miembro con un intercambio
  híbrido (X25519 efímero + ML-KEM-768, y X25519 entre las claves fijas de los dos, para que el servidor no pueda
  colar una clave suya). Quien entra sin haber activado el cifrado ve la hucha cerrada hasta que lo activa; entonces la
  app del propietario le pasa la clave sola. Al quitar a alguien, la hucha pasa a una clave nueva y se vuelve a subir
  entera: lo nuevo ya no lo puede leer (lo que tenía en su móvil sí lo conserva).
- **Huellas:** cada app fija la clave pública de sus compañeros la primera vez que la ve; si cambia, avisa y no la usa
  hasta que la aceptes. En Ajustes → Seguridad → Cifrado está tu huella y la de cada compañero, para compararlas en
  persona: es lo que garantiza que el servidor no se hace pasar por nadie.
- Las piezas (Argon2id, HKDF, AES-256-GCM) son de pointycastle y X25519 de la librería `cryptography`; se comprueban
  contra las implementaciones de referencia (OpenSSL, el código de los autores de Argon2 y el RFC 7748). ML-KEM-768
  (como la comprobación de ML-DSA de las versiones) no tiene librería de Dart con buena reputación: está escrita
  siguiendo la norma FIPS 203 y se comprueba con los vectores oficiales de NIST (también el rechazo implícito), contra
  OpenSSL 3.5 en los dos sentidos y con 10 000 casos al azar (procedimiento de C2SP) que dan exactamente lo mismo que
  OpenSSL. No divide con datos secretos (el fallo «KyberSlash»), pero Dart no permite garantizar tiempo constante; al ir
  en híbrido con X25519, aunque tuviera un fallo, la clave seguiría protegida por X25519. Las librerías de Dart que han
  aparecido son muy recientes, de una sola persona y sin auditar: se revisará cuando haya una con buena reputación.

## Compilar

Requisitos: Flutter 3.50 o superior, Android SDK y Java 17.

```sh
cd app
flutter pub get
dart run build_runner build      # código generado de la base de datos (drift)
flutter test                     # tests
flutter build apk --release      # sin android/key.properties se firma con la clave de depuración
```

## Licencia

Código bajo [Apache-2.0](LICENSE). Fuente Plus Jakarta Sans bajo [OFL](app/assets/fonts/OFL.txt).

El nombre «TupuCash» y su logo no están cubiertos por la licencia: los forks deben usar un nombre e iconos propios.
