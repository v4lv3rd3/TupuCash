import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:tupucash/core/remuneration_sim.dart';

void main() {
  // Las tres cuentas del ejemplo: X al 4,5 %, Y al 11 % con límite de 3.000 € (promoción) y Z al 2 %; retención 19 %.
  const x = SimAccount(id: 'x', name: 'X', balance: 6000, ratePct: 4.5, withholdingPct: 19);
  const y = SimAccount(id: 'y', name: 'Y', balance: 1500, ratePct: 11, cap: 3000, withholdingPct: 19);
  const z = SimAccount(id: 'z', name: 'Z', balance: 9000, ratePct: 2, withholdingPct: 19);
  final start = DateTime(2027, 1, 1);

  test('tasa de un mes: TAE compuesta, sin compuesto y por periodo', () {
    // 4,5 % TAE pagando cada mes: (1,045)^(1/12) − 1.
    expect(x.monthlyRate(1), closeTo(math.pow(1.045, 1 / 12) - 1, 1e-12));
    // Pagando cada trimestre con la misma TAE, al año da lo mismo.
    const q = SimAccount(id: 'q', name: 'Q', balance: 0, ratePct: 4.5, frequency: 'quarterly');
    expect(math.pow(1 + q.monthlyRate(1), 12) - 1, closeTo(0.045, 1e-12));
    // Sin compuesto: nominal repartido (4,5 % / 12), como el abono real.
    const s = SimAccount(id: 's', name: 'S', balance: 0, ratePct: 4.5, compound: false);
    expect(s.monthlyRate(1), closeTo(0.045 / 12, 1e-12));
    // Tasa del periodo (1 % al trimestre) → al mes: (1,01)^(4/12) − 1.
    const p = SimAccount(id: 'p', name: 'P', balance: 0, ratePct: 1, ratePerPeriod: true, frequency: 'quarterly');
    expect(p.monthlyRate(1), closeTo(math.pow(1.01, 4 / 12) - 1, 1e-12));
  });

  test('un año sin tocar nada: 1.000 € al 12 % TAE dan 120 € brutos', () {
    const a = SimAccount(id: 'a', name: 'A', balance: 1000, ratePct: 12);
    final r = simulate([a], const [], start: start, months: 12);
    expect(r.months.last.total, closeTo(1120, 1e-6));
    expect(r.months.fold(0.0, (s, m) => s + m.netTotal), closeTo(120, 1e-6));
  });

  test('la retención se descuenta y el límite remunerado se respeta', () {
    final r = simulate([y], const [], start: start, months: 1);
    final rate = math.pow(1.11, 1 / 12) - 1;
    expect(r.months.first.gross['y'], closeTo(1500 * rate, 1e-9));
    expect(r.months.first.net['y'], closeTo(1500 * rate * 0.81, 1e-9));
    // Con 5.000 € solo rinden los 3.000 del límite.
    final big = simulate([y.copyWith(balance: 5000)], const [], start: start, months: 1);
    expect(big.months.first.gross['y'], closeTo(3000 * rate, 1e-9));
  });

  test('trimestral: el interés se ingresa en enero, abril, julio y octubre', () {
    const q = SimAccount(id: 'q', name: 'Q', balance: 1000, ratePct: 4, frequency: 'quarterly');
    final r = simulate([q], const [], start: DateTime(2027, 2, 1), months: 3); // feb, mar, abr
    expect(r.months[0].balance['q'], 1000);
    expect(r.months[1].balance['q'], 1000);
    expect(r.months[2].balance['q'], greaterThan(1000)); // abril
  });

  test('aportaciones de fuera, traspasos entre cuentas y retiradas', () {
    final events = [
      ...const SimFlow(amount: 100, toId: 'x').events(3), // 100 €/mes de la nómina a X
      ...const SimFlow(amount: 500, everyMonths: 0, startMonth: 2, fromId: 'z', toId: 'y').events(3), // una vez, Z → Y
      ...const SimFlow(amount: 50, everyMonths: 1, startMonth: 3, fromId: 'x').events(3), // retirada
    ];
    final r = simulate([x, y, z], events, start: start, months: 3);
    expect(r.months.map((m) => m.contributed), [100, 100, 50]);
    // Lo de Z a Y no cambia el total (solo los intereses y lo de fuera).
    final m2 = r.months[1];
    expect(m2.balance['z'], closeTo(9000 - 500 + r.months[0].net['z']! + m2.net['z']!, 1e-6));
    expect(m2.balance['y'], greaterThan(1500 + 499));
  });

  test('si la cuenta de origen no tiene bastante, se mueve lo que hay y se avisa', () {
    const poor = SimAccount(id: 'p', name: 'P', balance: 30, ratePct: 0);
    final r = simulate([poor, x], const [SimEvent(month: 1, amount: 100, fromId: 'p', toId: 'x')], start: start, months: 1);
    expect(r.months.first.balance['p'], 0);
    expect(r.shortfalls[1], 'p');
  });

  test('de una cuenta que no está en la simulación cuenta como dinero de fuera', () {
    final r = simulate([x], const [SimEvent(month: 1, amount: 200, fromId: 'fuera-de-la-sim', toId: 'x')], start: start, months: 1);
    expect(r.months.first.contributed, 200);
  });

  test('aviso del límite y cambio de tasa de una promoción', () {
    final promo = y.copyWith(changeMonth: () => 7, changeRatePct: () => 2);
    expect(promo.ratePctAt(6), 11);
    expect(promo.ratePctAt(7), 2);
    final r = simulate([promo], const SimFlow(amount: 200, toId: 'y').events(12), start: start, months: 12);
    expect(r.capReached['y'], 8); // 1.500 + 8 × 200 > 3.000 en el mes 8 (con los intereses, no antes)
  });

  test('objetivo: 200 € netos al mes llenan primero la Y hasta su límite y luego la X', () {
    final a = allocateForTarget([x, y, z], 200);
    expect(a.reachable, isTrue);
    expect(a.amounts['y'], 3000);
    expect(a.amounts['z'], 0);
    expect(a.net, closeTo(200, 1e-6));
    // 200 netos con un 19 % de retención son 246,91 brutos.
    expect(a.gross, closeTo(200 / 0.81, 1e-6));
    expect(a.amounts['x'], closeTo((200 - 3000 * y.netMonthly(1)) / x.netMonthly(1), 1e-6));
  });

  test('objetivo bruto y objetivo imposible por los límites', () {
    final g = allocateForTarget([x, y], 100, net: false);
    expect(g.gross, closeTo(100, 1e-6));
    final capped = allocateForTarget([y], 200);
    expect(capped.reachable, isFalse);
    expect(capped.amounts['y'], 3000);
    expect(capped.net, closeTo(3000 * y.netMonthly(1), 1e-9));
  });

  test('movimientos sugeridos: de la que menos paga a las que más', () {
    final r = suggestMoves([x, y, z]);
    // Z (2 %) se vacía: 1.500 a Y (hasta su límite) y el resto a X.
    final toY = r.moves.where((m) => m.fromId == 'z' && m.toId == 'y').single.amount;
    final toX = r.moves.where((m) => m.fromId == 'z' && m.toId == 'x').single.amount;
    expect(toY, closeTo(1500, 1e-6));
    expect(toX, closeTo(7500, 1e-6));
    final gain = 1500 * (y.netMonthly(1) - z.netMonthly(1)) + 7500 * (x.netMonthly(1) - z.netMonthly(1));
    expect(r.gainMonthly, closeTo(gain, 1e-6));
    // Ya bien repartido: nada que mover.
    expect(suggestMoves([x]).moves, isEmpty);
  });

  test('meses hasta el objetivo ahorrando cada mes', () {
    expect(monthsToTarget([x, y, z], 1, 0), 0);
    final m = monthsToTarget([x, y, z], 200, 300)!;
    expect(m, greaterThan(60));
    expect(m, lessThan(240));
    expect(monthsToTarget([y], 200, 300), isNull); // los límites no dan
  });

  test('dinero de hoy y rentabilidad real', () {
    expect(inTodayMoney(1024, 12, 2.4), closeTo(1000, 1e-9));
    // Z: 2 % con un 19 % de retención (≈1,62 % neto) frente a un 2,4 % de inflación: pierde.
    expect(realReturnPct(z, 2.4), lessThan(0));
    expect(realReturnPct(y, 2.4), greaterThan(6));
  });

  test('lo que no cabe en ningún límite no se mueve: sin ganancia, ningún movimiento sugerido', () {
    const a = SimAccount(id: 'a', name: 'A', balance: 15000, ratePct: 3, cap: 10000);
    const b = SimAccount(id: 'b', name: 'B', balance: 15000, ratePct: 2, cap: 10000);
    final r = suggestMoves([a, b]);
    expect(r.moves, isEmpty);
    expect(r.gainMonthly, 0);
    // Con hueco en A sí: lo que cabe hasta su límite, y nada más.
    const a2 = SimAccount(id: 'a', name: 'A', balance: 4000, ratePct: 3, cap: 10000);
    final r2 = suggestMoves([a2, b]);
    expect(r2.moves.single.amount, closeTo(6000, 1e-6));
    expect(r2.moves.single.fromId, 'b');
  });
}
