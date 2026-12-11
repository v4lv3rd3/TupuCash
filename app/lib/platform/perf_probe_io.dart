import 'dart:io';

import 'package:path_provider/path_provider.dart';

Future<File> _file() async => File('${(await getApplicationSupportDirectory()).path}/perf.json');

/// El estado de la medición (JSON) de este dispositivo.
Future<String?> perfStoreRead() async {
  try {
    final f = await _file();
    return await f.exists() ? await f.readAsString() : null;
  } catch (_) {
    return null;
  }
}

Future<void> perfStoreWrite(String? value) async {
  try {
    final f = await _file();
    if (value == null) {
      if (await f.exists()) await f.delete();
      return;
    }
    await f.parent.create(recursive: true);
    await f.writeAsString(value, flush: true);
  } catch (_) {}
}

/// Memoria del proceso (RSS: lo que ocupa de verdad en la RAM), en bytes.
int? memoryNow() {
  try {
    return ProcessInfo.currentRss;
  } catch (_) {
    return null;
  }
}

String? get memoryKind => 'rss';

/// Lo que ocupa la base de datos (con su diario), en bytes.
Future<int?> storageUsed() async {
  try {
    final base = '${(await getApplicationDocumentsDirectory()).path}/tupucash.sqlite';
    var total = 0;
    for (final p in [base, '$base-wal']) {
      final f = File(p);
      if (await f.exists()) total += await f.length();
    }
    return total;
  } catch (_) {
    return null;
  }
}

/// Milisegundos desde que se empezó a cargar la página (solo en el navegador).
double? msSinceLoad() => null;

/// El dispositivo (sin nada de la persona).
Map<String, Object?> perfDeviceContext() => {
      'os': Platform.operatingSystem,
      'osVersion': Platform.operatingSystemVersion,
      'cores': Platform.numberOfProcessors,
    };

/// Si al abrir se ve que la app se cerró estando en segundo plano (solo se sabe en el navegador; en Android es normal).
bool takeRelaunchedAfterBackground() => false;
void markHidden(bool hidden) {}
