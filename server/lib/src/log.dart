import 'dart:io';

/// Nivel del registro: `off` nada, `info` una línea por petición, `debug` además el desglose por tabla y los rechazos.
enum LogLevel { off, info, debug }

LogLevel parseLogLevel(String s) => switch (s.toLowerCase()) {
      'off' || 'none' || 'no' => LogLevel.off,
      'debug' || 'depuracion' || 'depuración' => LogLevel.debug,
      'info' || '' => LogLevel.info,
      _ => throw FormatException('Nivel de registro desconocido: $s (off, info o debug)'),
    };

/// Registro del servidor (a la salida estándar: lo recogen journalctl o `docker logs`).
///
/// **Nunca** apunta contraseñas, tokens ni el contenido de las filas (importes, notas, nombres), ni nombres de usuario:
/// usuarios y dispositivos van con un identificador corto, así se puede compartir para depurar.
class ServerLog {
  /// Se puede cambiar en marcha (desde el panel).
  LogLevel level;
  final void Function(String line) sink;
  ServerLog({this.level = LogLevel.info, void Function(String line)? sink}) : sink = sink ?? stdout.writeln;

  bool get isDebug => level == LogLevel.debug;

  void info(String m) {
    if (level.index >= LogLevel.info.index) sink('${_stamp()} $m');
  }

  void debug(String m) {
    if (isDebug) sink('${_stamp()}   · $m');
  }

  static String _stamp() => DateTime.now().toUtc().toIso8601String().substring(0, 19);
}

/// Identificador corto (8 caracteres) de un usuario o dispositivo para el registro.
String shortId(String id) => id.replaceAll('-', '').padRight(8, '0').substring(0, 8);

/// Lo que cada petición quiere añadir a su línea del registro.
class RequestNote {
  String? user, device;
  final List<String> parts = [];
  final List<String> debug = [];
}
