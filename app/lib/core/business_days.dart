/// Días hábiles (para cuándo sale el dinero, cuándo llega al bróker y cuándo se invierte): de lunes a viernes que no
/// sean festivo.
///
/// Festivos calculados cada año: los nacionales de España y, con [region] `madrid`, los de la Comunidad de Madrid
/// (Jueves Santo, 2 de mayo y, como suele decidir cada año, el lunes siguiente a un festivo nacional que cae en
/// domingo). Como los calendarios cambian por decreto, se pueden añadir días ([extra]) y quitar los calculados
/// ([removed]) a mano.
class BusinessCalendar {
  /// `es` (solo nacionales) | `madrid` (nacionales y de la Comunidad de Madrid).
  final String region;
  final Set<String> extra;
  final Set<String> removed;
  const BusinessCalendar({this.region = 'madrid', this.extra = const {}, this.removed = const {}});

  /// Ajustes (sincronizados entre dispositivos).
  static const regionPref = 'bizRegion', extraPref = 'bizExtra', removedPref = 'bizRemoved';

  factory BusinessCalendar.fromPrefs(Map<String, String> p) => BusinessCalendar(
        region: p[regionPref] == 'es' ? 'es' : 'madrid',
        extra: _set(p[extraPref]),
        removed: _set(p[removedPref]),
      );

  static Set<String> _set(String? v) => {for (final x in (v ?? '').split(',')) if (x.trim().length == 10) x.trim()};
  static String joinDates(Iterable<String> v) => (v.toList()..sort()).join(',');

  static String _k(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// Domingo de Pascua (algoritmo anónimo gregoriano).
  static DateTime easter(int y) {
    final a = y % 19, b = y ~/ 100, c = y % 100, d = b ~/ 4, e = b % 4;
    final f = (b + 8) ~/ 25, g = (b - f + 1) ~/ 3, h = (19 * a + b - d - g + 15) % 30;
    final i = c ~/ 4, k = c % 4, l = (32 + 2 * e + 2 * i - h - k) % 7;
    final m = (a + 11 * h + 22 * l) ~/ 451;
    final month = (h + l - 7 * m + 114) ~/ 31, day = (h + l - 7 * m + 114) % 31 + 1;
    return DateTime(y, month, day);
  }

  /// Festivos calculados de [year] (fecha → nombre), sin lo añadido ni quitado a mano.
  Map<String, String> computed(int year) {
    final e = easter(year);
    final national = <DateTime, String>{
      DateTime(year, 1, 1): 'Año Nuevo',
      DateTime(year, 1, 6): 'Epifanía del Señor',
      e.subtract(const Duration(days: 2)): 'Viernes Santo',
      DateTime(year, 5, 1): 'Fiesta del Trabajo',
      DateTime(year, 8, 15): 'Asunción de la Virgen',
      DateTime(year, 10, 12): 'Fiesta Nacional de España',
      DateTime(year, 11, 1): 'Todos los Santos',
      DateTime(year, 12, 6): 'Día de la Constitución',
      DateTime(year, 12, 8): 'Inmaculada Concepción',
      DateTime(year, 12, 25): 'Natividad del Señor',
    };
    final out = {for (final x in national.entries) _k(x.key): x.value};
    if (region == 'madrid') {
      out[_k(e.subtract(const Duration(days: 3)))] = 'Jueves Santo (Madrid)';
      out[_k(DateTime(year, 5, 2))] = 'Fiesta de la Comunidad de Madrid';
      for (final x in national.entries) {
        if (x.key.weekday == DateTime.sunday) out[_k(x.key.add(const Duration(days: 1)))] = '${x.value}, trasladado (Madrid)';
      }
    }
    return out;
  }

  /// Festivos de [year] con lo añadido y quitado a mano (fecha → nombre; los añadidos sin nombre).
  Map<String, String> holidays(int year) {
    final out = {...computed(year)}..removeWhere((k, _) => removed.contains(k));
    for (final x in extra) {
      if (x.startsWith('$year-')) out.putIfAbsent(x, () => '');
    }
    return out;
  }

  bool isHoliday(DateTime d) {
    final k = _k(d);
    if (extra.contains(k)) return true;
    if (removed.contains(k)) return false;
    return computed(d.year).containsKey(k);
  }

  bool isBusinessDay(DateTime d) => d.weekday <= DateTime.friday && !isHoliday(d);

  /// [d] si es hábil; si no, el siguiente día hábil.
  DateTime nextBusinessDay(DateTime d) {
    var x = DateTime(d.year, d.month, d.day);
    for (var i = 0; i < 60 && !isBusinessDay(x); i++) {
      x = DateTime(x.year, x.month, x.day + 1);
    }
    return x;
  }

  /// [n] días hábiles después de [d] (sin contar [d]).
  DateTime addBusinessDays(DateTime d, int n) {
    var x = DateTime(d.year, d.month, d.day);
    for (var left = n; left > 0;) {
      x = DateTime(x.year, x.month, x.day + 1);
      if (isBusinessDay(x)) left--;
    }
    return x;
  }

  /// Fecha de un programado que, si cae en festivo o fin de semana, pasa al siguiente día hábil.
  String adjust(String dateKey) {
    final p = dateKey.split('-').map(int.parse).toList();
    return _k(nextBusinessDay(DateTime(p[0], p[1], p[2])));
  }
}
