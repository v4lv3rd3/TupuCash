import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tupucash/admin/perf_summary.dart';
import 'package:tupucash/core/perf.dart';
import 'package:tupucash/data/db.dart';
import 'package:tupucash/data/repository.dart';

void main() {
  setUp(Perf.resetForTests);
  tearDown(Perf.resetForTests);

  test('sin medir no se apunta nada (cada medida es un «if» que no hace nada)', () {
    Perf.time('sync', 100);
    Perf.frame(1000, 2000, 3000);
    Perf.memory(1 << 20);
    Perf.event('algo');
    Perf.count('x');
    expect(Perf.active, isFalse);
    expect(Perf.hasData, isFalse);
  });

  test('midiendo: tiempos, fotogramas, memoria y cosas lentas en un resumen (y empieza otro)', () {
    Perf.setUntil(DateTime.now().add(const Duration(hours: 1)));
    for (var i = 1; i <= 100; i++) {
      Perf.time('pantalla:Saldo', i.toDouble());
    }
    Perf.frame(5000, 8000, 12000); // bien
    Perf.frame(10000, 15000, 25000); // lento
    Perf.frame(20000, 30000, 50000); // muy lento
    Perf.memory(100 << 20);
    Perf.memory(150 << 20);
    Perf.count('reinicios tras segundo plano');
    Perf.event('pantalla Saldo 610 ms');
    final r = Perf.takeReport({'os': 'web'}, memoryKind: 'jsHeap', storageBytes: 1234);
    final saldo = (r['timings'] as Map)['pantalla:Saldo'] as Map;
    expect((saldo['n'], saldo['p50'], saldo['p90'], saldo['max']), (100, 51, 91, 100));
    final f = r['frames'] as Map;
    expect((f['n'], f['slow'], f['verySlow']), (3, 2, 1));
    expect((r['memory'] as Map)['max'], 150 << 20);
    expect(r['storage'], 1234);
    expect((r['counters'] as Map)['reinicios tras segundo plano'], 1);
    expect(r['events'], hasLength(1));
    expect(jsonDecode(jsonEncode(r)), isA<Map>(), reason: 'se envía como JSON');
    expect(Perf.line(r), contains('fotogramas 3 (lentos 66 %'));
    expect(Perf.hasData, isFalse, reason: 'el siguiente resumen empieza vacío');
    // Muchas medidas: se guarda una muestra, pero cuántas y el máximo son exactos.
    for (var i = 0; i < 5000; i++) {
      Perf.time('db:select', i % 10 == 0 ? 50 : 1);
    }
    final s = ((Perf.takeReport(const {})['timings'] as Map)['db:select'] as Map);
    expect((s['n'], s['max'], s['p50']), (5000, 50, 1));
  });

  test('se apaga sola al pasar la hora', () {
    Perf.setUntil(DateTime.now().subtract(const Duration(seconds: 1)));
    expect(Perf.active, isFalse);
    Perf.time('sync', 1);
    expect(Perf.hasData, isFalse);
  });

  test('la base de datos: tiempos por tipo de orden y de cada transacción, sin valores', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = Repository(db);
    await repo.ensureDefaultJar('es');
    Perf.setUntil(DateTime.now().add(const Duration(hours: 1)));
    await repo.watchJars().first;
    await db.transaction(() async {
      await repo.setPref('qeAskTime', '0');
    });
    final r = Perf.takeReport(const {});
    final t = r['timings'] as Map;
    expect(t.keys, containsAll(['db:select', 'db:transacción']));
    expect(jsonEncode(r), isNot(contains('qeAskTime')), reason: 'nunca los valores ni las claves');
  });

  test('panel: junta los resúmenes de un dispositivo', () {
    Map<String, dynamic> row(int from, int frames, int slow, Map<String, Object?> timings, {int? mem}) => {
          'report': {
            'from': from, 'to': from + 300000, 'context': {'os': 'android', 'app': '0.9.21'},
            'timings': timings,
            'frames': {'n': frames, 'slow': slow, 'verySlow': 0, 'total': {'p90': 10, 'max': 40}, 'build': {'p90': 4}, 'raster': {'p90': 6}},
            'memory': {'kind': 'rss', 'max': ?mem},
            'counters': {'reinicios tras segundo plano': 1},
            'events': ['10:00:00 db select transactions 230 ms'],
          },
        };
    final p = PerfSummary.of([
      row(2000000, 100, 10, {'sync': {'n': 1, 'p50': 100, 'p90': 100, 'max': 100}}, mem: 200 << 20),
      row(1000000, 300, 0, {'sync': {'n': 3, 'p50': 200, 'p90': 300, 'max': 900}, 'pantalla:Saldo': {'n': 2, 'p50': 50, 'p90': 80, 'max': 90}},
          mem: 150 << 20),
    ]);
    expect(p.reports, 2);
    expect((p.frames, p.slowFrames), (400, 10));
    final sync = p.group('').single;
    expect((sync.n, sync.p50, sync.p90, sync.max), (4, 175, 250, 900), reason: 'medias pesadas por cuántas hubo; el máximo, el de verdad');
    expect(p.group('pantalla:').single.key, 'pantalla:Saldo');
    expect(p.memoryMax, 200 << 20);
    expect(p.counters['reinicios tras segundo plano'], 2);
    expect(p.events, hasLength(2));
    expect(p.from, DateTime.fromMillisecondsSinceEpoch(1000000));
  });
}
