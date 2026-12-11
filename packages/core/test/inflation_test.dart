import 'package:test/test.dart';
import 'package:tupucash_core/tupucash_core.dart';

/// Una respuesta como la del INE (tabla 24077): de más nueva a más vieja, con otras series alrededor.
List<Object?> ine(Map<String, double> byMonth) => [
      {
        'COD': 'X1',
        'Nombre': 'Nacional. Índice general. Variación anual. ',
        'Data': [
          {'Anyo': 2026, 'FK_Periodo': 1, 'Valor': 3.0},
        ],
      },
      {
        'COD': 'IPC290751',
        'Nombre': 'Nacional. Índice general. Índice. ',
        'Data': [
          for (final e in byMonth.entries.toList().reversed)
            {'Anyo': int.parse(e.key.substring(0, 4)), 'FK_Periodo': int.parse(e.key.substring(5)), 'Valor': e.value},
        ],
      },
    ];

void main() {
  // 25 meses: índice 100 en enero de 2024, y sube un 0,2 % cada mes.
  final months = <String, double>{};
  var v = 100.0;
  for (var i = 0; i < 25; i++) {
    months[InflationSeries.ym(DateTime(2024, 1 + i, 1))] = v;
    v *= 1.002;
  }
  final at = DateTime(2026, 2, 20);

  test('lee la serie del índice del INE (no la de variación) y la ordena', () {
    final s = InflationSeries.parseIne(ine(months), fetchedAt: at, source: 'server')!;
    expect(s.points.length, 25);
    expect(s.first, '2024-01');
    expect(s.latest, '2026-01');
    expect(s.index('2024-01'), 100);
    expect(s.source, 'server');
  });

  test('variación anual y media anualizada', () {
    final s = InflationSeries.parseIne(ine(months), fetchedAt: at, source: 'device')!;
    final yearly = (1.002 * 1.002 * 1.002 * 1.002 * 1.002 * 1.002 * 1.002 * 1.002 * 1.002 * 1.002 * 1.002 * 1.002 - 1) * 100;
    expect(s.annualRate('2025-06'), closeTo(yearly, 1e-9));
    expect(s.annualRate('2024-06'), isNull); // no hay un año antes
    expect(s.averageAnnual(12), closeTo(yearly, 1e-9));
    expect(s.averageAnnual(60), isNull);
    expect(s.lastAnnualRates(12).length, 12);
    expect(futureInflationPct(s, FutureInflation.last60, fallback: 2.5), 2.5);
    expect(futureInflationPct(s, FutureInflation.fixed, fixedPct: 1.5), 1.5);
  });

  test('índice de un mes futuro con la estimación, y de un hueco con el mes anterior', () {
    final s = InflationSeries([('2025-01', 100), ('2025-03', 102)]);
    expect(s.indexAt('2024-12', 2), isNull);
    expect(s.indexAt('2025-02', 2), 100);
    expect(s.indexAt('2026-03', 2), closeTo(102 * 1.02, 1e-9));
  });

  test('cuándo toca pedir datos nuevos', () {
    final s = InflationSeries([for (final e in months.entries) (e.key, e.value)], fetchedAt: DateTime(2026, 3, 10));
    // El 25 de marzo ya debería estar febrero y solo hay enero.
    expect(s.due(DateTime(2026, 3, 25)), isTrue);
    // El 10 de marzo basta con enero.
    expect(s.due(DateTime(2026, 3, 10, 23)), isFalse);
    // Recién pedido: nunca dos veces el mismo día.
    final fresh = InflationSeries(s.points, fetchedAt: DateTime(2026, 3, 25, 8));
    expect(fresh.due(DateTime(2026, 3, 25, 20)), isFalse);
    // Más de un mes sin pedir: sí.
    expect(s.due(DateTime(2026, 4, 11)), isTrue);
    // La que viene con la app (sin fecha): sí.
    expect(InflationSeries(s.points).due(DateTime(2026, 3, 1)), isTrue);
  });

  test('guardar y leer; lo que no cuadra se rechaza', () {
    final s = InflationSeries([('2025-01', 100.5), ('2025-02', 101)], fetchedAt: at, source: 'server');
    final back = InflationSeries.fromJson(s.toJson())!;
    expect(back.points, s.points);
    expect(back.fetchedAt, at);
    expect(back.source, 'server');
    expect(InflationSeries.fromJson({'points': [['2025-13', 1]]}), isNull);
    expect(InflationSeries.fromJson({'points': [['2025-01', -1]]}), isNull);
    expect(InflationSeries.fromJson({'points': [['2025-01', double.nan]]}), isNull);
    expect(InflationSeries.fromJson('x'), isNull);
    expect(InflationSeries.parseIne({'a': 1}, fetchedAt: at, source: 'device'), isNull);
    expect(InflationSeries.parseIne([{'Nombre': 'Índice general. Índice', 'Data': []}], fetchedAt: at, source: 'device'), isNull);
  });
}
