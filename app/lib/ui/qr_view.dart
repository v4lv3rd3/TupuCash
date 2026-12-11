import 'package:material_ui/material_ui.dart';
import 'package:qr/qr.dart';

/// Un código QR (para dar de alta la cuenta en la app de códigos desde otro dispositivo), sobre fondo blanco.
class QrView extends StatelessWidget {
  final String data;
  final double size;
  const QrView(this.data, {super.key, this.size = 200});

  @override
  Widget build(BuildContext context) {
    final img = QrImage(QrCode.fromData(data: data, errorCorrectLevel: QrErrorCorrectLevel.M));
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.all(12),
      child: SizedBox.square(dimension: size, child: CustomPaint(painter: _QrPainter(img))),
    );
  }
}

class _QrPainter extends CustomPainter {
  final QrImage img;
  _QrPainter(this.img);

  @override
  void paint(Canvas canvas, Size size) {
    final n = img.moduleCount;
    final cell = size.width / n;
    final p = Paint()..color = Colors.black;
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        if (img.isDark(y, x)) canvas.drawRect(Rect.fromLTWH(x * cell, y * cell, cell + 0.5, cell + 0.5), p);
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter old) => old.img != img;
}
