import 'strings.dart';

/// Textos del cifrado de extremo a extremo.
extension E2eStrings on S {
  String _t(String es, String en) => lang == 'en' ? en : es;

  String get e2eTitle => _t('Cifrado de extremo a extremo', 'End-to-end encryption');
  String get e2eOldServer => _t('Tu servidor aún no lo admite: actualízalo', 'Your server does not support it yet: update it');
  String get e2eOff => _t('Desactivado: quien administra el servidor podría ver tus huchas', 'Off: whoever runs the server could see your jars');
  String e2eOn(int n) => n == 1
      ? _t('Activado en 1 hucha: el servidor no puede ver lo que hay dentro', 'On for 1 jar: the server cannot see what is inside')
      : _t('Activado en $n huchas: el servidor no puede ver lo que hay dentro', 'On for $n jars: the server cannot see what is inside');
  String get e2eLockedPassword => _t('Cerrado en este dispositivo: ábrelo con tu contraseña', 'Locked on this device: open it with your password');
  String get e2eLockedRecovery =>
      _t('Cerrado: tu contraseña cambió; hace falta tu clave de recuperación', 'Locked: your password changed; your recovery key is needed');
  String get e2eIntro => _t(
      'Tus huchas se cifran en este dispositivo antes de llegar al servidor, con una clave que sale de tu contraseña y '
          'nunca sale de aquí. Quien administra el servidor (o tiene sus copias) ve cuántas cosas hay y cuándo cambian, '
          'pero no qué dicen: ni nombres, ni importes, ni notas.',
      'Your jars are encrypted on this device before they reach the server, with a key that comes from your password and '
          'never leaves here. Whoever runs the server (or has its backups) sees how many things there are and when they '
          'change, but not what they say: no names, amounts or notes.');
  String get e2eJars => _t('Huchas', 'Jars');
  String e2eSharedOn(int withKey, int waiting) => waiting == 0
      ? _t('Compartida y cifrada: todos tienen la clave', 'Shared and encrypted: everyone has the key')
      : _t('Compartida y cifrada: $waiting aún sin la clave (la recibe al activar el cifrado)',
          'Shared and encrypted: $waiting still without the key (they get it when they turn encryption on)');
  String get e2eSharedOff => _t('Compartida, sin cifrar', 'Shared, not encrypted');
  String get e2eWaitingOwner => _t('Cifrada: esperando a que su propietario te dé la clave (se hace solo)',
      'Encrypted: waiting for its owner to give you the key (it happens by itself)');
  String get e2eMyFingerprint => _t('Tu huella', 'Your fingerprint');
  String get e2eMyFingerprintSub => _t(
      'Compárala en persona con la que ven de ti los que comparten huchas contigo: si coincide, nadie (tampoco el servidor) se está haciendo pasar por ti.',
      'Compare it in person with the one people who share jars with you see for you: if it matches, nobody (not even the server) is impersonating you.');
  String get e2ePeople => _t('Con quién compartes', 'Who you share with');
  String get e2eWaitingPerson => _t('Aún no ha activado el cifrado', 'Has not turned encryption on yet');
  String get e2eKeyChanged => _t('¡Su clave ha cambiado! Comprueba su huella en persona antes de aceptarla',
      'Their key has changed! Check their fingerprint in person before accepting it');
  String get e2eAcceptKey => _t('Aceptar la nueva', 'Accept the new one');
  String get e2eNotOwner => _t('Solo la puede cifrar su propietario', 'Only its owner can encrypt it');
  String get e2eEncrypted => _t('Cifrada', 'Encrypted');
  String get e2eTampered => _t('El servidor dice que ya no está cifrada, pero no lo hizo ningún dispositivo tuyo: se sigue cifrando',
      'The server says it is no longer encrypted, but none of your devices did that: it stays encrypted');
  String get e2eNotEncrypted => _t('Sin cifrar', 'Not encrypted');
  String get e2eNewJars => _t('Cifrar también las huchas nuevas', 'Also encrypt new jars');
  String get e2eNewJarsSub => _t('Las que crees a partir de ahora, antes de subirlas', 'The ones you create from now on, before uploading them');
  String get e2eNewRecovery => _t('Clave de recuperación nueva', 'New recovery key');
  String get e2eNewRecoverySub =>
      _t('Para cuando la de antes se haya perdido: la anterior deja de valer', 'If the old one was lost: the previous one stops working');
  String get e2eBackupsNote => _t(
      'Las copias de seguridad que el servidor hizo antes de cifrar siguen sin cifrar hasta que caduquen (14 días por '
          'defecto). Las copias que guardas tú en el móvil van sin cifrar, como siempre.',
      'Backups the server made before encrypting stay unencrypted until they expire (14 days by default). Backups you '
          'keep on your phone are not encrypted, as always.');
  String get e2eOpen => _t('Abrir con mi contraseña', 'Open with my password');
  String get e2eUseRecovery => _t('Usar la clave de recuperación', 'Use the recovery key');
  String get e2ePasswordAsk => _t('Tu contraseña (la de entrar)', 'Your password (the sign-in one)');
  String get e2eRecoveryAsk => _t('Tu clave de recuperación', 'Your recovery key');
  String get e2eBadPassword => _t('Esa contraseña no abre tus huchas cifradas', 'That password does not open your encrypted jars');
  String get e2eBadRecovery => _t('Esa no es tu clave de recuperación', 'That is not your recovery key');
  String get e2eOpened => _t('Huchas cifradas abiertas en este dispositivo', 'Encrypted jars opened on this device');
  String get e2eWorking => _t('Preparando el cifrado… (en el navegador tarda unos segundos)', 'Preparing encryption… (in the browser it takes a few seconds)');
  String get e2eRecoveryTitle => _t('Tu clave de recuperación', 'Your recovery key');
  String get e2eRecoveryBody => _t(
      'Guárdala en un sitio seguro (un gestor de contraseñas, en papel…). Si olvidas tu contraseña, o un administrador '
          'te la cambia, y no te queda ningún dispositivo con tus huchas abiertas, es la única forma de recuperarlas. No se '
          'vuelve a enseñar.',
      'Keep it somewhere safe (a password manager, on paper…). If you forget your password, or an administrator changes '
          'it, and you have no device left with your jars open, it is the only way to get them back. It is not shown again.');
  String get e2eRecoverySaved => _t('Ya la he guardado', 'I have saved it');
  String get e2eCopy => _t('Copiar', 'Copy');
  String get e2eCopied => _t('Copiada', 'Copied');
  String get e2eOfferTitle => _t('Cifra tus huchas', 'Encrypt your jars');
  String e2eOfferBody(int n) => _t(
      'Tu servidor ya admite cifrado de extremo a extremo. Si lo activas, ${n == 1 ? 'tu hucha se cifra' : 'tus $n huchas se cifran'} '
          'en este dispositivo antes de subir, y ni quien administra el servidor podrá ver lo que hay dentro. Las '
          'compartidas, más adelante.',
      'Your server now supports end-to-end encryption. If you turn it on, ${n == 1 ? 'your jar is' : 'your $n jars are'} '
          'encrypted on this device before uploading, and not even whoever runs the server can see inside. Shared jars, later.');
  String get e2eOfferYes => _t('Cifrar', 'Encrypt');
  String get e2eNotNow => _t('Ahora no', 'Not now');
  String get e2eTurnOffTitle => _t('¿Dejar de cifrar esta hucha?', 'Stop encrypting this jar?');
  String get e2eTurnOffBody => _t(
      'Se vuelve a subir sin cifrar: quien administra el servidor podrá ver lo que hay dentro.',
      'It is uploaded again unencrypted: whoever runs the server will be able to see inside.');
  String get e2eTurnOff => _t('Dejar de cifrar', 'Stop encrypting');
  String get e2eLockedTitle => _t('Tus huchas cifradas están cerradas aquí', 'Your encrypted jars are locked here');
  String get e2eLockedBody => _t(
      'Este dispositivo aún no tiene la clave para abrirlas. Hasta entonces no se sincronizan (lo que cambies aquí se '
          'sube después).',
      'This device does not have the key to open them yet. Until then they do not sync (what you change here is uploaded later).');
  String get e2eLockedRecoveryBody => _t(
      'Tu contraseña ha cambiado desde que las cifraste. Escribe tu clave de recuperación, o ábrelas en un dispositivo '
          'donde ya se abran: Ajustes → Cifrado → «Guardar la clave con mi contraseña».',
      'Your password changed since you encrypted them. Type your recovery key, or open them on a device where they already '
          'open: Settings → Encryption → “Save the key with my password”.');
  String get e2eRewrap => _t('Guardar la clave con mi contraseña', 'Save the key with my password');
  String get e2eRewrapSub => _t('Si tu contraseña cambió: así tus otros dispositivos las abren con la nueva',
      'If your password changed: so your other devices open them with the new one');
}
