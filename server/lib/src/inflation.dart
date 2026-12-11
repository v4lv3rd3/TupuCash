import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:tupucash_core/tupucash_core.dart';

import 'update.dart' show Fetch;
import 'version.dart';

/// GET de un JSON por https (con `Accept: application/json`), sin pasar de [max] bytes.
Future<Uint8List> jsonFetch(Uri url, int max) async {
  if (url.scheme != 'https') throw const HttpException('solo https');
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 15)
    ..userAgent = 'TupuCash-server/$serverVersion';
  try {
    final rq = await client.getUrl(url).timeout(const Duration(seconds: 20));
    rq.headers.set('accept', 'application/json');
    final rs = await rq.close().timeout(const Duration(seconds: 30));
    if (rs.statusCode != 200) throw HttpException('HTTP ${rs.statusCode}', uri: url);
    final b = BytesBuilder(copy: false);
    await for (final c in rs.timeout(const Duration(minutes: 1))) {
      b.add(c);
      if (b.length > max) throw const HttpException('respuesta demasiado grande');
    }
    return b.takeBytes();
  } finally {
    client.close(force: true);
  }
}

/// La inflación (IPC del INE) para las apps conectadas (SPEC §11.5). El servidor la pide al INE solo cuando una app
/// la quiere y toca (como mucho unas pocas veces al mes, [InflationSeries.due]), la guarda en `inflation.json` y la
/// reparte en `GET /api/inflation`. Al INE solo se le pide la serie pública: no se le manda nada de nadie.
class InflationService {
  final String dataDir;
  final Fetch fetch;
  final DateTime Function() now;
  InflationSeries? _series;
  String? error;
  Future<void>? _running;
  DateTime? _lastAttempt;

  InflationService({required this.dataDir, Fetch? fetch, DateTime Function()? now})
      : fetch = fetch ?? jsonFetch,
        now = now ?? DateTime.now {
    try {
      final f = File(_path);
      if (f.existsSync()) _series = InflationSeries.fromJson(jsonDecode(f.readAsStringSync()), source: 'server');
    } catch (_) {
      _series = null; // un fichero roto se vuelve a pedir
    }
  }

  String get _path => '$dataDir/inflation.json';

  /// Lo que hay, pidiendo datos nuevos si toca. Sin nada guardado, espera a la primera petición (como mucho [wait]).
  Future<InflationSeries?> get({Duration wait = const Duration(seconds: 25)}) async {
    final s = _series;
    final t = now();
    // Tras un fallo, no se reintenta hasta pasada una hora (el INE caído no debe recibir una petición por cada app).
    final cooling = _lastAttempt != null && t.difference(_lastAttempt!) < const Duration(hours: 1);
    if ((s == null || s.due(t)) && !cooling) {
      final run = _running ??= _refresh().whenComplete(() => _running = null);
      if (s == null) {
        try {
          await run.timeout(wait);
        } on TimeoutException {
          // Sigue en marcha; la próxima vez estará.
        }
      }
    }
    return _series;
  }

  Future<void> _refresh() async {
    _lastAttempt = now();
    try {
      final body = await fetch(Uri.parse(ineInflationUrl), ineMaxBytes);
      final s = InflationSeries.parseIne(jsonDecode(utf8.decode(body)), fetchedAt: now(), source: 'server');
      if (s == null) {
        error = 'formato';
        return;
      }
      _series = s;
      error = null;
      _lastAttempt = null;
      final tmp = File('$_path.tmp');
      await tmp.writeAsString(jsonEncode(s.toJson()));
      await tmp.rename(_path);
    } catch (e) {
      error = '$e';
    }
  }
}
