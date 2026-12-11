import '../sync/sync_api.dart';
import 'strings.dart';

/// Textos de la sincronización con un servidor propio.
extension SyncStrings on S {
  String _t(String es, String en) => lang == 'en' ? en : es;

  String get sync => _t('Sincronizar', 'Sync');
  String get syncSection => _t('Sincronización', 'Sync');
  String get syncOff => _t('Solo en este dispositivo', 'On this device only');
  String syncOn(String host) => _t('Conectado a $host', 'Connected to $host');
  String get syncIntro => _t(
      'Conecta la app a tu propio servidor de TupuCash para tener tus huchas en varios dispositivos. '
          'Tus datos van a tu servidor y a ningún otro sitio.',
      'Connect the app to your own TupuCash server to have your jars on several devices. '
          'Your data goes to your server and nowhere else.');
  String get syncHowTo => _t('Cómo montar el servidor: «server/README.md» en el código de TupuCash.',
      'How to run the server: "server/README.md" in the TupuCash source code.');
  String get syncAddress => _t('Dirección del servidor', 'Server address');
  String get syncAddressHint => _t('192.168.1.10:8443 o tupu.midominio.es', '192.168.1.10:8443 or tupu.mydomain.com');
  String get syncContinue => _t('Continuar', 'Continue');
  String get syncCertTitle => _t('Certificado propio del servidor', "Server's own certificate");
  String get syncCertBody => _t(
      'Tu servidor usa un certificado propio. Comprueba que esta huella es la misma que enseña el servidor al arrancar '
          '(o con «tupucash-server fingerprint»). Si coincide, la app solo se conectará a ese servidor.',
      'Your server uses its own certificate. Check that this fingerprint matches the one the server shows when it starts '
          '(or with "tupucash-server fingerprint"). If it matches, the app will only connect to that server.');
  String get syncCertOk => _t('Coincide', 'It matches');
  String get syncCertNo => _t('No coincide', "Doesn't match");
  String get syncHttpTitle => _t('Conexión sin cifrar', 'Unencrypted connection');
  String get syncHttpBody => _t(
      'Con «http://» tus datos y tu contraseña viajan sin cifrar. Úsalo solo dentro de tu casa o detrás de una VPN.',
      'With "http://" your data and password travel unencrypted. Only use it at home or behind a VPN.');
  String get syncHttpOk => _t('Seguir igualmente', 'Continue anyway');
  String get syncSetupTitle => _t('Crea la cuenta de administrador', 'Create the admin account');
  String get syncSetupBody => _t('Es un servidor nuevo: esta será la primera cuenta y podrá crear las de los demás.',
      'This is a new server: this will be the first account and it can create the others.');
  String get syncLoginTitle => _t('Inicia sesión', 'Sign in');
  String get syncRegisterTitle => _t('Crear una cuenta', 'Create an account');
  String get syncRegisterLink => _t('No tengo cuenta: crear una', "I don't have an account: create one");
  String get syncLoginLink => _t('Ya tengo cuenta', 'I already have an account');
  String get syncUser => _t('Usuario', 'Username');

  // Verificación en dos pasos
  String get tfTitle => _t('Verificación en dos pasos', 'Two-step verification');
  String get tfOtpAsk => _t('Escribe el código de 6 cifras de tu app de códigos (o uno de recuperación).',
      'Enter the 6-digit code from your authenticator app (or a recovery code).');
  String get tfCode => _t('Código', 'Code');
  String get tfOn => _t('Activada: al entrar en un dispositivo nuevo se pide un código de tu app de códigos.',
      'On: signing in on a new device asks for a code from your authenticator app.');
  String get tfOff => _t('Desactivada. Actívala para que no baste con tu contraseña para entrar.',
      'Off. Turn it on so your password alone is not enough to sign in.');
  String get tfEnable => _t('Activar', 'Turn on');
  String get tfDisable => _t('Quitar', 'Turn off');
  String get tfNeedsServer => _t('Conéctate a tu servidor para usarla.', 'Connect to your server to use it.');
  String get tfPasswordAsk => _t('Tu contraseña, para confirmar', 'Your password, to confirm');
  String get tfScan => _t('Escanea el código con tu app de códigos (Aegis, Google Authenticator…) o escribe la clave a mano.',
      'Scan the code with your authenticator app (Aegis, Google Authenticator…) or type the key by hand.');
  String get tfOpenApp => _t('Abrir en la app de códigos', 'Open in the authenticator app');
  String get tfKey => _t('Clave', 'Key');
  String get tfConfirmCode => _t('Para terminar, escribe el código que te da ahora la app.', 'To finish, enter the code the app shows now.');
  String get tfRecoveryTitle => _t('Códigos de recuperación', 'Recovery codes');
  String get tfRecoverySub => _t('Guárdalos en un sitio seguro (tu gestor de contraseñas, por ejemplo). Cada uno sirve una vez para entrar si pierdes el móvil. No se vuelven a enseñar.',
      'Keep them somewhere safe (your password manager, for example). Each one signs you in once if you lose your phone. They are not shown again.');
  String get tfCopy => _t('Copiar', 'Copy');
  String get tfCopyKey => _t('Copiar la clave', 'Copy the key');
  String get tfKeyCopied => _t('Clave copiada: pégala en tu app de códigos («Introducir clave»)', 'Key copied: paste it in your authenticator app (“Enter key”)');
  String get tfUseRecovery => _t('Usar un código de recuperación', 'Use a recovery code');
  String get tfUseApp => _t('Usar el código de la app', 'Use the app code');
  String get tfRecoveryAsk => _t('Escribe uno de tus códigos de recuperación (sirve una sola vez).', 'Enter one of your recovery codes (it works once).');
  String get tfCopied => _t('Copiados', 'Copied');
  String get tfDone => _t('Hecho', 'Done');
  String get tfEnabled => _t('Verificación en dos pasos activada; se han cerrado tus otras sesiones', 'Two-step verification turned on; your other sessions were signed out');
  String get tfDisabled => _t('Verificación en dos pasos quitada', 'Two-step verification turned off');
  String get tfAdminOffer => _t('Eres administrador: te recomendamos activar la verificación en dos pasos.',
      'You are an administrator: we recommend turning on two-step verification.');
  String get tfNotNow => _t('Ahora no', 'Not now');
  String get syncPassword => _t('Contraseña', 'Password');
  String get syncPassword2 => _t('Repite la contraseña', 'Repeat the password');
  String get syncPasswordsDiffer => _t('Las contraseñas no coinciden', "Passwords don't match");
  String get syncPasswordShort => _t('Al menos 8 caracteres', 'At least 8 characters');
  String get syncEnter => _t('Entrar', 'Sign in');
  String get syncCreate => _t('Crear y entrar', 'Create and sign in');
  String get syncBothTitle => _t('Este dispositivo ya tiene datos', 'This device already has data');
  String get syncBothBody => _t(
      'En el servidor ya hay huchas tuyas. ¿Qué hacemos con las de este dispositivo?',
      'Your account already has jars on the server. What should happen to the ones on this device?');
  String get syncReplace => _t('Usar solo las del servidor', "Use only the server's");
  String get syncReplaceSub => _t('Se quitan las de este dispositivo (antes se guarda una copia de seguridad).',
      "This device's jars are removed (a backup is saved first).");
  String get syncMerge => _t('Juntar', 'Merge');
  String get syncMergeSub =>
      _t('Las de este dispositivo se suben y conviven con las del servidor.', "This device's jars are uploaded alongside the server's.");
  String get syncNow => _t('Sincronizar ahora', 'Sync now');
  String get syncing => _t('Sincronizando…', 'Syncing…');
  String syncProgress(String phase, int n) =>
      phase == 'push' ? _t('Subiendo… $n', 'Uploading… $n') : _t('Descargando… $n', 'Downloading… $n');
  String get syncNever => _t('Aún sin sincronizar', 'Not synced yet');
  String syncAgo(Duration d) {
    if (d.inMinutes < 1) return _t('Sincronizado hace un momento', 'Synced just now');
    if (d.inHours < 1) return _t('Sincronizado hace ${d.inMinutes} min', 'Synced ${d.inMinutes} min ago');
    if (d.inDays < 1) return _t('Sincronizado hace ${d.inHours} h', 'Synced ${d.inHours} h ago');
    return _t('Sincronizado hace ${d.inDays} días', 'Synced ${d.inDays} days ago');
  }

  String get syncOfflineShort => _t('Sin conexión con el servidor', "Can't reach the server");
  // Sin número: cuenta filas internas (un gasto son varias) y confundiría.
  String syncPending(int n) => _t('cambios pendientes de subir', 'changes waiting to upload');
  String syncUserLine(String u) => _t('Usuario: $u', 'User: $u');
  String get syncFingerprint => _t('Huella del certificado', 'Certificate fingerprint');
  String get syncDisconnect => _t('Desconectar este dispositivo', 'Disconnect this device');
  String get syncDisconnectQ => _t('¿Desconectar del servidor?', 'Disconnect from the server?');
  String get syncDisconnectBody => _t(
      'Los datos se quedan en este dispositivo y en el servidor, pero dejarán de sincronizarse.',
      'Your data stays on this device and on the server, but stops syncing.');
  String get syncDisconnectOk => _t('Desconectar', 'Disconnect');
  String get syncDone => _t('Listo: sincronizado.', 'Done: synced.');
  String get pricesDone => _t('Precios actualizados.', 'Prices updated.');
  String get syncAndPricesDone => _t('Listo: sincronizado y con los precios al día.', 'Done: synced and prices up to date.');
  String pricesFailed(int n) => n == 1
      ? _t('Un precio no se ha podido actualizar (sin conexión o la fuente no responde).',
          'One price could not be updated (offline or the source is not responding).')
      : _t('$n precios no se han podido actualizar (sin conexión o la fuente no responde).',
          '$n prices could not be updated (offline or the source is not responding).');
  String get syncWhat => _t(
      'Se sincronizan tus huchas y los ajustes que viajan con tus datos (tema, idioma, avisos…). '
          'El PIN y la huella son de cada dispositivo.',
      'Your jars and the settings that travel with your data (theme, language, reminders…) are synced. '
          'PIN and fingerprint stay on each device.');

  String syncError(SyncError e) => switch (e.code) {
        'offline' => _t('No se puede conectar con el servidor. Comprueba la dirección, la red y que esté encendido.',
            "Can't reach the server. Check the address, the network and that it's running."),
        'certificate' => _t('El certificado del servidor no es el que se confirmó. Si lo cambiaste a propósito, desconecta y vuelve a conectar.',
            "The server's certificate isn't the one you confirmed. If you changed it on purpose, disconnect and connect again."),
        'not_tupucash' => _t('Ahí no hay un servidor de TupuCash.', "There's no TupuCash server there."),
        'bad_credentials' => _t('Usuario o contraseña incorrectos.', 'Wrong username or password.'),
        'bad_otp' => _t('El código no es válido (o ya se usó).', 'The code is not valid (or was already used).'),
        'otp_required' => _t('Falta el código de verificación.', 'The verification code is missing.'),
        'no_pending' => _t('Empieza otra vez la activación.', 'Start the setup again.'),
        'already_enabled' => _t('Ya está activada.', 'It is already on.'),
        'too_many_attempts' => _t('Demasiados intentos. Espera unos minutos.', 'Too many attempts. Wait a few minutes.'),
        'unauthorized' => _t('La sesión se cerró en el servidor. Desconecta y vuelve a entrar.',
            'The session was closed on the server. Disconnect and sign in again.'),
        'protocol' => _t('La app y el servidor tienen versiones incompatibles: actualiza el que vaya por detrás.',
            'The app and the server versions are incompatible: update the older one.'),
        'clock_ahead' => _t('La hora de este dispositivo va adelantada: corrígela (Ajustes del sistema → Fecha y hora) y tus cambios se subirán.',
            "This device's clock is ahead: fix it (system Settings → Date & time) and your changes will upload."),
        'other_server' => _t('Esa dirección es de otro servidor (con otros datos), no del tuyo.',
            "That address belongs to another server (with other data), not yours."),
        'username_taken' => _t('Ese usuario ya existe.', 'That username is taken.'),
        'bad_username' => _t('Usuario: de 2 a 64 letras, números o . _ @ -', 'Username: 2 to 64 letters, digits or . _ @ -'),
        'weak_password' => _t('La contraseña necesita al menos 8 caracteres.', 'The password needs at least 8 characters.'),
        'registration_closed' => _t('Este servidor no permite crear cuentas: pídesela a quien lo administra.',
            "This server doesn't allow sign-ups: ask its admin for an account."),
        'insecure' => _t('Solo se admiten conexiones cifradas (https). Vuelve a conectar con la dirección https del servidor.',
            'Only encrypted connections (https) are allowed. Connect again with the server\'s https address.'),
        'setup_local_only' => _t('La cuenta de administrador se crea desde la red de casa (o en el servidor con «tupucash-server user add»).',
            'The admin account is created from the home network (or on the server with “tupucash-server user add”).'),
        'busy' => _t('El servidor está ocupado. Prueba en un momento.', 'The server is busy. Try again in a moment.'),
        'too_large' => _t('Demasiados datos de una vez para el servidor.', 'Too much data at once for the server.'),
        'quota' => _t('Has llegado al máximo de huchas de tu cuenta en este servidor.', "You've reached your account's jar limit on this server."),
        'already_setup' => _t('El servidor ya tiene administrador: inicia sesión.', 'The server already has an admin: sign in.'),
        'no_such_user' => _t('No hay ningún usuario con ese nombre en el servidor.', 'There is no user with that name on the server.'),
        'already_member' => _t('Ya está en la hucha.', 'They are already in the jar.'),
        'owner_cannot_leave' => _t('Eres el propietario: pasa la propiedad a otro miembro antes de salir.',
            'You are the owner: make another member the owner before leaving.'),
        'bad_invite' => _t('Ese código no vale: puede que ya se haya usado o haya caducado.', 'That code is not valid: it may have been used or expired.'),
        'forbidden' => _t('No tienes permiso para eso.', "You don't have permission for that."),
        'not_found' => _t('Esa hucha no está en el servidor (o ya no tienes acceso).', "That jar isn't on the server (or you no longer have access)."),
        _ => _t('Error de sincronización (${e.code}${e.message == null ? '' : ': ${e.message}'}).',
            'Sync error (${e.code}${e.message == null ? '' : ': ${e.message}'}).'),
      };
  // ── Huchas compartidas (0.9.5) ──
  String get readOnly => _t('Solo lectura', 'Read only');
  String get sharedJar => _t('Compartida', 'Shared');
  String get readOnlyJar => _t('En esta hucha solo puedes ver: no puedes apuntar ni cambiar nada.',
      'In this jar you can only look: you can’t add or change anything.');
  String byAuthor(String n) => _t('por $n', 'by $n');
  String addedBy(String n) => _t('Apuntado por $n', 'Added by $n');
  String get members => _t('Miembros', 'Members');
  String membersSub(int n) => n <= 1 ? _t('Solo tú · compártela con otros', 'Just you · share it with others') : _t('$n personas', '$n people');
  String get membersNeedServer => _t('Para compartir una hucha, conecta antes con tu servidor (Más → Sincronizar).',
      'To share a jar, connect to your server first (More → Sync).');
  String get membersNotUploaded => _t('Esta hucha aún no está en el servidor: sincroniza y vuelve a intentarlo.',
      'This jar is not on the server yet: sync and try again.');
  String roleName(String r) => switch (r) { 'owner' => _t('Propietario', 'Owner'), 'viewer' => _t('Solo lectura', 'Read only'), _ => _t('Editor', 'Editor') };
  String roleSub(String r) => switch (r) {
        'owner' => _t('Gestiona los miembros y puede borrar la hucha', 'Manages members and can delete the jar'),
        'viewer' => _t('Solo ve: no apunta ni cambia nada', 'Can only look: adds or changes nothing'),
        _ => _t('Apunta y edita', 'Adds and edits'),
      };
  String get you => _t('tú', 'you');
  String get inviteByName => _t('Invitar por nombre de usuario', 'Invite by username');
  String get inviteByNameSub => _t('Alguien que ya tiene usuario en este servidor', 'Someone who already has a user on this server');
  String get inviteByCode => _t('Crear un código de invitación', 'Create an invite code');
  String get inviteByCodeSub => _t('Para pasarlo por mensaje: sirve una vez', 'To send in a message: single use');
  String get chooseRole => _t('¿Qué podrá hacer?', 'What can they do?');
  String get usernameLabel => _t('Nombre de usuario', 'Username');
  String memberAdded(String n) => _t('$n ya está en la hucha', '$n is now in the jar');
  String inviteCodeText(String jar, String code, String until) => _t(
      'Te invito a la hucha «$jar» en TupuCash. En la app: Más → Sincronizar → «Tengo un código» y escribe $code (vale hasta el $until).',
      'I’m inviting you to the jar “$jar” on TupuCash. In the app: More → Sync → “I have a code” and type $code (valid until $until).');
  String get shareCode => _t('Compartir', 'Share');
  String get changeRoleTitle => _t('Cambiar lo que puede hacer', 'Change what they can do');
  String get makeOwner => _t('Pasarle la propiedad', 'Make them the owner');
  String makeOwnerQ(String n) => _t('¿Pasar la hucha a $n?', 'Make $n the owner?');
  String get makeOwnerBody => _t('Será quien gestione los miembros. Tú seguirás como editor.', 'They will manage the members. You stay as an editor.');
  String get removeMember => _t('Quitar de la hucha', 'Remove from the jar');
  String removeMemberQ(String n) => _t('¿Quitar a $n?', 'Remove $n?');
  String get removeMemberBody => _t('La hucha desaparecerá de sus dispositivos en la próxima sincronización. No se borra nada de la hucha.',
      'The jar will disappear from their devices on the next sync. Nothing in the jar is deleted.');
  String get leaveJar => _t('Salir de la hucha', 'Leave the jar');
  String leaveJarQ(String n) => _t('¿Salir de «$n»?', 'Leave “$n”?');
  String get leaveJarBody => _t('Desaparecerá de tus dispositivos. Para volver, el propietario tendrá que invitarte otra vez.',
      'It will disappear from your devices. To come back, the owner will have to invite you again.');
  String get ownerCantLeave => _t('Eres el propietario: pasa la propiedad a otro miembro antes de salir.',
      'You are the owner: make another member the owner before leaving.');
  String get haveCode => _t('Tengo un código de invitación', 'I have an invite code');
  String get haveCodeSub => _t('Para entrar en una hucha que alguien te comparte', 'To join a jar someone shares with you');
  String get joinWithCode => _t('Entrar', 'Join');
  String get codeLabel => _t('Código de invitación', 'Invite code');
  String joinedJar(String n) => _t('Ya estás en «$n»', 'You joined “$n”');
  String get inviteOptional => _t('Código de invitación (si te han dado uno)', 'Invite code (if you were given one)');
  String get inviteRequired => _t('Código de invitación', 'Invite code');
  String get done => _t('Hecho', 'Done');
  String get copy => _t('Copiar', 'Copy');
  String get bgTitle => _t('Con la app cerrada', 'With the app closed');
  String bgOption(String mode) => switch (mode) {
        'pending' => _t('Subir lo pendiente cuando haya red', 'Upload pending changes when online'),
        'every15' => _t('Sincronizar cada 15 min', 'Sync every 15 min'),
        'every60' => _t('Sincronizar cada hora', 'Sync every hour'),
        'every360' => _t('Sincronizar cada 6 horas', 'Sync every 6 hours'),
        _ => _t('No sincronizar', "Don't sync"),
      };
  String get bgHint => _t(
      'Con la app abierta sincroniza siempre: al abrirla, al volver, tras cada cambio y cada 5 min. Con la app cerrada, '
          'Android decide el momento exacto (con el ahorro de batería puede retrasarlo) y gasta algo de batería y datos. '
          'Si el servidor solo es accesible en casa, fuera no podrá y lo intentará más tarde, sin avisos.',
      'With the app open it always syncs: on open, on return, after each change and every 5 min. With the app closed, '
          'Android picks the exact time (battery saver may delay it) and it uses some battery and data. '
          'If the server is only reachable at home, it will fail outside and retry later, silently.');
  String get syncOptions => _t('Opciones de sincronización', 'Sync options');
  String get syncOptionsSub => _t('Con la app cerrada, direcciones del servidor', 'With the app closed, server addresses');
  String get addressesTitle => _t('Direcciones del servidor', 'Server addresses');
  String get addressesHint => _t(
      'Si llegas al mismo servidor de varias formas (en casa, por VPN, con un dominio…), añádelas. Se prueban por orden y se '
          'usa la primera que responde; el orden es opcional.',
      'If you reach the same server in several ways (at home, over VPN, with a domain…), add them. They are tried in order '
          'and the first one that answers is used; the order is optional.');
  String get addressPrimary => _t('principal', 'primary');
  String get addressInUse => _t('en uso', 'in use');
  String get addressAdd => _t('Añadir dirección', 'Add address');
  String get addressUp => _t('Subir', 'Move up');
  String get addressDown => _t('Bajar', 'Move down');
  String get addressRemove => _t('Quitar', 'Remove');
  String get addressDuplicate => _t('Esa dirección ya está.', 'That address is already there.');
  String get addressNoFingerprint => _t('certificado de una autoridad', 'certificate from an authority');
  String get addressHttp => _t('sin cifrar', 'unencrypted');
  String get discard => _t('Descartar', 'Discard');
  String get unsavedTitle => _t('¿Guardar los cambios?', 'Save changes?');
  String get unsavedBody => _t('Has cambiado las opciones de sincronización y no las has guardado.',
      "You changed the sync options and haven't saved them.");
  String get optionsSaved => _t('Opciones guardadas.', 'Options saved.');
  String get debugLogExport => _t('Registro de depuración', 'Debug log');
  String get debugLogTitle => _t('Registro de depuración', 'Debug log');
  String get perfTitle => _t('Medir el rendimiento', 'Measure performance');
  String perfOffSub(bool server) => _t(
      'Durante 24 h mide el arranque, lo que tarda cada pantalla, los tirones, la memoria y la base de datos. Solo números, sin tus datos. '
          '${server ? 'Se envía a tu servidor (se ve en el panel).' : 'Se apunta en este registro.'}',
      'For 24 h it measures startup, how long each screen takes, stutters, memory and the database. Numbers only, none of your data. '
          '${server ? 'It is sent to your server (shown in the admin panel).' : 'It is written to this log.'}');
  String perfOnSub(DateTime until, int pending, int sent) {
    final when = '${until.day}/${until.month} ${until.hour.toString().padLeft(2, '0')}:${until.minute.toString().padLeft(2, '0')}';
    return _t('Midiendo hasta el $when · $sent enviados${pending > 0 ? ' · $pending por enviar' : ''}',
        'Measuring until $when · $sent sent${pending > 0 ? ' · $pending to send' : ''}');
  }

  String get perfStarted => _t('Midiendo el rendimiento durante 24 h. Usa la app con normalidad.', 'Measuring performance for 24 h. Use the app as usual.');
  String get perfStopped => _t('Medición parada: lo medido se ha guardado y enviado.', 'Measurement stopped: what was measured has been saved and sent.');
  String get perfOnShort => _t('Midiendo el rendimiento', 'Measuring performance');
  String get debugLogRowSub => _t('Para enviarlo si algo falla: anónimo, sin tus datos', "To send it if something fails: anonymous, none of your data");
  String get debugLogSave => _t('Guardar en el móvil', 'Save on the phone');
  String get debugLogSaveSub => _t('Elige dónde (por ejemplo, Descargas)', 'Choose where (e.g. Downloads)');
  String get debugLogShare => _t('Compartir', 'Share');
  String get debugLogShareSub => _t('Por correo, mensajería…', 'By email, messaging…');
  String get debugLogSaved => _t('Registro guardado.', 'Log saved.');
  String get optionsSearch => _t('Buscar opciones', 'Search options');
  String get optionsSearchHint => _t('Buscar: tema, PIN, copia, importar…', 'Search: theme, PIN, backup, import…');
  String get optionsNotFound => _t('No hay ninguna opción con eso.', 'No option matches that.');
  String get helpSection => _t('Ayuda', 'Help');
  String get debugLogServer => _t('Enviar a mi servidor', 'Send to my server');
  String get debugLogServerSub => _t('Lo recibe el servidor al que te conectas', 'Goes to the server you connect to');
  String get debugLogSent => _t('Registro enviado al servidor.', 'Log sent to the server.');
  String get debugLogNotSent => _t('No se ha podido enviar (¿servidor accesible y actualizado?).', 'Could not send it (is the server reachable and up to date?).');
  String get debugLogGithub => _t('Informar en GitHub', 'Report on GitHub');
  String get debugLogGithubSub => _t('Abre un aviso nuevo con las últimas líneas: revísalo antes de enviarlo',
      'Opens a new issue with the last lines: check it before sending');
  String get sendErrorsOpt => _t('Enviar errores al servidor', 'Send errors to the server');
  String get sendErrorsOptSub => _t('Si estás conectado, el registro anónimo se envía solo cuando hay errores',
      'When connected, the anonymous log is sent by itself when there are errors');
  String get debugLogSub => _t(
      'Si algo falla, envía este registro. Es anónimo: solo tiempos, cantidades de filas y códigos de error; '
          'ni importes, ni notas, ni nombres, ni la dirección del servidor.',
      "If something goes wrong, send this log. It's anonymous: only timings, row counts and error codes; "
          'no amounts, notes, names or server address.');
  String get syncInsecureAddress => _t(
      'Sin cifrar (http) no: la contraseña y tus datos irían a la vista de cualquiera en la red. Usa la dirección https del servidor.',
      'Not unencrypted (http): your password and data would be visible to anyone on the network. Use the server\'s https address.');
  String get syncBadAddress => _t('Esa dirección no es válida.', "That address isn't valid.");
}
