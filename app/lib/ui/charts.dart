import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/money.dart';
import 'theme.dart';

/// Donut con segmentos tocables y un widget en el centro.
class DonutChart extends StatelessWidget {
  final List<(double value, Color color)> segments;
  final Widget? center;
  final ValueChanged<int>? onTap;
  final double size;
  final String semanticLabel;
  const DonutChart({super.key, required this.segments, this.center, this.onTap, this.size = 220, required this.semanticLabel});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: semanticLabel,
      child: SizedBox(
        width: size,
        height: size,
        child: GestureDetector(
          onTapUp: onTap == null
              ? null
              : (d) {
                  final c = Offset(size / 2, size / 2);
                  final v = d.localPosition - c;
                  if (v.distance < size * 0.28) return;
                  var ang = math.atan2(v.dy, v.dx) + math.pi / 2;
                  if (ang < 0) ang += 2 * math.pi;
                  final total = segments.fold(0.0, (a, s) => a + s.$1);
                  var acc = 0.0;
                  for (var i = 0; i < segments.length; i++) {
                    acc += segments[i].$1 / total * 2 * math.pi;
                    if (ang <= acc) return onTap!(i);
                  }
                },
          child: Stack(alignment: Alignment.center, children: [
            CustomPaint(size: Size.square(size), painter: _DonutPainter(segments)),
            ?center,
          ]),
        ),
      ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  final List<(double, Color)> segments;
  _DonutPainter(this.segments);

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * 0.15;
    final rect = Rect.fromCircle(center: size.center(Offset.zero), radius: size.width / 2 - stroke / 2);
    final total = segments.fold(0.0, (a, s) => a + s.$1);
    final bg = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = T.surf2;
    canvas.drawArc(rect, 0, 2 * math.pi, false, bg);
    if (total <= 0) return;
    var start = -math.pi / 2;
    final gap = segments.length > 1 ? 0.025 : 0.0;
    for (final (v, c) in segments) {
      final sweep = v / total * 2 * math.pi;
      if (sweep > gap) {
        canvas.drawArc(rect, start + gap / 2, sweep - gap, false, Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..color = c);
      }
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter old) => old.segments != segments;
}

/// Una serie para [LineChart].
class Series {
  final Color color;
  final List<double> values;
  final String label;
  const Series(this.label, this.color, this.values);
}

/// Líneas (o área si hay una sola serie y [area]) con rejilla y etiquetas del eje Y.
class LineChart extends StatelessWidget {
  final List<Series> series;
  final String startLabel;
  final String endLabel;
  final bool area;
  final double height;
  final String Function(double) yLabel;
  /// Índice desde el que los puntos son previsión (se dibujan atenuados).
  final int? forecastFrom;
  const LineChart({
    super.key,
    required this.series,
    required this.startLabel,
    required this.endLabel,
    required this.yLabel,
    this.area = false,
    this.height = 260,
    this.forecastFrom,
  });

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(height: height, child: CustomPaint(painter: _LinePainter(series, area, yLabel, forecastFrom))),
        const SizedBox(height: 6),
        Row(children: [
          Text(startLabel, style: T.tx(12, FontWeight.w600, T.textDim)),
          const Spacer(),
          Text(endLabel, style: T.tx(12, FontWeight.w600, T.textDim)),
        ]),
      ]);
}

class _LinePainter extends CustomPainter {
  final List<Series> series;
  final bool area;
  final String Function(double) yLabel;
  final int? forecastFrom;
  _LinePainter(this.series, this.area, this.yLabel, this.forecastFrom);

  @override
  void paint(Canvas canvas, Size size) {
    final all = [for (final s in series) ...s.values];
    if (all.isEmpty) return;
    var lo = all.reduce(math.min), hi = all.reduce(math.max);
    if (area) lo = math.min(0, lo);
    // Rango mínimo de 4 unidades: con todo a 0 (o casi plano) las marcas salían repetidas («1, 1, 1, 0, 0»).
    if (hi - lo < 4) hi = lo + 4;
    // Escala «bonita»
    final rawStep = (hi - lo) / 4;
    final mag = math.pow(10, (math.log(rawStep) / math.ln10).floor()).toDouble();
    final step = [1, 2, 2.5, 5, 10].map((m) => m * mag).firstWhere((v) => v >= rawStep);
    lo = (lo / step).floor() * step;
    hi = (hi / step).ceil() * step;
    const left = 52.0;
    final w = size.width - left, h = size.height - 8;
    double y(double v) => 4 + h - (v - lo) / (hi - lo) * h;
    final grid = Paint()
      ..color = T.surf3
      ..strokeWidth = 1;
    for (var v = lo; v <= hi + step / 2; v += step) {
      canvas.drawLine(Offset(left, y(v)), Offset(size.width, y(v)), grid);
      final tp = TextPainter(text: TextSpan(text: yLabel(v), style: T.tx(11, FontWeight.w700, T.textDim)), textDirection: TextDirection.ltr)
        ..layout(maxWidth: left - 6);
      tp.paint(canvas, Offset(left - 6 - tp.width, y(v) - tp.height / 2));
    }
    for (final s in series) {
      if (s.values.isEmpty) continue;
      final n = s.values.length;
      double x(int i) => left + (n == 1 ? w / 2 : i / (n - 1) * w);
      final path = Path()..moveTo(x(0), y(s.values[0]));
      for (var i = 1; i < n; i++) {
        path.lineTo(x(i), y(s.values[i]));
      }
      if (area) {
        final fill = Path.from(path)
          ..lineTo(x(n - 1), y(math.max(lo, 0)))
          ..lineTo(x(0), y(math.max(lo, 0)))
          ..close();
        canvas.drawPath(fill, Paint()..color = s.color.withValues(alpha: 0.18));
      }
      final linePaint = Paint()
        ..color = s.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round;
      if (forecastFrom != null && forecastFrom! < n - 1) {
        final past = Path()..moveTo(x(0), y(s.values[0]));
        for (var i = 1; i <= forecastFrom!; i++) {
          past.lineTo(x(i), y(s.values[i]));
        }
        final fut = Path()..moveTo(x(forecastFrom!), y(s.values[forecastFrom!]));
        for (var i = forecastFrom! + 1; i < n; i++) {
          fut.lineTo(x(i), y(s.values[i]));
        }
        canvas.drawPath(past, linePaint);
        canvas.drawPath(fut, linePaint..color = s.color.withValues(alpha: 0.45));
      } else {
        canvas.drawPath(path, linePaint);
      }
    }
  }

  @override
  bool shouldRepaint(_LinePainter old) => true;
}

/// Una barra por periodo con el balance (ingresos − gastos): hacia arriba si es positivo y hacia abajo si es
/// negativo, desde la línea del cero. El periodo elegido, resaltado y con su importe.
class BalanceBars extends StatelessWidget {
  final List<(String label, double value)> items;
  final int? selected;
  final ValueChanged<int>? onTap;
  final double height;
  final String Function(double)? valueLabel;
  final Color? upColor; // color de las barras positivas (por defecto, verde de ingreso)
  const BalanceBars({super.key, required this.items, this.selected, this.onTap, this.height = 170, this.valueLabel, this.upColor});

  @override
  Widget build(BuildContext context) {
    final maxPos = items.fold(0.0, (m, i) => math.max(m, i.$2));
    final maxNeg = items.fold(0.0, (m, i) => math.max(m, -i.$2));
    final total = maxPos + maxNeg;
    // Reparto del alto entre la parte de arriba y la de abajo, con sitio para la etiqueta del importe.
    final posH = total == 0 ? height : height * maxPos / total;
    final negH = height - posH;
    double h(double v) => total == 0 ? 0 : v.abs() / total * height;
    const labelH = 16.0;
    // Sitio para el nombre de cada barra (mes, día…): crece con el tamaño de letra del sistema.
    final scaler = MediaQuery.textScalerOf(context);
    final nameH = math.max(22.0, 7 + scaler.scale(11) * 1.5);
    return LayoutBuilder(builder: (context, c) {
      // Todos los nombres con el mismo tamaño. Si no caben (muchas barras), se enseña uno de cada [step] y siempre el de
      // la barra elegida.
      final slot = items.isEmpty ? c.maxWidth : c.maxWidth / items.length;
      double widthOf(String t) => (TextPainter(
            text: TextSpan(text: t, style: T.tx(11, FontWeight.w800, T.text)),
            textDirection: TextDirection.ltr,
            textScaler: scaler,
          )..layout())
          .width;
      final widest = items.fold(0.0, (m, i) => math.max(m, widthOf(i.$1)));
      final step = widest + 4 <= slot ? 1 : ((widest + 6) / slot).ceil();
      // Alineados con el primer nombre que lleva año («ene 25»), para que se vea de qué año es cada tramo; si no, con
      // el último.
      final withYear = items.indexWhere((x) => x.$1.contains(' '));
      final anchor = withYear >= 0 ? withYear : items.length - 1;
      bool showName(int i) =>
          i == selected || (step == 1 || ((i - anchor) % step == 0 && (selected == null || (i - selected!).abs() >= step)));
      return SizedBox(
      height: height + labelH * 2 + nameH,
      child: Stack(children: [
        // Línea del cero.
        Positioned(left: 0, right: 0, top: labelH + posH, child: Container(height: 1, color: T.surf3)),
        Row(children: [
          for (var i = 0; i < items.length; i++)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onTap == null ? null : () => onTap!(i),
                child: Column(children: [
                  SizedBox(
                    height: labelH + posH,
                    child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                      if (i == selected && items[i].$2 >= 0 && valueLabel != null) _label(valueLabel!(items[i].$2), items[i].$2),
                      if (items[i].$2 > 0) _bar(h(items[i].$2), i, up: true),
                    ]),
                  ),
                  SizedBox(
                    height: labelH + negH,
                    child: Column(mainAxisAlignment: MainAxisAlignment.start, children: [
                      if (items[i].$2 < 0) _bar(h(items[i].$2), i, up: false),
                      if (i == selected && items[i].$2 < 0 && valueLabel != null) _label(valueLabel!(items[i].$2), items[i].$2),
                    ]),
                  ),
                  const SizedBox(height: 6),
                  // Sin encoger cada nombre por su cuenta: o se ve entero (aunque sobresalga un poco de su barra) o no se ve.
                  SizedBox(
                    height: nameH - 6,
                    child: showName(i)
                        ? OverflowBox(
                            maxWidth: widest + 8,
                            child: Text(items[i].$1,
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.visible,
                                style: T.tx(11, i == selected ? FontWeight.w800 : FontWeight.w600, i == selected ? T.text : T.textDim)),
                          )
                        : null,
                  ),
                ]),
              ),
            ),
        ]),
      ]),
    );
    });
  }

  Widget _label(String t, double v) => SizedBox(
        height: 16,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(t, maxLines: 1, style: T.tx(10, FontWeight.w800, v >= 0 ? (upColor ?? T.income) : T.expense)),
        ),
      );

  Widget _bar(double h, int i, {required bool up}) {
    final c = up ? (upColor ?? T.income) : T.expense;
    return Container(
      width: 16,
      height: math.max(h, 2),
      decoration: BoxDecoration(
        color: selected == null || selected == i ? c : c.withValues(alpha: 0.35),
        borderRadius: up
            ? const BorderRadius.vertical(top: Radius.circular(5), bottom: Radius.circular(1))
            : const BorderRadius.vertical(bottom: Radius.circular(5), top: Radius.circular(1)),
      ),
    );
  }
}

/// Barras apiladas (de abajo arriba, una parte por color) con una marca opcional por barra (una línea fina: «sin
/// aportar», «para no perder poder de compra»…). Se elige una barra tocándola. Los nombres siguen la misma regla que
/// [BalanceBars]: todos del mismo tamaño y, si no caben, uno de cada pocos.
class StackedBars extends StatelessWidget {
  final List<(String label, List<double> parts, double? marker)> items;
  final List<Color> colors;
  final Color markerColor;
  final int? selected;
  final ValueChanged<int>? onTap;
  final double height;
  final String Function(double)? valueLabel;
  const StackedBars(
      {super.key, required this.items, required this.colors, required this.markerColor, this.selected, this.onTap, this.height = 170, this.valueLabel});

  @override
  Widget build(BuildContext context) {
    double top(int i) => math.max(items[i].$2.fold(0.0, (a, b) => a + math.max(0.0, b)), items[i].$3 ?? 0);
    final max = items.isEmpty ? 0.0 : List.generate(items.length, top).reduce(math.max);
    double h(double v) => max <= 0 ? 0 : math.max(0.0, v) / max * height;
    const labelH = 16.0;
    final scaler = MediaQuery.textScalerOf(context);
    final nameH = math.max(22.0, 7 + scaler.scale(11) * 1.5);
    return LayoutBuilder(builder: (context, c) {
      final slot = items.isEmpty ? c.maxWidth : c.maxWidth / items.length;
      double widthOf(String t) => (TextPainter(
            text: TextSpan(text: t, style: T.tx(11, FontWeight.w800, T.text)),
            textDirection: TextDirection.ltr,
            textScaler: scaler,
          )..layout())
          .width;
      final widest = items.fold(0.0, (m, i) => math.max(m, widthOf(i.$1)));
      final step = widest + 4 <= slot ? 1 : ((widest + 6) / slot).ceil();
      final withYear = items.indexWhere((x) => x.$1.contains(' '));
      final anchor = withYear >= 0 ? withYear : items.length - 1;
      bool showName(int i) =>
          i == selected || (step == 1 || ((i - anchor) % step == 0 && (selected == null || (i - selected!).abs() >= step)));
      final barW = math.min(22.0, math.max(6.0, slot - 6));
      return SizedBox(
        height: height + labelH + nameH,
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (var i = 0; i < items.length; i++)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onTap == null ? null : () => onTap!(i),
                child: Opacity(
                  opacity: selected == null || selected == i ? 1 : 0.45,
                  child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                    SizedBox(
                      height: labelH,
                      child: i == selected && valueLabel != null
                          ? FittedBox(fit: BoxFit.scaleDown, child: Text(valueLabel!(top(i)), maxLines: 1, style: T.tx(10, FontWeight.w800, T.text)))
                          : null,
                    ),
                    SizedBox(
                      height: height,
                      width: barW + 6,
                      child: Stack(alignment: Alignment.bottomCenter, children: [
                        Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                          for (var k = items[i].$2.length - 1; k >= 0; k--)
                            if (h(items[i].$2[k]) > 0)
                              Container(
                                width: barW,
                                height: h(items[i].$2[k]),
                                decoration: BoxDecoration(
                                  color: colors[k % colors.length],
                                  borderRadius: k == items[i].$2.length - 1
                                      ? const BorderRadius.vertical(top: Radius.circular(4))
                                      : BorderRadius.zero,
                                ),
                              ),
                        ]),
                        if (items[i].$3 != null)
                          Positioned(bottom: math.max(0.0, h(items[i].$3!) - 1), left: 0, right: 0, child: Container(height: 2, color: markerColor)),
                      ]),
                    ),
                    SizedBox(
                      height: nameH,
                      child: showName(i)
                          ? Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: OverflowBox(
                                maxWidth: widest + 8,
                                child: Text(items[i].$1,
                                    maxLines: 1,
                                    softWrap: false,
                                    overflow: TextOverflow.visible,
                                    style: T.tx(11, i == selected ? FontWeight.w800 : FontWeight.w600, i == selected ? T.text : T.textDim)),
                              ),
                            )
                          : null,
                    ),
                  ]),
                ),
              ),
            ),
        ]),
      );
    });
  }
}

/// Etiqueta corta del eje Y con la coma decimal del idioma: 950 · 1,5k · 12k · 1,2M (sin «,0» de sobra).
String axisLabel(double v, String locale) {
  if (Money.hidden) return '•';
  String n(double x, int d) {
    var t = x.toStringAsFixed(d);
    if (d > 0) t = t.replaceFirst(RegExp(r'\.?0+$'), '');
    return locale == 'en' ? t : t.replaceAll('.', ',');
  }

  final a = v.abs();
  if (a >= 1e6) return '${n(v / 1e6, 1)}M';
  if (a >= 1000) return '${n(v / 1000, a >= 10000 ? 0 : 1)}k';
  return n(v, a < 10 && v != v.roundToDouble() ? 1 : 0);
}
