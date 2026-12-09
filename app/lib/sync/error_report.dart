
import '../core/debug_log.dart';
import '../data/updates.dart' show appVersion;
import 'sync_api.dart';
import '../platform/info.dart';

/// Preferencias del dispositivo (no se sincronizan): enviar los errores al servidor (sí por defecto) y hasta dónde
/// se ha enviado ya el registro.
const sendLogsPref = 'sendLogs', logsSentPref = 'logsSentUpTo';

/// Envía al servidor el registro de depuración (anónimo): lo nuevo desde el último envío si entre ello hay algún error,
/// o, con [all], las últimas líneas aunque no haya errores. Devuelve cuántas líneas se han enviado (0: nada que enviar).
Future<int> sendErrorReport(SyncApi api, Map<String, String> prefs, Future<void> Function(String key, String value) setPref,
    {bool all = false}) async {
  if (!all && prefs[sendLogsPref] == '0') return 0;
  final lines = all ? DebugLog.tail() : DebugLog.errorReport(prefs[logsSentPref]);
  if (lines == null || lines.isEmpty) return 0;
  await api.call('POST', '/api/logs', {
    'app': appVersion,
    'platform': '$osName $osVersion',
    'lines': lines,
  });
  await setPref(logsSentPref, lines.last.substring(0, 19));
  DebugLog.add('sync', 'registro enviado al servidor (${lines.length} líneas)');
  return lines.length;
}
