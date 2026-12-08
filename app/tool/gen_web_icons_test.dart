import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

/// Genera los iconos de la web (panel y cliente web) a partir del logo: `flutter test tool/gen_web_icons_test.dart`.
void main() {
  test('iconos de la web desde docs/brand/logo-512.png', () async {
    final src = File('../docs/brand/logo-512.png').readAsBytesSync();
    Future<void> save(String path, int size) async {
      final codec = await ui.instantiateImageCodec(src, targetWidth: size, targetHeight: size);
      final img = (await codec.getNextFrame()).image;
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      File(path).writeAsBytesSync(png!.buffer.asUint8List());
    }

    await save('web/favicon.png', 64);
    await save('web/icons/Icon-192.png', 192);
    await save('web/icons/Icon-512.png', 512);
    await save('web/icons/Icon-maskable-192.png', 192);
    await save('web/icons/Icon-maskable-512.png', 512);
  });
}
