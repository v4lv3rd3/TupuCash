import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/strings.dart';
import 'kit.dart';

/// Tope de un fichero que se elige para importar o recuperar: muy por encima de cualquier copia o exportación real,
/// para que un fichero enorme no deje la app sin memoria.
const maxPickedFile = 256 * 1024 * 1024;

class FileTooLarge implements Exception {
  const FileTooLarge();
}

/// Lee un fichero elegido sin pasar de [max] bytes (aunque el sistema no diga su tamaño).
Future<Uint8List> readPicked(PlatformFile f, {int max = maxPickedFile}) async {
  final known = f.lengthSync();
  if (known != null && known > max) throw const FileTooLarge();
  final b = BytesBuilder(copy: false);
  await for (final chunk in f.readAsByteStream()) {
    b.add(chunk);
    if (b.length > max) throw const FileTooLarge();
  }
  return b.takeBytes();
}

/// Elige un fichero y lo lee con tope; si es demasiado grande, lo avisa y devuelve null.
Future<(String name, Uint8List bytes)?> pickFileBytes(BuildContext context, {int max = maxPickedFile}) async {
  final s = context.s;
  final messenger = ScaffoldMessenger.maybeOf(context);
  final files = await FilePicker.pickFiles(type: FileType.any);
  if (files.isEmpty) return null;
  try {
    return (files.first.name, await readPicked(files.first, max: max));
  } on FileTooLarge {
    messenger?.showSnackBar(notice(s.fileTooLarge(max ~/ (1024 * 1024)), kind: NoticeKind.error));
    return null;
  }
}
