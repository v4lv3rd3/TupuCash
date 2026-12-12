import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:pointycastle/export.dart' show HMac, KeyParameter, SHA256Digest;
import 'package:tupucash_core/tupucash_core.dart';

import 'limits.dart';
import 'store.dart';

/// Parámetros de Argon2id con los que cada cliente saca su clave maestra de la contraseña (los mismos en todos sus
/// dispositivos: se guardan con la cuenta y se dan al entrar).
class Kdf {
  final int memoryKiB, iterations, lanes;
  const Kdf(this.memoryKiB, this.iterations, this.lanes);
  static const standard = Kdf(E2e.kdfMemoryKiB, E2e.kdfIterations, E2e.kdfLanes);

  /// Para las pruebas.
  static const fast = Kdf(64, 1, 1);
}

/// Cómo entra cada cuenta (cifrado de extremo a extremo, fase 3). La app de Android saca de la contraseña, con
/// Argon2id y la sal de la cuenta, una clave maestra que nunca sale del móvil; de ella, la **clave de entrar**, que es
/// lo único que manda. El servidor guarda el hash (Argon2id, otra vez) de esa clave. La web, el panel y la consola
/// mandan la contraseña y el servidor saca de ella la misma clave (ese código lo sirve él: no se pierde nada).
///
/// Las cuentas de antes (hash de la contraseña, sin sal de cliente) se pasan solas la primera vez que entran con la
/// contraseña.
class Credentials {
  final Store store;
  final Passwords passwords;
  final Kdf kdf;
  Credentials(this.store, this.passwords, {this.kdf = Kdf.standard});

  /// Sal para [username]: la guardada o, si la cuenta es de antes o no existe, una fija sacada del nombre con un
  /// secreto del servidor (la misma siempre: así no se distingue una cuenta que no existe de una que sí).
  Uint8List _derivedSalt(String username) {
    final h = HMac(SHA256Digest(), 64)..init(KeyParameter(store.kdfSecret));
    return h.process(Uint8List.fromList(utf8.encode(username.toLowerCase()))).sublist(0, E2e.saltBytes);
  }

  ({Uint8List salt, Kdf kdf}) _paramsOf(String username, User? user) {
    final saved = user == null ? null : store.kdfOf(user.id);
    if (saved != null) return saved;
    return (salt: _derivedSalt(username), kdf: kdf);
  }

  /// Lo que la app necesita para sacar su clave antes de entrar.
  Map<String, Object?> prelogin(String username) {
    final user = store.userByName(username);
    final p = _paramsOf(username, user);
    return {
      'salt': base64.encode(p.salt),
      'kdf': {'alg': 'argon2id', 'm': p.kdf.memoryKiB, 't': p.kdf.iterations, 'p': p.kdf.lanes},
      // Cuenta de antes: la app manda esta vez la contraseña (el servidor la pasa a la clave).
      'legacy': user != null && store.kdfOf(user.id) == null,
    };
  }

  /// La clave de entrar a partir de la contraseña (fuera del hilo de las peticiones si tarda).
  Future<String> authKeyFrom(String password, Uint8List salt, Kdf k) async {
    Uint8List run() => E2e.authKeyOf(E2e.masterKey(password, salt, memoryKiB: k.memoryKiB, iterations: k.iterations, lanes: k.lanes));
    // Fuera del hilo de las peticiones y con el tope de cálculos a la vez de las contraseñas.
    final key = passwords.inline ? run() : await passwords.limited(() => Isolate.run(run));
    return base64.encode(key);
  }

  static String? _validKey(String? authKey) {
    if (authKey == null) return null;
    try {
      return base64.decode(authKey).length == E2e.keyBytes ? authKey : null;
    } on FormatException {
      return null;
    }
  }

  /// Guarda la credencial de [userId] (cuenta nueva o contraseña nueva): la clave de entrar que manda la app o, desde
  /// la web, el panel o la consola, la sacada de la contraseña. Devuelve false si lo que llega no vale.
  Future<bool> set(String userId, String username, {String? authKey, String? password, bool newSalt = false}) async {
    final user = store.userById(userId);
    final p = newSalt || user == null ? (salt: _derivedSalt(username), kdf: kdf) : _paramsOf(username, user);
    final key = _validKey(authKey) ?? (password == null ? null : await authKeyFrom(password, p.salt, p.kdf));
    if (key == null) return false;
    store.setCredential(userId, await passwords.hash(key), p.salt, p.kdf);
    return true;
  }

  /// El hash y los parámetros para una cuenta nueva (antes de crearla).
  Future<({String hash, Uint8List salt, Kdf kdf})?> forNew(String username, {String? authKey, String? password}) async {
    final salt = _derivedSalt(username);
    final key = _validKey(authKey) ?? (password == null ? null : await authKeyFrom(password, salt, kdf));
    if (key == null) return null;
    return (hash: await passwords.hash(key), salt: salt, kdf: kdf);
  }

  late final Future<String> _dummy = passwords.hash(base64.encode(Uint8List(32)));

  /// ¿Vale lo que manda para entrar? Con la clave de entrar o con la contraseña. Una cuenta de antes con su contraseña
  /// buena se pasa a la clave en ese momento. Sin cuenta también se calcula un hash (que el tiempo no delate nada).
  Future<bool> check(User? user, {String? authKey, String? password}) async {
    final hash = user == null ? null : store.passwordHashOf(user.id);
    if (user == null || hash == null) {
      await passwords.verify(_validKey(authKey) ?? password ?? '', await _dummy);
      return false;
    }
    final saved = store.kdfOf(user.id);
    if (saved == null) {
      // Cuenta de antes: solo con la contraseña; si es buena, se pasa a la clave.
      if (password == null || !await passwords.verify(password, hash)) return false;
      await set(user.id, user.username, password: password, newSalt: true);
      return true;
    }
    final key = _validKey(authKey) ?? (password == null ? null : await authKeyFrom(password, saved.salt, saved.kdf));
    if (key == null) return false;
    return passwords.verify(key, hash);
  }

  /// Lo que trae una petición: `authKey` (la app) o `password` (web, panel).
  static ({String? authKey, String? password}) fromBody(Map<String, dynamic> b, {String keyField = 'authKey', String passwordField = 'password'}) {
    final k = b[keyField], p = b[passwordField];
    return (
      authKey: k is String && k.length <= 100 ? k : null,
      password: p is String && p.isNotEmpty && p.length <= 1024 ? p : null,
    );
  }
}
