import 'package:material_ui/material_ui.dart';

/// Tokens del diseño (SPEC §16): paleta oscura y clara. [light] la elige la app según el ajuste de tema (y, en
/// «Auto», según el móvil); al cambiarlo se repinta todo.
abstract final class T {
  static bool light = false;
  static Color _p(int dark, int lightColor) => Color(light ? lightColor : dark);

  static Color get bg => _p(0xFF0F1115, 0xFFF4F5F8);
  static Color get surf1 => _p(0xFF161A20, 0xFFFFFFFF);
  static Color get surf2 => _p(0xFF1C2129, 0xFFEDEFF3);
  static Color get surf3 => _p(0xFF252B35, 0xFFE0E4EA);
  static Color get outline => _p(0xFF2E3541, 0xFFD0D6DE);
  static Color get text => _p(0xFFECEEF2, 0xFF14171C);
  static Color get textDim => _p(0xFFA3AAB6, 0xFF5A6370);
  static Color get textFaint => _p(0xFF5E6672, 0xFF98A0AB);
  static Color get expense => _p(0xFFFF8A6B, 0xFFCC4B2B);
  static Color get income => _p(0xFF5BD6A0, 0xFF13895A);
  static Color get transfer => _p(0xFF7CB4FF, 0xFF2563C9);
  static Color get warning => _p(0xFFFFC56B, 0xFFA86A00);

  /// Texto sobre un botón del color de gasto (borrar).
  static Color get onExpense => _p(0xFF3D1206, 0xFFFFFFFF);

  static const font = 'PlusJakartaSans';

  /// Estilo de texto con la fuente variable (el peso se aplica por el eje `wght`).
  static TextStyle tx(double size, [FontWeight weight = FontWeight.w500, Color? color]) => TextStyle(
        fontFamily: font,
        fontSize: size,
        fontWeight: weight,
        fontVariations: [FontVariation('wght', weight.value.toDouble())],
        color: color,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  /// Colores de categoría (índices de `seed.dart`): distintos también en luminosidad.
  static const categoryColors = <Color>[
    Color(0xFFFF8A6B), // coral
    Color(0xFF7CB4FF), // azul
    Color(0xFFFFC56B), // ámbar
    Color(0xFF5BD6A0), // verde
    Color(0xFFB79CFF), // violeta
    Color(0xFFF27BB4), // rosa
    Color(0xFFA3AAB6), // gris
  ];

  static Color categoryColor(int i) {
    final c = categoryColors[i.clamp(0, categoryColors.length - 1)];
    if (!light) return c;
    final h = HSLColor.fromColor(c); // en claro, más oscuro para que se lea sobre blanco
    return h.withLightness((h.lightness * 0.72).clamp(0.0, 1.0)).toColor();
  }

  /// Color de cada hucha (índice guardado en `jars.color`) = acento de la app mientras se usa.
  /// El orden conserva los índices de antes de la 0.7.3 (0 verde, 1 azul, 2 ámbar…).
  static const jarAccentKeys = ['green', 'blue', 'amber', 'violet', 'pink', 'coral', 'white', 'system'];
  static String jarAccentKey(int i) => jarAccentKeys[i % jarAccentKeys.length];

}

/// Color de acento elegible por el usuario. Verde por defecto.
class Accent {
  final String key;
  final Color color; // acento
  final Color light; // sobre contenedores oscuros
  final Color ink; // texto/icono sobre el acento
  final Color container; // fondo tonal
  const Accent(this.key, this.color, this.light, this.ink, this.container);

  static const all = <Accent>[
    Accent('green', Color(0xFF5BD6A0), Color(0xFF9EF0C9), Color(0xFF04281B), Color(0xFF17392C)),
    Accent('blue', Color(0xFF7CB4FF), Color(0xFFC2DCFF), Color(0xFF0B1F3A), Color(0xFF1A2B44)),
    Accent('violet', Color(0xFFB79CFF), Color(0xFFDCCFFF), Color(0xFF21114A), Color(0xFF2A2245)),
    Accent('pink', Color(0xFFF27BB4), Color(0xFFFFC3DE), Color(0xFF3D0A24), Color(0xFF3A1D2C)),
    Accent('amber', Color(0xFFFFC56B), Color(0xFFFFE2B0), Color(0xFF2C2105), Color(0xFF3A2E14)),
    Accent('coral', Color(0xFFFF8A6B), Color(0xFFFFC7B6), Color(0xFF3D1206), Color(0xFF3D2119)),
    Accent('white', Color(0xFFECEEF2), Color(0xFFFFFFFF), Color(0xFF0F1115), Color(0xFF2E333C)),
    Accent('system', Color(0xFF8FD3C5), Color(0xFFC4EDE5), Color(0xFF06302A), Color(0xFF1C3531)),
  ];

  static Accent byKey(String? key) => all.firstWhere((a) => a.key == key, orElse: () => all.first);

  /// Versión para el tema claro: el acento más oscuro (contraste sobre blanco) y un contenedor claro.
  Accent forLight() {
    final h = HSLColor.fromColor(color);
    final strong = key == 'white' ? const Color(0xFF1E232B) : h.withLightness((h.lightness * 0.62).clamp(0.28, 0.42)).withSaturation((h.saturation * 0.9).clamp(0.0, 1.0)).toColor();
    final hs = HSLColor.fromColor(strong);
    return Accent(key, strong, hs.withLightness(0.24).toColor(), Colors.white, key == 'white' ? const Color(0xFFE2E5EA) : hs.withLightness(0.90).toColor());
  }

  /// «Sistema»: construye el acento a partir del color dinámico de Android (Material You).
  static Accent fromSeed(Color seed) {
    final s = ColorScheme.fromSeed(seedColor: seed, brightness: Brightness.dark);
    return Accent('system', s.primary, s.onPrimaryContainer, s.onPrimary, s.primaryContainer);
  }
}

class AccentTheme extends ThemeExtension<AccentTheme> {
  final Accent accent;
  const AccentTheme(this.accent);

  @override
  AccentTheme copyWith({Accent? accent}) => AccentTheme(accent ?? this.accent);

  @override
  AccentTheme lerp(AccentTheme? other, double t) => t < 0.5 ? this : (other ?? this);
}

extension AccentContext on BuildContext {
  Accent get accent => Theme.of(this).extension<AccentTheme>()!.accent;
}

ThemeData buildTheme(Accent accent) {
  final a = T.light ? accent.forLight() : accent;
  final scheme = ColorScheme(
    brightness: T.light ? Brightness.light : Brightness.dark,
    primary: a.color,
    onPrimary: a.ink,
    primaryContainer: a.container,
    onPrimaryContainer: a.light,
    // Lo «secundario» de Material (chips y segmentos seleccionados, botones tonales) también es el acento:
    // seleccionado = acento suave; sin seleccionar = sin color.
    secondary: a.color,
    onSecondary: a.ink,
    secondaryContainer: a.container,
    onSecondaryContainer: a.light,
    error: T.expense,
    onError: T.onExpense,
    surface: T.bg,
    onSurface: T.text,
    onSurfaceVariant: T.textDim,
    surfaceContainerLowest: T.bg,
    surfaceContainerLow: T.surf1,
    surfaceContainer: T.surf1,
    surfaceContainerHigh: T.surf2,
    surfaceContainerHighest: T.surf3,
    outline: T.outline,
    outlineVariant: T.surf3,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: T.bg,
    fontFamily: T.font,
    extensions: [AccentTheme(a)],
    splashFactory: InkSparkle.splashFactory,
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: T.surf2,
      showDragHandle: true,
      dragHandleColor: T.outline,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      // Sin tipo, informativo: blanco en los dos temas (ver `notice` en kit.dart).
      backgroundColor: const Color(0xFFFFFFFF),
      contentTextStyle: T.tx(14, FontWeight.w600, const Color(0xFF14171C)),
      actionTextColor: const Color(0xFF0E7A50),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 76,
      labelTextStyle: WidgetStateProperty.resolveWith(
          (st) => T.tx(12, st.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w600, st.contains(WidgetState.selected) ? T.text : T.textDim)),
    ),
    // Campo relleno con la etiqueta flotando DENTRO del recuadro (con borde de contorno se montaba sobre el borde).
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: T.surf3, // un tono por encima de las hojas (surf2), para que el campo se vea también dentro de ellas
      border: UnderlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
      enabledBorder: UnderlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
      focusedBorder: UnderlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
      contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      hintStyle: T.tx(15, FontWeight.w500, T.textDim),
    ),
    chipTheme: ChipThemeData(
      selectedColor: a.container,
      backgroundColor: Colors.transparent,
      checkmarkColor: a.light,
      side: BorderSide(color: T.outline),
      labelStyle: T.tx(14, FontWeight.w600, T.text),
      secondaryLabelStyle: T.tx(14, FontWeight.w700, a.light),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        selectedBackgroundColor: a.container,
        selectedForegroundColor: a.light,
        foregroundColor: T.textDim,
        side: BorderSide(color: T.outline),
      ),
    ),
  );
}
