import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Lo más que se acepta en una respuesta JSON (ya descomprimida): una bajada de sincronización normal ronda pocos MB.
/// Un servidor que mande más (o una «bomba» comprimida) se corta aquí en vez de llenar la memoria del móvil.
const maxResponseBytes = 64 * 1024 * 1024;

/// Lee una respuesta como texto sin pasar de [max] bytes, contados ya descomprimidos ([HttpException] si se pasa).
Future<String> readCapped(HttpClientResponse rs, {int max = maxResponseBytes}) async {
  if (rs.contentLength > max && rs.compressionState == HttpClientResponseCompressionState.notCompressed) {
    throw const HttpException('too_large');
  }
  final b = BytesBuilder(copy: false);
  await for (final c in rs) {
    b.add(c);
    if (b.length > max) throw const HttpException('too_large');
  }
  return utf8.decode(b.takeBytes(), allowMalformed: true);
}
