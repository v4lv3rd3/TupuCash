import 'package:flutter_test/flutter_test.dart';
import 'package:tupucash/l10n/strings.dart';

void main() {
  test('fechas de los días: con el mes en la ficha de la cuenta (y el año si no es el actual)', () {
    final today = DateTime(2026, 12, 9);
    final es = S('es'), en = S('en');
    expect(es.dayLabel(DateTime(2026, 11, 17), today), 'Martes 17');
    expect(es.dayLabel(DateTime(2026, 11, 17), today, withMonth: true), 'Martes 17 de noviembre');
    expect(es.dayLabel(DateTime(2026, 12, 9), today, withMonth: true), 'Hoy · miércoles 9 de diciembre');
    expect(es.dayLabel(DateTime(2026, 12, 8), today, withMonth: true), 'Ayer · martes 8 de diciembre');
    expect(es.dayLabel(DateTime(2025, 12, 17), today, withMonth: true), 'Miércoles 17 de diciembre de 2025');
    expect(en.dayLabel(DateTime(2026, 11, 17), today, withMonth: true), 'Tuesday, November 17');
    expect(en.dayLabel(DateTime(2026, 12, 9), today, withMonth: true), 'Today · Wednesday, December 9');
  });
}
