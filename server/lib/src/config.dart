import 'dart:io';

import 'log.dart';
import 'tls.dart';

/// Configuración del servidor: argumentos de la línea de órdenes y, si no, variables de entorno `TUPUCASH_*`.
class ServerConfig {
  final String bind;
  final int port;
  final String dataDir;
  final TlsMode tls;
  final String? certFile, keyFile;

  /// Nombres o IPs que se ponen en el certificado propio (solo informativos: la app comprueba la huella).
  final List<String> tlsNames;
  /// Fijados al arrancar (línea de órdenes o entorno). Null: los decide el ajuste del panel (o su valor por defecto).
  final bool? openRegistration;
  final int? backupKeep, backupHour;
  final LogLevel? logLevel;

  /// Panel de administración: puerto, dirección, quién puede entrar (`private`, `any`, `off` o una lista de IPs y
  /// rangos) y la carpeta con la web del panel.
  final int adminPort;
  final String adminBind;
  final String adminAllow;
  final String? adminWebDir;

  /// Carpeta del cliente web (null: la que va en el paquete, si está).
  final String? clientWebDir;

  /// Proxies de confianza (IPs o rangos, `off` = ninguno): solo de ellos se cree `X-Forwarded-For`.
  final String trustedProxies;

  const ServerConfig({
    this.bind = '0.0.0.0',
    this.port = 8443,
    this.dataDir = './data',
    this.tls = TlsMode.selfSigned,
    this.certFile,
    this.keyFile,
    this.tlsNames = const ['localhost'],
    this.openRegistration,
    this.backupKeep,
    this.backupHour,
    this.logLevel,
    this.adminPort = 8444,
    this.adminBind = '0.0.0.0',
    this.adminAllow = 'private',
    this.adminWebDir,
    this.clientWebDir,
    this.trustedProxies = 'off',
  });

  /// Lo fijado, para [ServerSettings].
  Map<String, String> get fixedSettings => {
        if (openRegistration != null) 'registration': openRegistration! ? '1' : '0',
        if (backupKeep != null) 'backup_keep': '$backupKeep',
        if (backupHour != null) 'backup_hour': '$backupHour',
        if (logLevel != null) 'log': logLevel!.name,
      };

  static String? env(String k) {
    final v = Platform.environment['TUPUCASH_$k'];
    return v == null || v.isEmpty ? null : v;
  }

  static bool envBool(String k, bool def) => switch (env(k)?.toLowerCase()) {
        null => def,
        '1' || 'true' || 'yes' || 'si' || 'sí' || 'on' => true,
        _ => false,
      };

  String get dbPath => '$dataDir/tupucash.sqlite';
  String get backupDir => '$dataDir/backups';
}
