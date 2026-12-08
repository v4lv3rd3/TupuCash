// Quita de la web del panel las fuentes de iconos de la app (Material Symbols, ~35 MB) que el panel no usa.
// Uso: dart tool/strip_admin_fonts.dart <carpeta de la web>
import 'dart:convert';
import 'dart:io';

void main(List<String> args) {
  final out = args.single;
  final manifest = File('$out/assets/FontManifest.json');
  final fonts = (jsonDecode(manifest.readAsStringSync()) as List).cast<Map<String, dynamic>>();
  final keep = <Map<String, dynamic>>[];
  for (final f in fonts) {
    if (!jsonEncode(f).contains('material_symbols_icons')) {
      keep.add(f);
      continue;
    }
    for (final a in (f['fonts'] as List).cast<Map>()) {
      final file = File('$out/assets/${a['asset']}');
      if (file.existsSync()) file.deleteSync();
    }
  }
  manifest.writeAsStringSync(jsonEncode(keep));
}
