# TupuCash

App de finanzas personales para Android (Flutter) con servidor propio autoalojable (Dart) y panel de administración
web. Fuente de verdad del diseño: `docs/SPEC.md` y `docs/DATA_MODEL.md`.

## Estructura

- `packages/core`: protocolo de sincronización compartido (`Scope`, `Hlc`, `SyncChange`).
- `server/`: servidor (shelf, sqlite3), panel en otro puerto, actualizador firmado. `server/deploy/`: install.sh,
  unidades systemd, Docker.
- `app/`: Flutter (drift, Riverpod 3, `material_ui`). Panel web: `app/lib/admin_main.dart` + `app/lib/admin/`;
  página de entrada HTML en `app/web/login.html`.
- Cliente web: la misma app (`lib/main.dart`) compilada para navegador; lo que cambia por plataforma, en
  `app/lib/platform/` (importaciones condicionales `_io`/`_web`) y `lib/sync/transport*.dart`; lo propio de la web
  (entrada, service worker) en `app/web_client/`. El servidor lo sirve en «/» del puerto de sincronización.

## Comandos

- Entorno: `export ANDROID_HOME=~/sdk/android PATH=~/sdk/flutter/bin:$PATH`
- App: `cd app && flutter analyze && flutter test` (pruebas en dispositivo: `integration_test/`)
- Servidor: `cd server && dart analyze && dart test` · Núcleo: `cd packages/core && dart test`
- Panel web: `server/tool/build_admin_web.sh` · Cliente web: `server/tool/build_client_web.sh <salida>` (probarlo con
  `TUPUCASH_CLIENT_WEB=<salida>` y la skill `probar-web`) · Paquetes del servidor: `server/tool/package.sh`
- Capturas del panel a 3 tamaños: `SHOTS_DIR=<dir> flutter test test/admin_panel_test.dart`
- Código generado de drift: `dart run build_runner build --delete-conflicting-outputs`

## Reglas de código

- Comentarios y documentación en español. Textos de la app en `app/lib/l10n/` (es/en); del panel en
  `app/lib/admin/admin_strings.dart`.
- Avisos con `notice(texto, kind:)` de `ui/kit.dart` (info, success, warning, error); nunca un SnackBar a pelo.
- Esquema de la app: subir `schemaVersion` con su migración y prueba; tablas sincronizadas con `SyncColumns`.
  Esquema del servidor: `Store.schemaVersion` con migración.
- Si cambian los disparadores de sincronización, subir `SyncDb.triggersVersion` (se rehacen al arrancar). En
  disparadores, nada de `INSERT OR REPLACE` (dentro de un «upsert» SQLite lo anula): usar `ON CONFLICT … DO UPDATE`.
- Nada de lo que llega de fuera sin tope: cuerpos (`server/lib/src/limits.dart`), respuestas (`app/lib/data/net.dart`),
  ficheros y nombres de fichero. La app solo habla https.
- Interfaz: comprobar en móvil estrecho con letra 1.3, móvil normal y tablet/escritorio; nada cortado ni partido.
- Web: nada de `dart:io`/`Platform` sin pasar por `platform/` o `kIsWeb` (compila, pero falla al ejecutarse); en el
  navegador cada escritura suelta en la base va a disco: agrupar en transacciones.
- Pruebas de widgets: las escrituras en la base, dentro de `tester.runAsync`; no usar `watch` de drift sobre prefs en
  notifiers (bloquea el tiempo simulado).
- Cada fallo arreglado lleva su prueba; los de seguridad, en `server/test/hardening_test.dart`.

## Cifrado de extremo a extremo

- Las piezas, en `packages/core/lib/src/e2e.dart` (solo se combinan primitivas de pointycastle, probadas contra
  referencias). En la app, `sync/e2e_keyring.dart`; el motor cifra al subir y descifra al bajar: en la base local todo va
  en claro y **nunca** se guarda un valor cifrado (`e1:`).
- Solo van en claro `E2e.plainFields` (lo que el servidor necesita). El servidor no acepta nada más sin cifrar en una
  hucha cifrada.
- La app no manda la contraseña: `Credential.derive` (prelogin → Argon2id → clave de entrar). La web y el panel sí.
- Protocolo de sincronización 2 (el 1 sigue valiendo mientras la cuenta no tenga huchas cifradas).

## Versiones

- Cada versión es el siguiente parche (0.9.11, 0.9.12…); nunca cuatro números.
- `appVersion` (`app/lib/data/updates.dart`) = versión de `app/pubspec.yaml` (lo comprueba un test);
  `serverVersion` en `server/lib/src/version.dart`.
- `SHA256SUMS.txt` de cada versión va firmado dos veces: `SHA256SUMS.txt.sig` (ECDSA) y `SHA256SUMS.txt.mldsa65.sig`
  (ML-DSA-65, OpenSSL 3.5); claves públicas en `server/deploy/tupucash-release.pub` y `tupucash-release-mldsa65.pub`
  (iguales a las de `update.dart`, lo comprueba un test). El actualizador exige las dos: sin la segunda, no instala.
