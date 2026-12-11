import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../core/perf.dart';

/// Mide lo que tarda una pantalla en salir (construirla, colocarla y dibujarla, hasta su primer fotograma) cuando se
/// está midiendo el rendimiento. Sin medir, no hace nada.
class PerfScope extends StatefulWidget {
  final String name;
  final Widget child;
  const PerfScope({super.key, required this.name, required this.child});

  @override
  State<PerfScope> createState() => _PerfScopeState();
}

class _PerfScopeState extends State<PerfScope> {
  @override
  void initState() {
    super.initState();
    perfScreen(widget.name);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Desde ahora hasta que termine el próximo fotograma: lo que tarda en salir la pantalla [name].
void perfScreen(String name) {
  if (!Perf.active) return;
  final sw = Stopwatch()..start();
  SchedulerBinding.instance.addPostFrameCallback((_) {
    final ms = sw.elapsedMicroseconds / 1000;
    Perf.time('pantalla:$name', ms);
    if (ms >= Perf.slowScreenMs) Perf.event('pantalla $name ${ms.round()} ms');
  });
}
