import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// Textos del panel de administración (español e inglés, según el navegador).
class AdminS {
  final String lang;
  const AdminS(this.lang);

  static AdminS of(BuildContext context) => AdminS(Localizations.localeOf(context).languageCode);

  bool get _en => lang == 'en';
  String _(String es, String en) => _en ? en : es;

  String get title => _('Administración', 'Administration');
  String get appName => 'TupuCash';
  String get login => _('Entrar', 'Sign in');
  String get loginSub => _('Solo para administradores del servidor', 'For server administrators only');
  String get username => _('Usuario', 'Username');
  String get password => _('Contraseña', 'Password');
  String get badCredentials => _('Usuario o contraseña incorrectos, o no es administrador', 'Wrong username or password, or not an administrator');
  String get tooMany => _('Demasiados intentos: espera unos minutos', 'Too many attempts: wait a few minutes');
  String get logout => _('Salir', 'Sign out');
  // Verificación en dos pasos
  String get tfTitle => _('Verificación en dos pasos', 'Two-step verification');
  String get tfShort => _('2 pasos', '2-step');
  String get tfOn => _('Activada: al entrar se pide un código de tu app de códigos.', 'On: signing in asks for a code from your authenticator app.');
  String get tfOff => _('Desactivada.', 'Off.');
  String get tfOffer => _('Te recomendamos activarla: así no basta con tu contraseña para entrar al panel ni a tus huchas.',
      'We recommend turning it on: then your password alone is not enough to sign in to the panel or your jars.');
  String get tfEnable => _('Activar', 'Turn on');
  String get tfDisable => _('Quitar', 'Turn off');
  String get tfNotNow => _('Ahora no', 'Not now');
  String get tfPassword => _('Tu contraseña, para confirmar', 'Your password, to confirm');
  String get tfScan => _('Escanea el código con tu app de códigos (Aegis, Google Authenticator…) o escribe la clave a mano. Luego escribe el código que te da.',
      'Scan the code with your authenticator app (Aegis, Google Authenticator…) or type the key by hand. Then enter the code it shows.');
  String get tfKey => _('Clave', 'Key');
  String get tfCode => _('Código', 'Code');
  String get tfNeedOtp => _('Escribe el código de tu app de códigos', 'Enter the code from your authenticator app');
  String get tfBadOtp => _('El código no es válido (o ya se usó)', 'The code is not valid (or was already used)');
  String get tfCodeOrRecovery => _('Código de la app (o de recuperación)', 'App code (or a recovery code)');
  String get tfRecoveryTitle => _('Códigos de recuperación', 'Recovery codes');
  String get tfRecoverySub => _('Guárdalos en un sitio seguro. Cada uno sirve una vez para entrar si pierdes el móvil. No se vuelven a enseñar.',
      'Keep them somewhere safe. Each one signs you in once if you lose your phone. They are not shown again.');
  String get tfCopy => _('Copiar', 'Copy');
  String get tfCopyKey => _('Copiar la clave', 'Copy the key');
  String get tfKeyCopied => _('Clave copiada: pégala en tu app de códigos («Introducir clave»)', 'Key copied: paste it in your authenticator app (“Enter key”)');
  String get tfUseRecovery => _('Usar un código de recuperación', 'Use a recovery code');
  String get tfRecoveryCode => _('Código de recuperación', 'Recovery code');
  String get tfUseApp => _('Usar el código de la app', 'Use the app code');
  String get tfDone => _('Hecho', 'Done');
  String get tfRemove => _('Quitar la verificación en dos pasos', 'Remove two-step verification');
  String tfRemoveQ(String user) => _('¿Quitar la verificación en dos pasos de «$user»? Podrá entrar solo con su contraseña (por ejemplo, si ha perdido el móvil). Queda en el registro.',
      'Remove two-step verification from “$user”? They will be able to sign in with just their password (e.g. if they lost their phone). It is logged.');
  String get tfRemoved => _('Verificación en dos pasos quitada', 'Two-step verification removed');
  String get tfEnabled => _('Verificación en dos pasos activada', 'Two-step verification turned on');
  String get clientApp => _('Cliente', 'Client');
  String get adminApp => _('Admin', 'Admin');
  String get retry => _('Reintentar', 'Retry');
  String get cancel => _('Cancelar', 'Cancel');
  String get save => _('Guardar', 'Save');
  String get create => _('Crear', 'Create');
  String get delete => _('Borrar', 'Delete');
  String get close => _('Cerrar', 'Close');
  String get copy => _('Copiar', 'Copy');
  String get copied => _('Copiado', 'Copied');
  String get done => _('Hecho', 'Done');
  String get none => _('Ninguno', 'None');
  String get never => _('nunca', 'never');
  String get networkError => _('No se ha podido hablar con el servidor', 'Could not reach the server');
  String get sessionExpired => _('La sesión ha caducado: vuelve a entrar', 'Your session expired: sign in again');

  // Secciones
  String get summary => _('Resumen', 'Summary');
  String get users => _('Usuarios', 'Users');
  String get jars => _('Huchas', 'Jars');
  String get invites => _('Invitaciones', 'Invites');
  String get backups => _('Copias', 'Backups');
  String get errors => _('Errores de las apps', 'App errors');
  String get errorsShort => _('Errores', 'Errors');
  String get settings => _('Configuración', 'Settings');
  String get audit => _('Registro', 'Activity');
  String get auditLong => _('Registro de administración', 'Admin activity');

  // Resumen
  String get version => _('Versión', 'Version');
  String get uptime => _('Encendido', 'Uptime');
  String get database => _('Base de datos', 'Database');
  String get freeSpace => _('Libre en el disco', 'Free on disk');
  String get devices => _('Dispositivos', 'Devices');
  String activeDevices(int n) => _('$n activos esta semana', '$n active this week');
  String admins(int n) => n == 1 ? _('1 administrador', '1 administrator') : _('$n administradores', '$n administrators');
  String rows(int n) => n == 1 ? _('1 fila', '1 row') : _('${num(n)} filas', '${num(n)} rows');
  String num(int n) => NumberFormat.decimalPattern(_en ? 'en' : 'es').format(n);
  String get lastBackup => _('Última copia', 'Last backup');
  String unseenErrors(int n) => n == 1 ? _('1 error sin ver', '1 unseen error') : _('$n errores sin ver', '$n unseen errors');
  String get noUnseenErrors => _('Sin errores nuevos', 'No new errors');
  String duration(int s) {
    final d = s ~/ 86400, h = s % 86400 ~/ 3600, m = s % 3600 ~/ 60;
    if (d > 0) return _('$d d $h h', '$d d $h h');
    if (h > 0) return '$h h $m min';
    return '$m min';
  }

  // Usuarios
  String get newUser => _('Nuevo usuario', 'New user');
  String get displayName => _('Nombre (opcional)', 'Name (optional)');
  String get isAdmin => _('Administrador', 'Administrator');
  String get admin => _('Admin', 'Admin');
  String get disabled => _('Desactivado', 'Disabled');
  String get enable => _('Activar', 'Enable');
  String get disable => _('Desactivar', 'Disable');
  String get makeAdmin => _('Hacer administrador', 'Make administrator');
  String get removeAdmin => _('Quitar administrador', 'Remove administrator');
  String get rename => _('Cambiar nombre', 'Rename');
  String get changeUsername => _('Cambiar usuario', 'Change username');
  String get resetPassword => _('Cambiar contraseña', 'Change password');
  String get newPassword => _('Contraseña nueva (mínimo 8)', 'New password (at least 8)');
  String get passwordChanged => _('Contraseña cambiada. Se han cerrado sus sesiones abiertas.', 'Password changed. Their open sessions were closed.');
  String lastSeen(String when) => _('Última conexión: $when', 'Last seen: $when');
  String devicesCount(int n) => n == 1 ? _('1 dispositivo', '1 device') : _('$n dispositivos', '$n devices');
  String jarsCount(int n) => n == 1 ? _('1 hucha', '1 jar') : _('$n huchas', '$n jars');
  String get revoke => _('Cerrar sesión', 'Sign out');
  String get revoked => _('Sesión cerrada', 'Signed out');
  String get deleteUser => _('Borrar usuario', 'Delete user');
  String deleteUserQ(String u) => _('¿Borrar a «$u»?', 'Delete “$u”?');
  String get deleteUserBody => _('Se borran su cuenta, sus dispositivos y sus ajustes. No se puede deshacer.',
      'Their account, devices and settings are deleted. This cannot be undone.');
  String get passTo => _('Sus huchas compartidas pasan a:', 'Their shared jars go to:');
  String get willDelete => _('Se borrarán estas huchas, que solo son suyas:', 'These jars, which only they use, will be deleted:');
  String get lastAdmin => _('Tiene que quedar al menos un administrador', 'There must be at least one administrator');
  String get cantDeleteSelf => _('No puedes borrarte a ti mismo', 'You cannot delete yourself');
  String get usernameTaken => _('Ese usuario ya existe', 'That username is taken');
  String get badUsername => _('Usuario: 2 a 64 letras, números o . _ @ -', 'Username: 2 to 64 letters, digits or . _ @ -');
  String get weakPassword => _('La contraseña necesita al menos 8 caracteres', 'The password needs at least 8 characters');

  // Huchas
  String get owner => _('Propietario', 'Owner');
  String get editor => _('Editor', 'Editor');
  String get viewer => _('Solo lectura', 'Read only');
  String role(String r) => switch (r) { 'owner' => owner, 'viewer' => viewer, _ => editor };
  String get noName => _('(sin nombre)', '(no name)');
  String get encryptedJar => _('Hucha cifrada', 'Encrypted jar');
  String get encryptedBadge => _('Cifrada', 'Encrypted');
  String get resetPasswordE2e => _(
      'Tiene huchas cifradas: con la contraseña nueva no se abrirán solas. Las abrirá desde un dispositivo donde ya las '
          'tenga abiertas o con su clave de recuperación. Nadie más (tampoco tú) puede abrirlas.',
      'They have encrypted jars: the new password will not open them by itself. They will open them from a device where '
          'they are already open, or with their recovery key. Nobody else (not you either) can open them.');
  String get deletedInApp => _('Borrada en la app', 'Deleted in the app');
  String lastChange(String when) => _('Último cambio: $when', 'Last change: $when');
  String get members => _('Miembros', 'Members');
  String get addMember => _('Añadir miembro', 'Add member');
  String get changeRole => _('Cambiar rol', 'Change role');
  String get makeOwner => _('Hacer propietario', 'Make owner');
  String get removeMember => _('Quitar de la hucha', 'Remove from jar');
  String get noSuchUser => _('No existe ese usuario', 'No such user');
  String get alreadyMember => _('Ya es miembro', 'Already a member');
  String get deleteJar => _('Borrar hucha', 'Delete jar');
  String deleteJarBody(String name) => _('La hucha «$name» desaparecerá de todos los dispositivos de sus miembros. No se puede deshacer.',
      'The jar “$name” will disappear from every member’s devices. This cannot be undone.');
  String get typeJarName => _('Escribe el nombre de la hucha para confirmar:', 'Type the jar’s name to confirm:');
  String get jarNameHint => _('Nombre de la hucha', 'Jar name');
  String get select => _('Seleccionar', 'Select');
  String selectedN(int n) => n == 1 ? _('1 seleccionada', '1 selected') : _('$n seleccionadas', '$n selected');
  String deleteN(int n) => _('Borrar ($n)', 'Delete ($n)');
  String deleteJarsQ(int n) => n == 1 ? _('¿Borrar 1 hucha?', 'Delete 1 jar?') : _('¿Borrar $n huchas?', 'Delete $n jars?');
  String get deleteJarsBody => _('Desaparecerán de todos los dispositivos de sus miembros. No se puede deshacer.',
      'They will disappear from every member’s devices. This cannot be undone.');
  String get typeWords => _('Escribe estas tres palabras para confirmar:', 'Type these three words to confirm:');
  String get typeWordsHint => _('Las 3 palabras', 'The 3 words');
  String deletedN(int n) => n == 1 ? _('1 hucha borrada', '1 jar deleted') : _('$n huchas borradas', '$n jars deleted');
  /// Palabras para confirmar un borrado múltiple (cortas y sin tildes, para escribirlas sin dudar).
  List<String> get confirmWords => _en
      ? const ['apple', 'river', 'cloud', 'stone', 'tiger', 'lemon', 'piano', 'candle', 'forest', 'rocket', 'garden', 'window',
          'pencil', 'orange', 'silver', 'bridge', 'castle', 'island', 'mirror', 'yellow']
      : const ['manzana', 'nube', 'piedra', 'tigre', 'limon', 'piano', 'vela', 'bosque', 'cohete', 'jardin', 'ventana', 'lapiz',
          'naranja', 'plata', 'puente', 'castillo', 'isla', 'espejo', 'amarillo', 'tortuga'];
  String get nameMismatch => _('El nombre no coincide', 'The name does not match');
  String get noJars => _('Aún no hay huchas en el servidor', 'No jars on the server yet');

  // Invitaciones
  String get newInvite => _('Nueva invitación', 'New invite');
  String get inviteSignup => _('Alta en el servidor', 'Sign-up');
  String get inviteSignupSub => _('Para crear una cuenta (aunque el registro esté cerrado)', 'To create an account (even with sign-up closed)');
  String get inviteJar => _('Entrar en una hucha', 'Join a jar');
  String get inviteJarSub => _('Para alguien que ya tiene usuario', 'For someone who already has a user');
  String get withJar => _('Y entra en la hucha', 'And joins the jar');
  String get noJar => _('Sin hucha', 'No jar');
  String get validDays => _('Días de validez', 'Valid for (days)');
  String get inviteCode => _('Código de invitación', 'Invite code');
  String inviteCodeSub(String until) => _('Válido hasta el $until. Se usa una vez: en la app, Sincronizar → «Tengo un código».',
      'Valid until $until. Single use: in the app, Sync → “I have a code”.');
  String state(String s) => switch (s) {
        'active' => _('Vigente', 'Active'),
        'used' => _('Usada', 'Used'),
        'cancelled' => _('Anulada', 'Cancelled'),
        _ => _('Caducada', 'Expired'),
      };
  String get cancelInvite => _('Anular', 'Cancel invite');
  String createdBy(String u) => _('Creada por $u', 'Created by $u');
  String usedBy(String u) => _('Usada por $u', 'Used by $u');
  String expires(String when) => _('Caduca el $when', 'Expires $when');
  String get noInvites => _('No hay invitaciones', 'No invites');

  // Copias
  String get backupNow => _('Hacer copia ahora', 'Back up now');
  String get uploadBackup => _('Subir una copia', 'Upload a backup');
  String get download => _('Descargar', 'Download');
  String get restore => _('Recuperar', 'Restore');
  String restoreQ(String name) => _('¿Recuperar «$name»?', 'Restore “$name”?');
  String get restoreBody => _('Lo que hay ahora en el servidor se sustituye por la copia (antes se guarda una copia de lo actual). '
      'Los dispositivos se pondrán al día solos y volverán a subir lo que tengan más reciente.',
      'What is on the server now is replaced by the backup (a copy of the current state is saved first). '
      'Devices will catch up on their own and upload anything newer they have.');
  String get restoreSure => _('Se recupera en caliente: la sincronización se pausa unos segundos.', 'Restored live: sync pauses for a few seconds.');
  String get restored => _('Copia recuperada', 'Backup restored');
  String get backupDone => _('Copia hecha', 'Backup done');
  String get uploaded => _('Copia subida', 'Backup uploaded');
  String kind(String k) => switch (k) {
        'auto' => _('Automática', 'Automatic'),
        'before_restore' => _('Antes de recuperar', 'Before restore'),
        _ => _('Subida', 'Uploaded'),
      };
  String keepHour(int keep, int hour) => _('Se guardan las $keep últimas automáticas; cada día a las $hour:00.',
      'The last $keep automatic ones are kept; every day at $hour:00.');
  String get noBackups => _('Aún no hay copias', 'No backups yet');
  String get notABackup => _('Ese fichero no es una copia del servidor de TupuCash', 'That file is not a TupuCash server backup');

  // Errores de las apps
  String get noErrors => _('Ninguna app ha enviado errores', 'No app has sent errors');
  String reports(int n) => n == 1 ? _('1 envío', '1 report') : _('$n envíos', '$n reports');
  String errorsN(int n) => n == 1 ? _('1 error', '1 error') : _('$n errores', '$n errors');
  String get markSeen => _('Marcar como vistos', 'Mark as seen');
  String get deleteLogs => _('Borrar sus envíos', 'Delete their reports');
  String get seen => _('Visto', 'Seen');

  // Rendimiento de las apps
  String get perf => _('Rendimiento', 'Performance');
  String get perfEmpty => _('Ninguna app ha enviado medidas. Se activan en cada app: Más → Registro de depuración → Medir el rendimiento (24 h).',
      'No app has sent measurements. Turn it on in each app: More → Debug log → Measure performance (24 h).');
  String perfReports(int n) => n == 1 ? _('1 resumen', '1 summary') : _('$n resúmenes', '$n summaries');
  String perfSpan(String from, String to) => _('Del $from al $to', 'From $from to $to');
  String get perfDevice => _('Dispositivo', 'Device');
  String perfCores(Object n) => _('$n núcleos', '$n cores');
  String perfTextScale(Object x) => _('letra ×$x', 'text ×$x');
  String get perfFrames => _('Fotogramas (fluidez)', 'Frames (smoothness)');
  String perfFramesLine(int n, int slowPct, int verySlowPct) =>
      _('$n fotogramas · $slowPct % lentos (más de 17 ms) · $verySlowPct % muy lentos (más de 34 ms)',
          '$n frames · $slowPct % slow (over 17 ms) · $verySlowPct % very slow (over 34 ms)');
  String perfFramesP90(String total, String build, String raster, String max) =>
      _('9 de cada 10 tardan menos de $total ms (construir $build · pintar $raster) · el peor $max ms',
          '9 in 10 take less than $total ms (build $build · paint $raster) · worst $max ms');
  String get perfTimes => _('Arranque, sincronización y precios', 'Startup, sync and prices');
  String get perfScreens => _('Pantallas y pestañas', 'Screens and tabs');
  String get perfDb => _('Base de datos', 'Database');
  String get perfHow => _('veces · mediana · 9 de cada 10 por debajo de · el peor (ms; mediana y p90 aproximados al juntar resúmenes)',
      'times · median · 9 in 10 below · worst (ms; median and p90 approximate when combining summaries)');
  String get perfMemory => _('Memoria y espacio', 'Memory and storage');
  String perfMemoryMax(String mb, String kind) => _('Memoria máxima: $mb MB ($kind)', 'Peak memory: $mb MB ($kind)');
  String get perfMemoryRss => _('la que ocupa la app en el móvil', 'what the app takes on the phone');
  String get perfMemoryJs => _('la de JavaScript del navegador', 'the browser JavaScript heap');
  String get perfNoMemory => _('Este navegador no dice cuánta memoria usa (Safari y Firefox no lo dan): fíjate en los reinicios tras segundo plano (si no la cerraste tú, suele ser el sistema por falta de memoria).',
      'This browser does not report memory use (Safari and Firefox do not): look at the restarts after being in the background (if you did not close it, it is usually the system running out of memory).');
  String perfStorage(String mb) => _('Espacio usado: $mb MB', 'Storage used: $mb MB');
  String get perfCounters => _('Contadores', 'Counters');
  String get perfEvents => _('Cosas lentas (las últimas)', 'Slow things (the latest)');
  String get perfDownload => _('Descargar (JSON)', 'Download (JSON)');
  String get perfDelete => _('Borrar sus medidas', 'Delete its measurements');

  // Configuración
  String get registration => _('Registro abierto', 'Open sign-up');
  String get registrationSub => _('Cualquiera con acceso al servidor puede crearse una cuenta. Si no, solo con invitación.',
      'Anyone who can reach the server can create an account. Otherwise only with an invite.');
  String get logLevel => _('Registro del servidor', 'Server log');
  String get logLevelSub => _('Una línea por petición (info) o además el desglose por tabla (debug). Nunca datos.',
      'One line per request (info) or also a per-table breakdown (debug). Never data.');
  String get backupKeep => _('Copias que se guardan', 'Backups kept');
  String get backupHour => _('Hora de la copia diaria (0–23)', 'Daily backup hour (0–23)');
  String get inviteDays => _('Días que vale una invitación', 'Days an invite is valid');
  String get fixedByEnv => _('Fijado por el entorno del servidor', 'Set by the server environment');
  String get fromEnvNote => _('Valor inicial de server.env: lo que cambies aquí manda', 'Starting value from server.env: what you change here wins');
  String get updates => _('Actualizaciones', 'Updates');
  String updateAvailable(String v) => _('Hay una versión nueva: $v', 'A new version is available: $v');
  String upToDate(String v) => _('Versión $v · es la última', 'Version $v · up to date');
  String currentVersion(String v) => _('Versión $v', 'Version $v');
  String checkedAt(String w) => _('Comprobado: $w', 'Checked: $w');
  String get checkFailed => _('No se ha podido comprobar (sin conexión con GitHub)', "Couldn't check (no connection to GitHub)");
  String get checkNow => _('Buscar ahora', 'Check now');
  String get whatsNew => _('Novedades', "What's new");
  String get updateNow => _('Actualizar ahora', 'Update now');
  String updateQ(String v) => _('¿Actualizar a la $v?', 'Update to $v?');
  String get updateBody => _(
      'El servidor descarga la versión nueva, comprueba que está firmada por el proyecto y se reinstala. Se reinicia '
          'unos segundos: las apps se vuelven a conectar solas.',
      'The server downloads the new version, checks it is signed by the project and reinstalls itself. It restarts for '
          'a few seconds: the apps reconnect on their own.');
  String updating(String v) => _('Actualizando a la $v…', 'Updating to $v…');
  String get updatingSub => _('El panel se recargará solo cuando termine.', 'The panel will reload when it finishes.');
  String get updatePublishing => _('Esa versión aún se está publicando (faltan sus ficheros): se vuelve a mirar sola en unos segundos.',
      'That version is still being published (its files are missing): it checks again by itself in a few seconds.');
  String updateFailed(String m) => _('No se ha podido actualizar: $m', "Couldn't update: $m");
  String get updateDocker => _('Con Docker: actualiza el código y ejecuta docker compose up -d --build.',
      'With Docker: update the code and run docker compose up -d --build.');
  String get updateManual => _('Descarga el paquete y ejecuta sudo ./install.sh (instala también el botón de actualizar).',
      'Download the package and run sudo ./install.sh (it also installs the update button).');
  String get updateCheck => _('Buscar versiones nuevas', 'Check for new versions');
  String get updateCheckSub => _('Una vez al día, en la lista pública de versiones de GitHub. No envía nada tuyo.',
      'Once a day, on the public list of versions on GitHub. Nothing of yours is sent.');
  String get panelAccent => _('Color del panel', 'Panel colour');
  String get panelAccentSub => _('Se guarda con tu cuenta: sale igual en todos tus navegadores.', 'Saved with your account: the same in all your browsers.');
  String accentName(String k) => switch (k) {
        'green' => _('Verde', 'Green'),
        'blue' => _('Azul', 'Blue'),
        'violet' => _('Violeta', 'Violet'),
        'pink' => _('Rosa', 'Pink'),
        'amber' => _('Ámbar', 'Amber'),
        'coral' => _('Coral', 'Coral'),
        'white' => _('Blanco', 'White'),
        _ => k,
      };
  String get deleteDevice => _('Eliminar', 'Delete');
  String get deleteRevokedDevices => _('Eliminar las sesiones cerradas', 'Delete signed-out devices');
  String deletedDevices(int n) => n == 1 ? _('1 dispositivo eliminado', '1 device deleted') : _('$n dispositivos eliminados', '$n devices deleted');
  String get compact => _('Compactar la base de datos', 'Compact the database');
  String compactSub(String x) => _('Recupera el espacio que queda libre al borrar ($x ahora)', 'Frees the space left after deleting ($x now)');
  String compacted(String x) => _('Base compactada: $x recuperados', 'Database compacted: $x freed');
  String reclaimable(String x) => _('$x recuperables', '$x reclaimable');
  String get saved => _('Guardado', 'Saved');
  String get badValue => _('Valor no válido', 'Invalid value');

  // Registro de administración
  String get noAudit => _('Sin acciones todavía', 'No activity yet');
  String action(String a) => switch (a) {
        'login' => _('Entra al panel', 'Signs in'),
        'user.create' => _('Crea un usuario', 'Creates a user'),
        'user.edit' => _('Cambia un usuario', 'Edits a user'),
        'user.delete' => _('Borra un usuario', 'Deletes a user'),
        'device.revoke' => _('Cierra un dispositivo', 'Signs out a device'),
        'jar.member.add' => _('Añade un miembro', 'Adds a member'),
        'jar.member.role' => _('Cambia un rol', 'Changes a role'),
        'jar.member.remove' => _('Quita un miembro', 'Removes a member'),
        'jar.owner' => _('Pasa la propiedad', 'Transfers ownership'),
        'jar.delete' => _('Borra una hucha', 'Deletes a jar'),
        'invite.create' => _('Crea una invitación', 'Creates an invite'),
        'invite.cancel' => _('Anula una invitación', 'Cancels an invite'),
        'backup.create' => _('Hace una copia', 'Makes a backup'),
        'backup.download' => _('Descarga una copia', 'Downloads a backup'),
        'backup.upload' => _('Sube una copia', 'Uploads a backup'),
        'backup.restore' => _('Recupera una copia', 'Restores a backup'),
        'logs.delete' => _('Borra errores', 'Deletes errors'),
        'settings' => _('Cambia la configuración', 'Changes settings'),
        'server.update' => _('Actualiza el servidor', 'Updates the server'),
        'device.delete' => _('Elimina un dispositivo', 'Deletes a device'),
        'db.compact' => _('Compacta la base', 'Compacts the database'),
        _ => a,
      };

  /// Fecha corta legible.
  String when(int? ms) {
    if (ms == null || ms == 0) return never;
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int x) => x.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
  }

  String bytes(int? b) {
    if (b == null) return '—';
    if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(0)} KB';
    if (b < 1024 * 1024 * 1024) return '${(b / 1024 / 1024).toStringAsFixed(1)} MB';
    return '${(b / 1024 / 1024 / 1024).toStringAsFixed(1)} GB';
  }

  /// Mensaje de un error de la API.
  String error(String code, String? message) => switch (code) {
        'bad_credentials' => badCredentials,
        'too_large' => _('Demasiado grande para traerlo aquí', 'Too large to fetch here'),
        'bad_otp' => tfBadOtp,
        'otp_required' => tfNeedOtp,
        'too_many_attempts' => tooMany,
        'last_admin' => lastAdmin,
        'self' => cantDeleteSelf,
        'username_taken' => usernameTaken,
        'bad_username' => badUsername,
        'weak_password' => weakPassword,
        'no_such_user' => noSuchUser,
        'already_member' => alreadyMember,
        'confirm' => nameMismatch,
        'fixed' => fixedByEnv,
        'network' => networkError,
        'unauthorized' => sessionExpired,
        _ => message ?? code,
      };
}

extension AdminSContext on BuildContext {
  AdminS get a => AdminS.of(this);
}
