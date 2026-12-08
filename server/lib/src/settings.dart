import 'log.dart';
import 'store.dart';

/// Ajustes del servidor que se cambian desde el panel y se guardan en la base (`settings`). Lo que venga de la línea de
/// órdenes o de variables de entorno es solo el **valor inicial**: en cuanto se cambia en el panel, manda el panel.
class ServerSettings {
  final Store store;

  /// Valores iniciales dados al arrancar (línea de órdenes o entorno), clave → valor.
  final Map<String, String> fixed;
  ServerSettings(this.store, {this.fixed = const {}});

  static const defaults = {
    'registration': '0',
    'log': 'info',
    'backup_keep': '14',
    'backup_hour': '3',
    'invite_days': '7',
    'update_check': '1',
  };

  /// Lo guardado desde el panel; si no, lo del arranque; si no, el valor por defecto.
  String value(String key) => store.setting(key) ?? fixed[key] ?? defaults[key]!;

  /// Si ahora mismo vale lo del arranque (entorno) porque en el panel aún no se ha cambiado.
  bool fromEnv(String key) => store.setting(key) == null && fixed.containsKey(key);

  bool get registration => value('registration') == '1';
  bool get updateCheck => value('update_check') == '1';
  LogLevel get logLevel => parseLogLevel(value('log'));
  int get backupKeep => int.parse(value('backup_keep'));
  int get backupHour => int.parse(value('backup_hour'));
  Duration get inviteValid => Duration(days: int.parse(value('invite_days')));

  /// Comprueba y guarda un ajuste. Lanza [FormatException] si el valor no vale.
  void set(String key, String v) {
    if (!defaults.containsKey(key)) throw FormatException('Ajuste desconocido: $key');
    final ok = switch (key) {
      'registration' || 'update_check' => v == '0' || v == '1',
      'log' => const {'off', 'info', 'debug'}.contains(v),
      'backup_keep' => (int.tryParse(v) ?? 0) >= 1 && int.parse(v) <= 365,
      'backup_hour' => (int.tryParse(v) ?? -1) >= 0 && int.parse(v) <= 23,
      'invite_days' => (int.tryParse(v) ?? 0) >= 1 && int.parse(v) <= 90,
      _ => false,
    };
    if (!ok) throw FormatException('Valor no válido para «$key»: $v');
    store.setSetting(key, v);
  }

  Map<String, Object?> toJson() => {
        for (final k in defaults.keys) k: {'value': value(k), 'fromEnv': fromEnv(k)},
      };
}
