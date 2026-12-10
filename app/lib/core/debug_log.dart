import 'dart:async';
import 'dart:io';

// ignore: experimental_member_use
import 'package:drift/remote.dart' show DriftRemoteException;
import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:sqlite3/common.dart' show SqliteException;

/// Registro de depuración de la app, **anónimo**: solo números, nombres de tabla, códigos de error, tiempos y el tipo
/// de los errores con el sitio del código donde ocurrieron. Nunca importes, notas, nombres, la dirección del servidor ni
/// el usuario, ni el texto de los errores (podría llevar datos). Se guardan las últimas [maxLines] líneas de los últimos
/// [maxAge] días, para exportarlas y enviarlas si algo falla.
abstract final class DebugLog {
  static const maxLines = 2000;
  static const maxAge = Duration(days: 7);

  static final List<String> _lines = [];
  static File? _file;
  static Future<void> _writes = Future.value();

  static List<String> get lines => List.unmodifiable(_lines);

  /// Carga lo guardado en [dir] (quitando lo viejo). Sin llamarlo, el registro vive solo en memoria (tests).
  static Future<void> init(Directory dir) async {
    if (_file != null) return;
    _file = File('${dir.path}/debug_log.txt');
    try {
      if (await _file!.exists()) {
        final cutoff = DateTime.now().subtract(maxAge);
        final kept = [
          for (final l in await _file!.readAsLines())
            if ((DateTime.tryParse(l.length >= 19 ? l.substring(0, 19) : '') ?? DateTime(2000)).isAfter(cutoff)) l,
        ];
        _lines.insertAll(0, kept.length > maxLines ? kept.sublist(kept.length - maxLines) : kept);
        await _file!.writeAsString(_lines.isEmpty ? '' : '${_lines.join('\n')}\n');
      }
    } catch (_) {}
  }

  static void add(String area, String message) {
    final line = '${DateTime.now().toIso8601String().substring(0, 19)} ${area.padRight(7)} $message';
    _lines.add(line);
    // En el navegador no hay fichero: además, a la consola (es anónimo, como todo el registro).
    if (kIsWeb) debugPrint('TupuCash: $line');
    final trimmed = _lines.length > maxLines + 200;
    if (trimmed) _lines.removeRange(0, _lines.length - maxLines);
    final f = _file;
    if (f == null) return;
    final snapshot = trimmed ? '${_lines.join('\n')}\n' : null;
    _writes = _writes.then((_) async {
      try {
        if (snapshot != null) {
          await f.writeAsString(snapshot);
        } else {
          await f.writeAsString('$line\n', mode: FileMode.append);
        }
      } catch (_) {}
    });
  }

  /// Espera a que lo apuntado esté en el fichero (antes de que termine una tarea de fondo).
  static Future<void> flush() => _writes;

  /// Un error, sin su texto: el tipo y dónde ocurrió dentro de la app.
  static void error(String area, Object error, [StackTrace? stack, String? context]) {
    // Con la base compartida entre isolates, el fallo real viene dentro (y su pila es la del isolate de la base).
    final remote = error is DriftRemoteException ? error : null;
    final cause = remote?.remoteCause ?? error;
    final pos = where(stack).isNotEmpty ? where(stack) : where(remote?.remoteStackTrace);
    add(area, 'ERROR ${context == null ? '' : '$context: '}${error.runtimeType}${remote == null ? '' : ' ← ${describe(cause)}'}$pos');
  }

  /// Lo apuntado después de [since] (marca de tiempo de la última línea ya enviada), solo si entre ello hay algún error;
  /// como mucho las últimas [max] líneas. Para enviarlo al servidor.
  static List<String>? errorReport(String? since, {int max = 500}) {
    final fresh = [
      for (final l in _lines)
        if (since == null || (l.length >= 19 && l.substring(0, 19).compareTo(since) > 0)) l,
    ];
    if (!fresh.any(isError)) return null;
    return fresh.length > max ? fresh.sublist(fresh.length - max) : fresh;
  }

  static bool isError(String line) => line.contains(' ERROR ');

  /// Las últimas [max] líneas (para enviarlas a mano).
  static List<String> tail([int max = 500]) => _lines.length > max ? _lines.sublist(_lines.length - max) : List.of(_lines);

  /// Un error de SQLite sin datos: su código, la operación, el tipo de orden y la tabla (nunca los valores).
  static String describe(Object e) {
    if (e is! SqliteException) return '${e.runtimeType}';
    final sql = e.causingStatement ?? '';
    final verb = RegExp(r'^\s*(\w+)').firstMatch(sql)?.group(1)?.toUpperCase();
    final table = RegExp(r'(?:FROM|INTO|UPDATE|TABLE)\s+"?(\w+)', caseSensitive: false).firstMatch(sql)?.group(1);
    return 'SqliteException ${e.extendedResultCode}${e.operation == null ? '' : ' al ${e.operation}'}'
        '${verb == null ? '' : ' · $verb'}${table == null ? '' : ' $table'}';
  }

  /// Hasta 3 posiciones del código propio de la app (`fichero.dart:línea`) de una pila.
  static String where(StackTrace? stack) {
    if (stack == null) return '';
    final frames = RegExp(r'package:tupucash/([\w/]+\.dart):(\d+)')
        .allMatches(stack.toString())
        .map((m) => '${m.group(1)!.split('/').last}:${m.group(2)}')
        .toList();
    final unique = <String>[];
    for (final f in frames) {
      if (!unique.contains(f)) unique.add(f);
      if (unique.length == 3) break;
    }
    return unique.isEmpty ? '' : ' en ${unique.join(' ← ')}';
  }

  /// Fichero para compartir: una cabecera (versión, sistema…) y las líneas.
  static Future<File> export(Directory dir, Map<String, String> header) async {
    final (name, text) = await exportText(header);
    final f = File('${dir.path}/$name');
    await f.writeAsString(text);
    return f;
  }

  /// El registro con su cabecera: (nombre del fichero, texto). En el navegador se descarga tal cual.
  static Future<(String, String)> exportText(Map<String, String> header) async {
    await _writes;
    final b = StringBuffer()
      ..writeln('Registro de depuración de TupuCash')
      ..writeln('No contiene importes, notas, nombres, la dirección del servidor ni el usuario.')
      ..writeln();
    for (final e in header.entries) {
      b.writeln('${e.key}: ${e.value}');
    }
    b
      ..writeln()
      ..writeln(_lines.isEmpty ? '(vacío)' : _lines.join('\n'));
    return ('TupuCash-registro-${DateTime.now().toIso8601String().substring(0, 10)}.txt', b.toString());
  }

  static void clearForTests() => _lines.clear();
}
