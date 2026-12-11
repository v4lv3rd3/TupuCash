import 'dart:io';

import 'package:test/test.dart';
import 'package:tupucash_server/tupucash_server.dart';

/// TLS postcuántico: el BoringSSL que traen Dart y Flutter hace el intercambio híbrido X25519MLKEM768 (lo prefieren
/// Chrome, Safari desde iOS 26 y la propia app). Si una versión nueva de Dart lo perdiera, esta prueba lo dice.
/// Necesita OpenSSL 3.5 o más nuevo (el de la máquina de publicar); sin él, se salta.
extension<T> on T {
  R let<R>(R Function(T) f) => f(this);
}

void main() {
  final probe = Process.runSync('openssl', ['list', '-kem-algorithms']);
  final hasPq = probe.exitCode == 0 && '${probe.stdout}'.contains('ML-KEM-768');

  test('el servidor negocia X25519MLKEM768 (y sigue aceptando X25519 para los clientes antiguos)', () async {
    final tls = generateSelfSigned();
    final server = await SecureServerSocket.bind(InternetAddress.loopbackIPv4, 0, tls.context());
    server.listen((s) => s.listen((_) {}, onError: (_) {}, onDone: s.destroy), onError: (_) {});
    addTearDown(server.close);
    Future<String> handshake(String group) async {
      final p = await Process.start('openssl', ['s_client', '-connect', '127.0.0.1:${server.port}', '-groups', group, '-tls1_3']);
      p.stdin.close();
      final out = await p.stdout.transform(const SystemEncoding().decoder).join();
      await p.exitCode.timeout(const Duration(seconds: 10), onTimeout: () => -1);
      // OpenSSL lo dice así para los grupos híbridos y como «Peer Temp Key» para los clásicos.
      return RegExp(r'Negotiated TLS1.3 group: (\S+)|Peer Temp Key: (\w+)').firstMatch(out)?.let((m) => m.group(1) ?? m.group(2)!) ??
          'ninguno';
    }

    expect(await handshake('X25519MLKEM768'), 'X25519MLKEM768');
    expect(await handshake('X25519MLKEM768:X25519'), 'X25519MLKEM768', reason: 'si el cliente lo ofrece, se usa');
    expect(await handshake('X25519'), 'X25519', reason: 'los clientes de antes siguen entrando');
  }, skip: hasPq ? false : 'hace falta OpenSSL 3.5 o más nuevo');
}
