import 'package:flutter_test/flutter_test.dart';
import 'package:tupucash/core/business_days.dart';

void main() {
  const madrid = BusinessCalendar();
  const spain = BusinessCalendar(region: 'es');

  test('Pascua y festivos calculados', () {
    expect(BusinessCalendar.easter(2026), DateTime(2026, 4, 5));
    expect(BusinessCalendar.easter(2027), DateTime(2027, 3, 28));
    final h = madrid.computed(2026);
    expect(h.containsKey('2026-04-03'), isTrue, reason: 'Viernes Santo');
    expect(h.containsKey('2026-04-02'), isTrue, reason: 'Jueves Santo en Madrid');
    expect(h.containsKey('2026-05-02'), isTrue);
    expect(spain.computed(2026).containsKey('2026-04-02'), isFalse, reason: 'solo nacionales');
  });

  test('el caso de diciembre de 2026: el 6 es domingo, el 7 se traslada en Madrid, el 8 es festivo: se compra el 9', () {
    expect(madrid.adjust('2026-12-06'), '2026-12-09');
    expect(spain.adjust('2026-12-06'), '2026-12-07');
    // Un mes normal: el 6 es hábil.
    expect(madrid.adjust('2026-11-06'), '2026-11-06');
    // Fin de semana.
    expect(madrid.adjust('2026-11-28'), '2026-11-30');
  });

  test('días hábiles para que llegue el dinero', () {
    // Sale el viernes 27 de noviembre: 1 día hábil después es el lunes 30.
    expect(madrid.addBusinessDays(DateTime(2026, 11, 27), 1), DateTime(2026, 11, 30));
    expect(madrid.addBusinessDays(DateTime(2026, 12, 4), 1), DateTime(2026, 12, 9));
  });

  test('festivos añadidos y quitados a mano', () {
    final c = BusinessCalendar.fromPrefs({'bizExtra': '2026-11-09', 'bizRemoved': '2026-12-07'});
    expect(c.isBusinessDay(DateTime(2026, 11, 9)), isFalse);
    expect(c.isBusinessDay(DateTime(2026, 12, 7)), isTrue);
    expect(c.adjust('2026-12-06'), '2026-12-07');
    expect(c.holidays(2026).containsKey('2026-11-09'), isTrue);
    expect(c.holidays(2026).containsKey('2026-12-07'), isFalse);
  });
}
