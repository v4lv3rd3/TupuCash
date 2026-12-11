import 'dart:io';

import 'package:shelf/shelf_io.dart' as io;

import 'admin_api.dart';
import 'api.dart';
import 'backup.dart';
import 'config.dart';
import 'inflation.dart';
import 'log.dart';
import 'settings.dart';
import 'store.dart';
import 'tls.dart';
import 'update.dart';
import 'version.dart';

/// Arranca el servidor con [cfg]: la sincronización (y el cliente web) en `cfg.port` y el panel de administración en
/// `cfg.adminPort` (si no está apagado). Devuelve los dos `HttpServer`, la huella del certificado y lo demás.
Future<({HttpServer http, HttpServer? admin, String? fingerprint, Store store, Backups backups})> startServer(ServerConfig cfg) async {
  Directory(cfg.dataDir).createSync(recursive: true);
  // Las finanzas de todos y los hashes de las contraseñas: solo para el usuario del servidor.
  restrictDir(cfg.dataDir);
  final store = Store.open(cfg.dbPath);
  restrictFile(cfg.dbPath);
  final settings = ServerSettings(store, fixed: cfg.fixedSettings);
  final log = ServerLog(level: settings.logLevel);
  final proxies = IpAllow.parse(cfg.trustedProxies);
  final allow = IpAllow.parse(cfg.adminAllow);
  final clientWeb = cfg.clientWebDir ?? _bundledWeb('client');
  final api = Api(store,
      settings: settings,
      log: log,
      setupAllow: IpAllow.parse(ServerConfig.env('SETUP_ALLOW') ?? 'private'),
      trustedProxies: proxies,
      clientWebDir: clientWeb,
      inflation: InflationService(dataDir: cfg.dataDir),
      adminPort: cfg.adminPort,
      adminAllow: allow,
      adminUrl: ServerConfig.env('ADMIN_URL'),
      tls: cfg.tls != TlsMode.off);
  final material = switch (cfg.tls) {
    TlsMode.selfSigned => loadOrCreateSelfSigned(cfg.dataDir, names: cfg.tlsNames),
    TlsMode.files => loadFiles(cfg.certFile ?? (throw ArgumentError('Falta --cert')), cfg.keyFile ?? (throw ArgumentError('Falta --key'))),
    TlsMode.off => null,
  };
  final http = material == null
      ? await io.serve(api.handler, cfg.bind, cfg.port)
      : await io.serve(api.handler, cfg.bind, cfg.port, securityContext: material.context());
  http.autoCompress = true;
  http.idleTimeout = const Duration(seconds: 60);
  http.serverHeader = null;
  final backups = Backups(store, cfg.backupDir, settings: settings)..schedule();
  final updates = UpdateChecker(dataDir: cfg.dataDir, enabled: () => settings.updateCheck)..schedule();
  final scheme = material == null ? 'http' : 'https';
  stdout.writeln('TupuCash server $serverVersion escuchando en $scheme://${cfg.bind}:${http.port} (datos: ${cfg.dataDir})');
  if (material != null) stdout.writeln('Huella del certificado (SHA-256): ${material.fingerprint}');
  stdout.writeln('Registro: ${settings.logLevel.name} (sin contraseñas, tokens, nombres ni contenido de las filas)');
  if (cfg.tls == TlsMode.off) stdout.writeln('AVISO: sin cifrar. Úsalo solo detrás de un proxy con HTTPS o en una red de confianza.');
  if (!proxies.off) stdout.writeln('Proxies de confianza: ${cfg.trustedProxies} (se usa la IP de X-Forwarded-For)');

  // Panel de administración, en su propio puerto (para no tener que exponerlo junto a la sincronización).
  HttpServer? admin;
  if (!allow.off) {
    final adminApi = AdminApi(store,
        settings: settings,
        backups: backups,
        updates: updates,
        dataDir: cfg.dataDir,
        webDir: cfg.adminWebDir ?? _bundledWeb('admin'),
        log: log,
        allow: allow,
        trustedProxies: proxies,
        clientPort: clientWeb == null ? null : cfg.port,
        clientUrl: ServerConfig.env('CLIENT_URL'),
        secureCookie: material != null);
    admin = material == null
        ? await io.serve(adminApi.handler, cfg.adminBind, cfg.adminPort)
        : await io.serve(adminApi.handler, cfg.adminBind, cfg.adminPort, securityContext: material.context());
    admin.autoCompress = true;
    admin.idleTimeout = const Duration(seconds: 60);
    admin.serverHeader = null;
    stdout.writeln('Panel de administración en $scheme://${cfg.adminBind}:${admin.port} (acceso: ${cfg.adminAllow})');
  } else {
    stdout.writeln('Panel de administración apagado (TUPUCASH_ADMIN_ALLOW=off)');
  }
  if (store.userCount() == 0) {
    stdout.writeln('Aún no hay usuarios: la primera persona que se conecte desde la app creará la cuenta de administrador '
        '(o créala ya con «tupucash-server user add <nombre> --admin»).');
  }
  return (http: http, admin: admin, fingerprint: material?.fingerprint, store: store, backups: backups);
}

/// Las webs que van en el paquete: `<paquete>/web/admin` (panel) y `<paquete>/web/client` (cliente web); el
/// ejecutable está en `<paquete>/bin`.
String? _bundledWeb(String which) {
  final exe = File(Platform.resolvedExecutable).parent.parent.path;
  final dir = '$exe/web/$which';
  return File('$dir/index.html').existsSync() ? dir : null;
}
