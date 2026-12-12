import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

/// Cifrado de extremo a extremo de las huchas (fase 3). Aquí solo se **combinan** primitivas de pointycastle
/// (Argon2id, HKDF-SHA256, AES-256-GCM); no se implementa ningún algoritmo. Comprobado contra referencias (el programa
/// `argon2` de sus autores y la librería `cryptography` de Python, que usa OpenSSL): `test/e2e_test.dart`.
///
/// Claves:
/// - **maestra** = Argon2id(contraseña, sal del usuario) — nunca sale del dispositivo;
/// - de ella, con HKDF, la **de entrar** ([authKeyOf]: lo único que recibe el servidor de la app) y la **de envolver**
///   ([wrapKeyOf]);
/// - la **de la cuenta**: 32 bytes al azar, envuelta con la de envolver y con la **de recuperación** (32 bytes al azar
///   que se enseñan una vez, [recoveryToText]);
/// - la **de cada hucha**: 32 bytes al azar, envuelta con la de la cuenta;
/// - cada **campo** de cada fila, cifrado con la de su hucha y atado a su sitio (hucha, tabla, fila y columna): no se
///   puede mover a otro campo sin que se note.
abstract final class E2e {
  /// Argon2id: 19 MiB, 2 pasadas, 1 hilo (lo mínimo que recomienda OWASP; en el navegador ya tarda segundos).
  static const kdfMemoryKiB = 19456, kdfIterations = 2, kdfLanes = 1;
  static const keyBytes = 32, nonceBytes = 12, saltBytes = 16;

  /// Prefijo de un valor cifrado (versión 1: AES-256-GCM, nonce de 12 bytes al azar).
  static const prefix = 'e1:';

  /// Campos que van siempre en claro: el servidor (o la sincronización) los necesita: de qué hucha es la fila, si está
  /// borrada y si se ha quitado del todo.
  static const plainFields = {'id', 'jar_id', 'deleted_at', '_purged'};

  static final _rnd = Random.secure();

  static Uint8List random(int n) => Uint8List.fromList([for (var i = 0; i < n; i++) _rnd.nextInt(256)]);

  /// La clave maestra. Tarda (a propósito): en el móvil, unas décimas; en el navegador, varios segundos.
  static Uint8List masterKey(String password, Uint8List salt,
      {int memoryKiB = kdfMemoryKiB, int iterations = kdfIterations, int lanes = kdfLanes}) {
    final g = Argon2BytesGenerator()
      ..init(Argon2Parameters(Argon2Parameters.ARGON2_id, salt,
          desiredKeyLength: keyBytes, iterations: iterations, memory: memoryKiB, lanes: lanes, version: Argon2Parameters.ARGON2_VERSION_13));
    return g.process(Uint8List.fromList(utf8.encode(password)));
  }

  /// HKDF-SHA256 (RFC 5869).
  static Uint8List hkdf(Uint8List ikm, Uint8List info, {int length = keyBytes, Uint8List? salt}) {
    final h = HKDFKeyDerivator(SHA256Digest())..init(HkdfParameters(ikm, length, salt, info));
    final out = Uint8List(length);
    h.deriveKey(null, 0, out, 0);
    return out;
  }

  static Uint8List authKeyOf(Uint8List master) => hkdf(master, Uint8List.fromList(utf8.encode('TupuCash auth v1')));
  static Uint8List wrapKeyOf(Uint8List master) => hkdf(master, Uint8List.fromList(utf8.encode('TupuCash wrap v1')));

  /// AES-256-GCM: nonce (12) ‖ cifrado ‖ etiqueta (16). [nonce] solo para las pruebas.
  static Uint8List seal(Uint8List key, Uint8List plain, Uint8List aad, {Uint8List? nonce}) {
    final n = nonce ?? random(nonceBytes);
    final c = GCMBlockCipher(AESEngine())..init(true, AEADParameters(KeyParameter(key), 128, n, aad));
    final out = c.process(plain);
    return Uint8List.fromList([...n, ...out]);
  }

  /// Abre lo cerrado con [seal]; null si la clave, el sitio ([aad]) o el contenido no cuadran.
  static Uint8List? open(Uint8List key, Uint8List box, Uint8List aad) {
    if (box.length < nonceBytes + 16) return null;
    try {
      final c = GCMBlockCipher(AESEngine())
        ..init(false, AEADParameters(KeyParameter(key), 128, Uint8List.sublistView(box, 0, nonceBytes), aad));
      return c.process(Uint8List.sublistView(box, nonceBytes));
    } on InvalidCipherTextException {
      return null;
    } on ArgumentError {
      return null;
    }
  }

  static Uint8List _aad(String s) => Uint8List.fromList(utf8.encode(s));

  /// Dónde va cada cosa (para atar lo cifrado a su sitio).
  static Uint8List aadField(String jarId, String table, String rowId, String column) => _aad('TupuCash/f1|$jarId|$table|$rowId|$column');
  static Uint8List aadAccountKey(String userId, String how) => _aad('TupuCash/uk1|$userId|$how');
  static Uint8List aadJarKey(String jarId, String userId) => _aad('TupuCash/jk1|$jarId|$userId');
  static Uint8List aadSharedJarKey(String jarId, String userId) => _aad('TupuCash/jk2|$jarId|$userId');

  /// ¿Va cifrado este valor?
  static bool isSealed(Object? v) => v is String && v.startsWith(prefix);

  /// Una fila con sus campos cifrados (salvo [plainFields]).
  static Map<String, Object?> encryptRow(Uint8List jarKey, String jarId, String table, String rowId, Map<String, Object?> data) => {
        for (final e in data.entries)
          e.key: plainFields.contains(e.key)
              ? e.value
              : '$prefix${base64.encode(seal(jarKey, Uint8List.fromList(utf8.encode(jsonEncode(e.value))), aadField(jarId, table, rowId, e.key)))}',
      };

  /// La fila con sus campos descifrados. Los que no van cifrados se quedan como vienen (filas de antes de cifrar la
  /// hucha). Lanza [E2eError] si alguno cifrado no se abre (otra clave, o lo han tocado).
  static Map<String, Object?> decryptRow(Uint8List jarKey, String jarId, String table, String rowId, Map<String, Object?> data) {
    final out = <String, Object?>{};
    for (final e in data.entries) {
      final v = e.value;
      if (!isSealed(v) || plainFields.contains(e.key)) {
        out[e.key] = v;
        continue;
      }
      Uint8List box;
      try {
        box = base64.decode((v as String).substring(prefix.length));
      } on FormatException {
        throw E2eError('$table/$rowId/${e.key}');
      }
      final plain = open(jarKey, box, aadField(jarId, table, rowId, e.key));
      if (plain == null) throw E2eError('$table/$rowId/${e.key}');
      out[e.key] = jsonDecode(utf8.decode(plain));
    }
    return out;
  }

  /// HMAC-SHA256 (para firmar con la clave de la cuenta lo que el servidor no debe poder inventarse).
  static Uint8List mac(Uint8List key, String message) =>
      (HMac(SHA256Digest(), 64)..init(KeyParameter(key))).process(Uint8List.fromList(utf8.encode(message)));

  /// La marca de «esta hucha ya no se cifra», firmada con la clave de la propia hucha (la tienen todos sus miembros y el
  /// servidor no): el servidor no la puede fingir para que los dispositivos vuelvan a subir los datos a la vista.
  static String offMark(Uint8List jarKey, String jarId) => base64.encode(mac(jarKey, 'TupuCash/off2|$jarId'));

  /// Envuelve una clave de 32 bytes con otra (AES-256-GCM, atada a [aad]), en base64.
  static String wrap(Uint8List kek, Uint8List key, Uint8List aad) => base64.encode(seal(kek, key, aad));

  /// La desenvuelve; null si la clave no es la buena.
  static Uint8List? unwrap(Uint8List kek, String wrapped, Uint8List aad) {
    try {
      final k = open(kek, base64.decode(wrapped), aad);
      return k != null && k.length == keyBytes ? k : null;
    } on FormatException {
      return null;
    }
  }

  // ───────────── Clave de recuperación ─────────────

  /// Base32 de Crockford (sin I, L, O ni U: no se confunden al copiarla a mano).
  static const _b32 = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

  /// 32 bytes en texto: 52 caracteres en 13 grupos de 4, más 2 de comprobación («XXXX-XXXX-…-XX»).
  static String recoveryToText(Uint8List key) {
    var bits = 0, n = 0;
    final chars = StringBuffer();
    for (final b in key) {
      bits = (bits << 8) | b;
      n += 8;
      while (n >= 5) {
        chars.write(_b32[(bits >> (n - 5)) & 31]);
        n -= 5;
      }
    }
    if (n > 0) chars.write(_b32[(bits << (5 - n)) & 31]);
    final body = chars.toString();
    final check = SHA256Digest().process(key);
    final text = '$body${_b32[check[0] & 31]}${_b32[check[1] & 31]}';
    return [for (var i = 0; i < text.length; i += 4) text.substring(i, min(i + 4, text.length))].join('-');
  }

  /// Del texto (con o sin guiones, en minúsculas, con O/I/L confundidas) a los 32 bytes; null si no es una clave válida.
  static Uint8List? recoveryFromText(String text) {
    final t = text.toUpperCase().replaceAll(RegExp(r'[\s-]'), '').replaceAll('O', '0').replaceAll(RegExp('[IL]'), '1');
    if (t.length != 54) return null;
    var bits = 0, n = 0;
    final out = <int>[];
    for (final ch in t.substring(0, 52).split('')) {
      final v = _b32.indexOf(ch);
      if (v < 0) return null;
      bits = (bits << 5) | v;
      n += 5;
      if (n >= 8) {
        out.add((bits >> (n - 8)) & 0xff);
        n -= 8;
      }
      bits &= (1 << n) - 1;
    }
    if (out.length != keyBytes) return null;
    final key = Uint8List.fromList(out);
    return recoveryToText(key).replaceAll('-', '') == t ? key : null;
  }
}

/// Un campo cifrado que no se ha podido abrir.
class E2eError implements Exception {
  final String where;
  const E2eError(this.where);
  @override
  String toString() => 'E2eError($where)';
}
