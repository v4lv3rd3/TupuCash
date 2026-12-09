import 'dart:async';
import 'dart:io';

import 'package:args/args.dart';
import 'package:tupucash_server/tupucash_server.dart';

const _usage = '''
TupuCash server $serverVersion

Uso:
  tupucash-server serve [opciones]           Arranca el servidor
  tupucash-server user add <nombre> [--admin] Crea un usuario (pide la contraseña)
  tupucash-server user passwd <nombre>        Cambia la contraseña
  tupucash-server user list                   Lista los usuarios
  tupucash-server user disable|enable <nombre>
  tupucash-server backup                      Copia de seguridad ahora
  tupucash-server restore [copia.sqlite]      Recupera una copia (con el servidor parado). Sin indicarla,
                                              enseña las copias para elegir; --latest coge la última
  tupucash-server logs [--device <id>] [--limit <n>]
                                              Errores enviados por las apps: resumen por dispositivo,
                                              o los últimos envíos de uno (el id puede ir abreviado)
  tupucash-server fingerprint                 Huella del certificado propio
  tupucash-server self-update                 Instala la última versión publicada si es más nueva (como root;
                                              lo lanza tupucash-update.service cuando se pide desde el panel).
                                              Solo instala versiones firmadas con la clave del proyecto
  tupucash-server version

Opciones comunes:
  --data <dir>     Carpeta de datos (TUPUCASH_DATA; por defecto /var/lib/tupucash si existe, si no ./data)

Opciones de serve (o variables de entorno):
  --port <n>       Puerto (TUPUCASH_PORT, 8443)
  --bind <ip>      Dirección (TUPUCASH_BIND, 0.0.0.0)
  --tls <modo>     self-signed | files | off (TUPUCASH_TLS, self-signed)
  --cert/--key     Certificado y clave PEM para «files» (TUPUCASH_TLS_CERT, TUPUCASH_TLS_KEY)
  --name <host>    Nombre o IP para el certificado propio, repetible (TUPUCASH_TLS_NAMES, separados por comas)
  --registration   Cualquiera puede crearse una cuenta (TUPUCASH_REGISTRATION, no; o desde el panel)
  --backup-keep <n> Copias diarias que se guardan (TUPUCASH_BACKUP_KEEP, 14; o desde el panel)
  --backup-hour <h> Hora de la copia diaria, 0-23 (TUPUCASH_BACKUP_HOUR, 3; o desde el panel)
  --admin-port <n> Puerto del panel de administración (TUPUCASH_ADMIN_PORT, 8444)
  --admin-bind <ip> Dirección del panel (TUPUCASH_ADMIN_BIND, 0.0.0.0)
  --admin-allow <x> Quién entra al panel: private (red de casa), any, off (apagado) o IPs y rangos
                   separados por comas, p. ej. 192.168.1.0/24,10.8.0.5 (TUPUCASH_ADMIN_ALLOW, private)
  --trusted-proxies <x> Proxies (IPs o rangos) de los que se cree X-Forwarded-For/-Proto: así los límites de
                   intentos y la lista del panel ven la IP real del cliente (TUPUCASH_TRUSTED_PROXIES, ninguno)
  --log <nivel>    off | info | debug (TUPUCASH_LOG, info; o desde el panel): una línea por petición; debug añade el
                   desglose por tabla. Nunca apunta contraseñas, tokens, nombres ni el contenido de las filas.

  TUPUCASH_ADMIN_USER y TUPUCASH_ADMIN_PASSWORD crean el administrador al arrancar si aún no hay usuarios.
''';

Future<void> main(List<String> argv) async {
  final p = ArgParser()
    ..addOption('data')
    ..addOption('port')
    ..addOption('bind')
    ..addOption('tls')
    ..addOption('cert')
    ..addOption('key')
    ..addMultiOption('name')
    ..addOption('trusted-proxies')
    ..addFlag('registration', defaultsTo: null)
    ..addOption('backup-keep')
    ..addOption('backup-hour')
    ..addOption('admin-port')
    ..addOption('admin-bind')
    ..addOption('admin-allow')
    ..addOption('log')
    ..addFlag('admin')
    ..addFlag('latest', negatable: false)
    ..addOption('device')
    ..addOption('limit')
    ..addFlag('password-stdin', help: 'Leer la contraseña de la entrada estándar')
    ..addFlag('help', abbr: 'h', negatable: false);
  final ArgResults a;
  try {
    a = p.parse(argv);
  } on FormatException catch (e) {
    stderr.writeln('${e.message}\n\n$_usage');
    exit(64);
  }
  final rest = a.rest;
  if (a['help'] == true || rest.isEmpty) {
    stdout.write(_usage);
    exit(rest.isEmpty && a['help'] != true ? 64 : 0);
  }
  final data = a['data'] as String? ?? ServerConfig.env('DATA') ?? _defaultData();
  try {
    switch (rest.first) {
      case 'serve':
        await _serve(a, data);
      case 'user':
        _user(a, data, rest.skip(1).toList());
      case 'backup':
        final store = _open(data, create: false);
        stdout.writeln(Backups(store, '$data/backups', keep: _int(a['backup-keep'] ?? ServerConfig.env('BACKUP_KEEP'), 14)).run());
        store.close();
      case 'restore':
        final file = rest.elementAtOrNull(1) ?? _chooseBackup(data, latest: a['latest'] == true);
        try {
          final before = restoreBackup(data, file);
          stdout.writeln('Copia recuperada.${before == null ? '' : ' Lo que había antes está en $before'}');
          stdout.writeln('Arranca el servidor de nuevo. Los dispositivos se pondrán al día solos; lo que hubiera en el servidor '
              'después de la copia y siga en algún dispositivo se volverá a subir desde él.');
        } on FormatException catch (e) {
          throw _Fail(e.message);
        } on ArgumentError catch (e) {
          throw _Fail('${e.message}');
        }
      case 'self-update':
        if (!Platform.isLinux) throw _Fail('Solo en Linux, con el servicio instalado por install.sh');
        try {
          final v = await SelfUpdater().run();
          stdout.writeln(v == null ? 'Ya está la última versión ($serverVersion).' : 'Instalada la $v.');
        } on StateError catch (e) {
          throw _Fail(e.message);
        }
      case 'logs':
        final store = _open(data, create: false);
        try {
          _logs(store, a['device'] as String?, _int(a['limit'], 5));
        } finally {
          store.close();
        }
      case 'fingerprint':
        final f = File('$data/tls/cert.pem');
        if (!f.existsSync()) throw const _Fail('Aún no hay certificado propio (se crea al arrancar con --tls self-signed).');
        stdout.writeln(certFingerprint(f.readAsStringSync()));
      case 'version':
        stdout.writeln(serverVersion);
      default:
        throw _Fail('Orden desconocida: ${rest.first}\n\n$_usage');
    }
  } on _Fail catch (e) {
    stderr.writeln(e.message);
    exit(1);
  } on FileSystemException catch (e) {
    // Sin permiso o sin la carpeta: un aviso claro, no una traza.
    stderr.writeln('No se puede usar la carpeta de datos «$data» (${e.osError?.message ?? e.message}).\n'
        'Indícala con --data (con install.sh es /var/lib/tupucash) y ejecútalo como su dueño: sudo -u tupucash …');
    exit(1);
  }
}

/// Carpeta de datos si no se indica: la de install.sh si existe, si no ./data.
String _defaultData() => File('/var/lib/tupucash/tupucash.sqlite').existsSync() ? '/var/lib/tupucash' : './data';

class _Fail implements Exception {
  final String message;
  const _Fail(this.message);
}

int? _optInt(Object? v) => v == null ? null : _int(v, 0);

int _int(Object? v, int def) => v == null ? def : int.tryParse('$v') ?? (throw _Fail('Número no válido: $v'));

/// La base de datos del servidor. Con [create] en falso, para consultar: si no existe no se crea una vacía.
Store _open(String data, {bool create = true}) {
  final file = '$data/tupucash.sqlite';
  if (!create && !File(file).existsSync()) {
    throw _Fail('No hay datos del servidor en «$data». Indica la carpeta con --data (con install.sh es /var/lib/tupucash).');
  }
  Directory(data).createSync(recursive: true);
  return Store.open(file);
}

Future<void> _serve(ArgResults a, String data) async {
  final names = [
    ...(a['name'] as List<String>),
    ...?ServerConfig.env('TLS_NAMES')?.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty),
  ];
  final cfg = ServerConfig(
    dataDir: data,
    port: _int(a['port'] ?? ServerConfig.env('PORT'), 8443),
    bind: a['bind'] as String? ?? ServerConfig.env('BIND') ?? '0.0.0.0',
    tls: parseTlsMode(a['tls'] as String? ?? ServerConfig.env('TLS') ?? 'self-signed'),
    certFile: a['cert'] as String? ?? ServerConfig.env('TLS_CERT'),
    keyFile: a['key'] as String? ?? ServerConfig.env('TLS_KEY'),
    tlsNames: names.isEmpty ? const ['localhost'] : names,
    openRegistration: a['registration'] as bool? ?? (ServerConfig.env('REGISTRATION') == null ? null : ServerConfig.envBool('REGISTRATION', false)),
    backupKeep: _optInt(a['backup-keep'] ?? ServerConfig.env('BACKUP_KEEP')),
    backupHour: _optInt(a['backup-hour'] ?? ServerConfig.env('BACKUP_HOUR')),
    logLevel: (a['log'] as String? ?? ServerConfig.env('LOG')) == null ? null : parseLogLevel(a['log'] as String? ?? ServerConfig.env('LOG')!),
    adminPort: _int(a['admin-port'] ?? ServerConfig.env('ADMIN_PORT'), 8444),
    adminBind: a['admin-bind'] as String? ?? ServerConfig.env('ADMIN_BIND') ?? '0.0.0.0',
    adminAllow: a['admin-allow'] as String? ?? ServerConfig.env('ADMIN_ALLOW') ?? 'private',
    adminWebDir: ServerConfig.env('ADMIN_WEB'),
    clientWebDir: ServerConfig.env('CLIENT_WEB'),
    trustedProxies: a['trusted-proxies'] as String? ?? ServerConfig.env('TRUSTED_PROXIES') ?? 'off',
  );
  // Administrador inicial desde el entorno (Docker).
  final adminUser = ServerConfig.env('ADMIN_USER'), adminPass = ServerConfig.env('ADMIN_PASSWORD');
  if (adminUser != null && adminPass != null) {
    final store = _open(data);
    if (store.userCount() == 0) {
      store.addUser(newId(), adminUser, const PasswordHasher().hash(adminPass), admin: true);
      stdout.writeln('Administrador «$adminUser» creado.');
    }
    store.close();
  }
  final s = await startServer(cfg);
  Future<void> stop(ProcessSignal sig) async {
    stdout.writeln('Parando…');
    s.backups.cancel();
    await s.http.close();
    s.store.close();
    exit(0);
  }

  ProcessSignal.sigint.watch().listen(stop);
  if (!Platform.isWindows) ProcessSignal.sigterm.watch().listen(stop);
}

/// Sin copia indicada: la última (--latest) o la lista para elegir una.
String _chooseBackup(String data, {required bool latest}) {
  final dir = Directory('$data/backups');
  final all = dir.existsSync()
      ? (dir.listSync().whereType<File>().where((f) => f.path.endsWith('.sqlite')).toList()
        ..sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync())))
      : <File>[];
  if (all.isEmpty) throw _Fail('No hay copias en ${dir.path}');
  if (latest) return all.first.path;
  String size(int b) => b > 1 << 20 ? '${(b / (1 << 20)).toStringAsFixed(1)} MB' : '${(b / 1024).toStringAsFixed(0)} KB';
  stdout.writeln('Copias en ${dir.path} (de la más nueva a la más antigua):');
  for (var i = 0; i < all.length; i++) {
    final f = all[i];
    final when = f.lastModifiedSync().toString().substring(0, 16);
    stdout.writeln('  ${(i + 1).toString().padLeft(2)}) ${f.uri.pathSegments.last}   $when   ${size(f.lengthSync())}');
  }
  if (!stdin.hasTerminal) throw const _Fail('Indica cuál: tupucash-server restore <copia.sqlite> (o --latest)');
  stdout.write('¿Cuál recuperar? (número, Intro para cancelar): ');
  final n = int.tryParse(stdin.readLineSync()?.trim() ?? '');
  if (n == null || n < 1 || n > all.length) throw const _Fail('Cancelado: no se ha tocado nada.');
  return all[n - 1].path;
}

String _readPassword(ArgResults a, {String prompt = 'Contraseña: '}) {
  if (a['password-stdin'] == true || !stdin.hasTerminal) {
    final l = stdin.readLineSync() ?? '';
    if (l.isEmpty) throw const _Fail('Contraseña vacía');
    return l;
  }
  String ask(String p) {
    stdout.write(p);
    stdin.echoMode = false;
    try {
      return stdin.readLineSync() ?? '';
    } finally {
      stdin.echoMode = true;
      stdout.writeln();
    }
  }

  final p1 = ask(prompt), p2 = ask('Repítela: ');
  if (p1 != p2) throw const _Fail('Las contraseñas no coinciden');
  return p1;
}

void _user(ArgResults a, String data, List<String> args) {
  if (args.isEmpty) throw const _Fail('Falta la orden: add, passwd, list, disable o enable');
  final store = _open(data);
  try {
    User need(String? name) {
      if (name == null) throw const _Fail('Falta el nombre de usuario');
      return store.userByName(name) ?? (throw _Fail('No existe el usuario «$name»'));
    }

    switch (args.first) {
      case 'add':
        final name = args.elementAtOrNull(1) ?? (throw const _Fail('Falta el nombre de usuario'));
        if (!RegExp(r'^[A-Za-z0-9._@-]{2,64}$').hasMatch(name)) throw const _Fail('Usuario: 2 a 64 letras, números o . _ @ -');
        if (store.userByName(name) != null) throw _Fail('Ya existe «$name»');
        final pw = _readPassword(a);
        if (pw.length < 8) throw const _Fail('La contraseña necesita al menos 8 caracteres');
        store.addUser(newId(), name, const PasswordHasher().hash(pw), admin: a['admin'] == true);
        stdout.writeln('Usuario «$name» creado${a['admin'] == true ? ' (administrador)' : ''}.');
      case 'passwd':
        final u = need(args.elementAtOrNull(1));
        final pw = _readPassword(a, prompt: 'Nueva contraseña: ');
        if (pw.length < 8) throw const _Fail('La contraseña necesita al menos 8 caracteres');
        store.setPassword(u.id, const PasswordHasher().hash(pw));
        stdout.writeln('Contraseña cambiada.');
      case 'list':
        for (final u in store.users()) {
          stdout.writeln('${u.username}${u.isAdmin ? ' (admin)' : ''}${u.disabledAt != null ? ' [desactivado]' : ''}');
        }
      case 'disable' || 'enable':
        final u = need(args.elementAtOrNull(1));
        store.setDisabled(u.id, args.first == 'disable');
        stdout.writeln(args.first == 'disable' ? 'Desactivado (sus sesiones se cierran).' : 'Activado.');
      default:
        throw _Fail('Orden desconocida: user ${args.first}');
    }
  } finally {
    store.close();
  }
}

String _when(int ms) => DateTime.fromMillisecondsSinceEpoch(ms).toIso8601String().substring(0, 16).replaceFirst('T', ' ');

/// Registros que han enviado las apps: un resumen por dispositivo o, con [device], sus últimos envíos.
void _logs(Store store, String? device, int limit) {
  final devices = store.clientLogDevices();
  if (device == null) {
    if (devices.isEmpty) {
      stdout.writeln('Ninguna app ha enviado errores todavía.');
      return;
    }
    stdout.writeln('Dispositivos que han enviado errores (del más reciente al más antiguo):');
    for (final d in devices) {
      final id = (d['deviceId'] as String);
      stdout.writeln('  ${id.substring(0, 8)}  ${d['user']} · ${d['device'] == '' ? 'sin nombre' : d['device']} · app ${d['app']} · '
          '${d['reports']} envíos, ${d['errors']} errores · último ${_when(d['last'] as int)}');
    }
    stdout.writeln('\nPara ver los de uno: tupucash-server logs --device <id>');
    return;
  }
  final match = devices.where((d) => (d['deviceId'] as String).startsWith(device)).toList();
  if (match.isEmpty) throw _Fail('No hay errores de ningún dispositivo que empiece por «$device».');
  if (match.length > 1) throw _Fail('Hay varios dispositivos que empiezan por «$device»: escribe más letras.');
  for (final r in store.clientLogs(deviceId: match.single['deviceId'] as String, limit: limit).reversed) {
    stdout.writeln('── ${_when(r['receivedAt'] as int)} · app ${r['app']} · ${r['platform']} · ${r['errors']} errores');
    for (final l in r['lines'] as List<String>) {
      stdout.writeln('   $l');
    }
  }
}
