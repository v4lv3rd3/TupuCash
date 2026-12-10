import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Guarda [bytes] como [name] en la carpeta temporal y abre «Compartir».
Future<void> deliverFile(String name, Uint8List bytes, {required String mime, String? subject}) async {
  final f = File('${(await getTemporaryDirectory()).path}/$name');
  await f.writeAsBytes(bytes, flush: true);
  await SharePlus.instance.share(ShareParams(files: [XFile(f.path, mimeType: mime)], subject: subject ?? name));
}
