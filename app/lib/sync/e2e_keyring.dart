import 'dart:convert';
import 'dart:typed_data';

import 'package:tupucash_core/tupucash_core.dart';

import '../platform/session_store.dart';
import 'sync_api.dart';

/// Saca la clave maestra de la contraseña (Argon2id). En el móvil va en otro hilo; en el navegador, en un «worker»
/// (si no, la pantalla se quedaría parada varios segundos).
typedef MasterKeyFn = Future<Uint8List> Function(String password, Uint8List salt, int memoryKiB, int iterations, int lanes);

/// Lo que la app manda para entrar: la clave de entrar sacada de la contraseña o, con una cuenta de antes o un servidor
/// anterior, la contraseña. Con la clave maestra (si la hay), para abrir la clave de la cuenta.
class Credential {
  final Map<String, String> body;
  final Uint8List? master;
  const Credential(this.body, this.master);

  /// Pide la sal al servidor y saca las claves. [api] ya ajustado al protocolo del servidor ([SyncApi.negotiate]).
  static Future<Credential> derive(SyncApi api, String user, String password, MasterKeyFn masterKey) async {
    final pre = api.e2e ? await api.prelogin(user) : null;
    if (pre == null) return Credential({'password': password}, null);
    final k = (pre['kdf'] as Map).cast<String, dynamic>();
    final master = await masterKey(password, base64.decode(pre['salt'] as String), k['m'] as int, k['t'] as int, k['p'] as int);
    // Cuenta de antes: esta vez va la contraseña (el servidor la pasa a la clave con esta misma sal).
    final body = pre['legacy'] == true ? {'password': password} : {'authKey': base64.encode(E2e.authKeyOf(master))};
    return Credential(body, master);
  }
}

/// Estado del cifrado en este dispositivo.
enum E2eLock {
  /// Ninguna hucha cifrada en la cuenta (o servidor sin cifrado).
  none,

  /// Todo abierto.
  open,

  /// Hay huchas cifradas y aquí falta la clave de la cuenta: con la contraseña se abren.
  needsPassword,

  /// La contraseña no abre la clave de la cuenta (la cambió un administrador): hace falta la de recuperación o un
  /// dispositivo que ya las abra.
  needsRecovery,
}

/// Las claves del cifrado de extremo a extremo en este dispositivo: la de la cuenta y la de cada hucha cifrada. Se
/// guardan aquí (como los datos, que en el dispositivo van sin cifrar) y en el servidor solo envueltas.
class E2eKeyring {
  final SessionStore store;
  E2eKeyring(this.store);

  String? userId;
  Uint8List? account;

  /// Claves de las huchas cifradas; [retired]: las de huchas que se dejaron de cifrar (para leer lo que aún venga
  /// cifrado de antes).
  final Map<String, Uint8List> jars = {}, retired = {};

  /// Huchas cifradas en el servidor que aquí aún no se pueden abrir.
  final Set<String> locked = {};

  /// Huchas que hay que volver a subir enteras (al cifrarlas o al dejar de cifrarlas).
  final Set<String> rekey = {};

  /// Huchas cifradas cuya clave ha desaparecido del servidor sin la marca firmada de «dejar de cifrar»: aquí se siguen
  /// cifrando (no se baja la guardia porque lo diga el servidor).
  final Set<String> tampered = {};

  /// Lo último que dijo el servidor de la clave de la cuenta (null: aún no hay). Lleva también dos ajustes de la cuenta
  /// (no secretos): cifrar las huchas nuevas y si ya se preguntó por cifrar las de antes.
  Map<String, Object?>? _userBundle;
  bool get hasRecovery => _userBundle?['rec'] != null;
  bool get encryptNew => _userBundle?['newJars'] != false;
  bool get asked => _userBundle?['asked'] == true;

  /// ¿Sabe el servidor de cifrado? (se sabe tras [refresh]).
  bool available = false;

  Future<void> setFlags(SyncApi api, {bool? encryptNew, bool? asked}) async {
    if (_userBundle == null) return;
    _userBundle = {..._userBundle!, 'newJars': ?encryptNew, 'asked': ?asked};
    await api.putUserKeys(_userBundle!);
  }

  E2eLock get state {
    if (locked.isEmpty) return jars.isEmpty ? E2eLock.none : E2eLock.open;
    return account == null && _pwFailed ? E2eLock.needsRecovery : E2eLock.needsPassword;
  }

  bool _pwFailed = false;

  Set<String> get lockedScopes => {for (final j in locked) Scope.jar(j)};
  bool isEncrypted(String jarId) => jars.containsKey(jarId) || locked.contains(jarId);

  // ───────────── Guardar en el dispositivo ─────────────

  Future<void> load() async {
    final raw = await store.read();
    if (raw == null) return;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      userId = m['user'] as String?;
      final a = m['account'] as String?;
      account = a == null ? null : base64.decode(a);
      for (final e in ((m['jars'] as Map?) ?? const {}).entries) {
        jars[e.key as String] = base64.decode(e.value as String);
      }
      for (final e in ((m['retired'] as Map?) ?? const {}).entries) {
        retired[e.key as String] = base64.decode(e.value as String);
      }
      rekey.addAll(((m['rekey'] as List?) ?? const []).cast<String>());
    } catch (_) {}
  }

  Future<void> save() => store.write(jsonEncode({
        'user': userId,
        if (account != null) 'account': base64.encode(account!),
        'jars': {for (final e in jars.entries) e.key: base64.encode(e.value)},
        'retired': {for (final e in retired.entries) e.key: base64.encode(e.value)},
        'rekey': rekey.toList(),
      }));

  /// Al desconectar: fuera todo.
  Future<void> clear() async {
    userId = null;
    account = null;
    jars.clear();
    retired.clear();
    locked.clear();
    rekey.clear();
    tampered.clear();
    _userBundle = null;
    _pwFailed = false;
    await store.delete();
  }

  // ───────────── Con el servidor ─────────────

  /// Trae del servidor la clave de la cuenta y las de las huchas, y abre lo que se pueda con la de la cuenta.
  Future<void> refresh(SyncApi api, String user) async {
    available = api.e2e;
    if (!api.e2e) return;
    if (userId != null && userId != user) await clear();
    userId = user;
    final r = await api.keys();
    _userBundle = (r['user'] as Map?)?.cast<String, Object?>();
    final server = ((r['jars'] as Map?) ?? const {}).cast<String, dynamic>();
    locked.clear();
    tampered.clear();
    // «Dejar de cifrar» de verdad: con la marca firmada con la clave de la cuenta.
    bool validOff(String jar, Map m) =>
        m['disabled'] == true && account != null && m['mac'] is String && m['mac'] == E2e.offMark(account!, jar, user);
    for (final e in server.entries) {
      final jar = e.key;
      final m = e.value as Map;
      if (m['disabled'] == true) continue; // se mira abajo
      if (jars.containsKey(jar)) continue;
      final wrapped = (m['wrapped'] as Map?)?[user] as String?;
      final dek = account == null || wrapped == null ? null : E2e.unwrap(account!, wrapped, E2e.aadJarKey(jar, user));
      if (dek != null) {
        jars[jar] = dek;
      } else {
        locked.add(jar);
      }
    }
    // Las que se dejaron de cifrar (con su marca): su clave se guarda aparte (puede quedar algo cifrado por bajar). Las
    // que simplemente ya no están, o con una marca que no es de esta cuenta, se siguen cifrando.
    for (final jar in jars.keys.toList()) {
      final m = server[jar] as Map?;
      if (m != null && m['disabled'] != true) continue;
      if (m != null && validOff(jar, m)) {
        retired[jar] = jars.remove(jar)!;
      } else {
        tampered.add(jar);
      }
    }
    await save();
  }

  /// Abre (o crea, si la cuenta aún no tiene) la clave de la cuenta con la clave maestra. false: la contraseña no la
  /// abre (hace falta la de recuperación).
  Future<bool> unlock(SyncApi api, String user, Uint8List master) async {
    if (!api.e2e) return true;
    final r = await api.keys();
    _userBundle = (r['user'] as Map?)?.cast<String, Object?>();
    final wrapKey = E2e.wrapKeyOf(master);
    if (_userBundle == null) {
      account = E2e.random(E2e.keyBytes);
      _userBundle = {'v': 1, 'pw': E2e.wrap(wrapKey, account!, E2e.aadAccountKey(user, 'pw'))};
      await api.putUserKeys(_userBundle!);
    } else {
      final k = E2e.unwrap(wrapKey, _userBundle!['pw'] as String? ?? '', E2e.aadAccountKey(user, 'pw'));
      if (k == null) {
        // La contraseña cambió desde que se guardó. Si este dispositivo ya tiene la clave, se vuelve a guardar con la
        // nueva; si no, hace falta la de recuperación.
        if (account == null) {
          _pwFailed = true;
          await refresh(api, user);
          return false;
        }
        await _rewrapPassword(api, user, wrapKey);
      } else {
        account = k;
      }
    }
    _pwFailed = false;
    userId = user;
    await refresh(api, user);
    return true;
  }

  Future<void> _rewrapPassword(SyncApi api, String user, Uint8List wrapKey) async {
    _userBundle = {...?_userBundle, 'pw': E2e.wrap(wrapKey, account!, E2e.aadAccountKey(user, 'pw'))};
    await api.putUserKeys(_userBundle!);
  }

  /// Con la clave de recuperación: abre la de la cuenta y la vuelve a guardar con la contraseña de ahora ([master]).
  Future<bool> recover(SyncApi api, String user, Uint8List recovery, Uint8List master) async {
    final r = await api.keys();
    _userBundle = (r['user'] as Map?)?.cast<String, Object?>();
    final rec = _userBundle?['rec'] as String?;
    final k = rec == null ? null : E2e.unwrap(recovery, rec, E2e.aadAccountKey(user, 'rec'));
    if (k == null) return false;
    account = k;
    await _rewrapPassword(api, user, E2e.wrapKeyOf(master));
    _pwFailed = false;
    await refresh(api, user);
    return true;
  }

  /// Una clave de recuperación nueva (la anterior deja de valer). Devuelve el texto para enseñarlo una vez.
  Future<String> newRecovery(SyncApi api, String user) async {
    final rec = E2e.random(E2e.keyBytes);
    _userBundle = {...?_userBundle, 'rec': E2e.wrap(rec, account!, E2e.aadAccountKey(user, 'rec'))};
    await api.putUserKeys(_userBundle!);
    return E2e.recoveryToText(rec);
  }

  /// Cifrar una hucha: clave nueva, envuelta con la de la cuenta; y volver a subirla entera, cifrada.
  Future<void> encryptJar(SyncApi api, String jarId) async {
    final user = userId!;
    final dek = E2e.random(E2e.keyBytes);
    await api.putJarKey(jarId, {
      'v': 1,
      'owner': user,
      'wrapped': {user: E2e.wrap(account!, dek, E2e.aadJarKey(jarId, user))},
    });
    jars[jarId] = dek;
    retired.remove(jarId);
    rekey.add(jarId);
    await save();
  }

  /// Dejar de cifrarla: se quita la clave del servidor y se vuelve a subir entera, sin cifrar (lo cifrado que aún
  /// llegue se sigue pudiendo leer).
  Future<void> decryptJar(SyncApi api, String jarId) async {
    await api.putJarKey(jarId, {'v': 1, 'disabled': true, 'mac': E2e.offMark(account!, jarId, userId!)});
    final dek = jars.remove(jarId);
    if (dek != null) retired[jarId] = dek;
    rekey.add(jarId);
    await save();
  }

  // ───────────── Al sincronizar ─────────────

  /// Lo que sube: cifrado si su hucha lo está. null si su hucha está cifrada y aquí no se puede abrir (se queda en la
  /// cola).
  SyncChange? outgoing(SyncChange c) {
    if (!Scope.isJar(c.scope)) return c;
    final jar = Scope.idOf(c.scope);
    if (locked.contains(jar)) return null;
    final k = jars[jar];
    if (k == null) return c;
    return SyncChange(scope: c.scope, table: c.table, id: c.id, row: SyncRow(E2e.encryptRow(k, jar, c.table, c.id, c.row.data), c.row.clock));
  }

  /// Lo que baja, descifrado. Lanza [E2eError] si algo cifrado no se abre (la fila se salta).
  SyncChange incoming(SyncChange c) {
    if (!Scope.isJar(c.scope)) return c;
    final jar = Scope.idOf(c.scope);
    final k = jars[jar] ?? retired[jar];
    if (k == null) {
      if (c.row.data.values.any(E2e.isSealed)) throw E2eError('${c.table}/${c.id}');
      return c;
    }
    return SyncChange(scope: c.scope, table: c.table, id: c.id, row: SyncRow(E2e.decryptRow(k, jar, c.table, c.id, c.row.data), c.row.clock), seq: c.seq);
  }
}
