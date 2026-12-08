import 'dart:typed_data';

import 'package:share_plus/share_plus.dart' show XFile;
import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tupucash/ui/pick_file.dart';

/// Un fichero elegido de prueba: puede decir su tamaño o callárselo.
final class _Picked extends PlatformFile {
  final int size;
  final bool tellsSize;
  _Picked(this.size, {this.tellsSize = true});
  @override
  String get name => 'x.csv';
  @override
  Uri get uri => Uri.parse('file:///x.csv');
  @override
  XFile get xFile => throw UnimplementedError();
  @override
  int? lengthSync() => tellsSize ? size : null;
  @override
  Future<int?> length() async => size;
  @override
  Future<Uint8List> readAsBytes() async => Uint8List(size);
  @override
  Stream<Uint8List> readAsByteStream() async* {
    for (var left = size; left > 0; left -= 1000) {
      yield Uint8List(left < 1000 ? left : 1000);
    }
  }
}

void main() {
  test('un fichero elegido se lee con tope, diga o no su tamaño', () async {
    expect((await readPicked(_Picked(5000), max: 5000)).length, 5000);
    await expectLater(readPicked(_Picked(5001), max: 5000), throwsA(isA<FileTooLarge>()));
    await expectLater(readPicked(_Picked(50000, tellsSize: false), max: 5000), throwsA(isA<FileTooLarge>()));
    expect((await readPicked(_Picked(3000, tellsSize: false), max: 5000)).length, 3000);
  });
}
