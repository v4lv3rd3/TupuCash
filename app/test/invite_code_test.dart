import 'package:flutter_test/flutter_test.dart';
import 'package:tupucash/ui/kit.dart';

/// El código de invitación se escribe como se ve: mayúsculas y el guion del medio, puestos solos.
void main() {
  final f = InviteCodeFormatter();
  TextEditingValue type(TextEditingValue old, String text) => f.formatEditUpdate(old, TextEditingValue(text: text));

  test('al escribir: mayúsculas y guion tras los cuatro primeros', () {
    var v = TextEditingValue.empty;
    for (final ch in '82wbvqe5x'.split('')) {
      v = type(v, v.text + ch);
    }
    expect(v.text, '82WB-VQE5', reason: 'y no pasa de 8');
    expect(v.selection.baseOffset, v.text.length);
  });

  test('pegado de cualquier forma', () {
    expect(InviteCodeFormatter.format(' 82wb vqe5 '), '82WB-VQE5');
    expect(InviteCodeFormatter.format('82WB-VQE5'), '82WB-VQE5');
    expect(InviteCodeFormatter.format('82w'), '82W');
    expect(InviteCodeFormatter.format('82wb'), '82WB');
  });

  test('borrar el guion borra también el carácter de antes', () {
    final v = type(const TextEditingValue(text: '82WB-'), '82WB');
    expect(v.text, '82W');
  });
}
