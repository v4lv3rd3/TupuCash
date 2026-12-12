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

/// Las claves del cifrado de extremo a extremo en este dispositivo: la de la cuenta, la de cada hucha cifrada y las
/// claves públicas de los compañeros de huchas compartidas (fijadas la primera vez que se ven). Se guardan aquí (como
/// los datos, que en el dispositivo van sin cifrar) y en el servidor solo envueltas.
class E2eKeyring {
  final SessionStore store;
  E2eKeyring(this.store);

  String? userId;
  Uint8List? account;

  /// Las claves de compartir (X25519 y ML-KEM-768), sacadas de la de la cuenta.
  ShareKeys? share;

  /// Claves de las huchas cifradas; [retired]: las de antes (al dejar de cifrar o al cambiar la clave), para leer lo que
  /// aún venga cifrado con ellas.
  final Map<String, Uint8List> jars = {};
  final Map<String, List<Uint8List>> retired = {};

  /// Huchas cifradas en el servidor que aquí aún no se pueden abrir (sin la clave de la cuenta, o esperando a que su
  /// propietario nos dé la clave).
  final Set<String> locked = {};

  /// Huchas que hay que volver a subir enteras (al cifrarlas, al cambiar su clave o al dejar de cifrarlas).
  final Set<String> rekey = {};

  /// Huchas cifradas cuya clave ha desaparecido del servidor sin la marca firmada de «dejar de cifrar»: aquí se siguen
  /// cifrando (no se baja la guardia porque lo diga el servidor).
  final Set<String> tampered = {};

  /// Huella de la clave pública de cada compañero, la primera vez que se vio (TOFU), y los que ahora traen otra (no se
  /// usa hasta que se acepte: podría ser el servidor haciéndose pasar por esa persona).
  final Map<String, String> pinned = {};
  final Set<String> keyChanged = {};

  /// Por hucha compartida cifrada (de la que soy propietario): quién aún no tiene la clave (no ha activado el cifrado).
  final Map<String, Set<String>> waiting = {};

  /// Lo último que dijo el servidor de la clave de la cuenta (null: aún no hay). Lleva también dos ajustes de la cuenta
  /// (no secretos): cifrar las huchas nuevas y si ya se preguntó por cifrar las de antes.
  Map<String, Object?>? _userBundle;
  bool get hasRecovery => _userBundle?['rec'] != null;
  bool get encryptNew => _userBundle?['newJars'] != false;
  bool get asked => _userBundle?['asked'] == true;

  /// ¿Sabe el servidor de cifrado? (se sabe tras [refresh]).
  bool available = false;

  String? get myFingerprint => share == null ? null : ShareKeys.fingerprint(share!.public);

  Future<void> setFlags(SyncApi api, {bool? encryptNew, bool? asked}) async {
    if (_userBundle == null) return;
    _userBundle = {..._userBundle!, 'newJars': ?encryptNew, 'asked': ?asked};
    await api.putUserKeys(_userBundle!);
  }

  E2eLock get state {
    if (account != null) return jars.isEmpty && locked.isEmpty ? E2eLock.none : E2eLock.open;
    if (locked.isEmpty) return jars.isEmpty ? E2eLock.none : E2eLock.open;
    return _pwFailed ? E2eLock.needsRecovery : E2eLock.needsPassword;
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
        // (0.9.23 guardaba una sola; ahora, una lista.)
        final v = e.value;
        retired[e.key as String] = [for (final x in v is List ? v : [v]) base64.decode(x as String)];
      }
      rekey.addAll(((m['rekey'] as List?) ?? const []).cast<String>());
      pinned.addAll(((m['pinned'] as Map?) ?? const {}).cast<String, String>());
      if (account != null) share = await ShareKeys.fromAccount(account!);
    } catch (_) {}
  }

  Future<void> save() => store.write(jsonEncode({
        'user': userId,
        if (account != null) 'account': base64.encode(account!),
        'jars': {for (final e in jars.entries) e.key: base64.encode(e.value)},
        'retired': {for (final e in retired.entries) e.key: [for (final k in e.value) base64.encode(k)]},
        'rekey': rekey.toList(),
        'pinned': pinned,
      }));

  /// Al desconectar: fuera todo.
  Future<void> clear() async {
    userId = null;
    account = null;
    share = null;
    jars.clear();
    retired.clear();
    locked.clear();
    rekey.clear();
    tampered.clear();
    pinned.clear();
    keyChanged.clear();
    waiting.clear();
    _userBundle = null;
    _pwFailed = false;
    await store.delete();
  }

  void _retire(String jar, Uint8List key) {
    final l = retired.putIfAbsent(jar, () => []);
    if (!l.any((k) => _eq(k, key))) l.add(key);
    if (l.length > 8) l.removeAt(0);
  }

  static bool _eq(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    var d = 0;
    for (var i = 0; i < a.length; i++) {
      d |= a[i] ^ b[i];
    }
    return d == 0;
  }

  /// La clave pública de [user] si es la que este dispositivo conoce (o la primera que ve, que se fija).
  Map? _trustedPub(Map pubs, String user) {
    final p = pubs[user];
    if (!ShareKeys.validPublic(p)) return null;
    final fp = ShareKeys.fingerprint(p as Map);
    final known = pinned[user];
    if (known == null) {
      pinned[user] = fp;
      return p;
    }
    if (known != fp) {
      keyChanged.add(user);
      return null;
    }
    return p;
  }

  /// Aceptar la clave nueva de [user] (tras comprobar su huella en persona).
  Future<void> acceptKey(SyncApi api, String user) async {
    pinned.remove(user);
    keyChanged.remove(user);
    await save();
    await refresh(api, userId!);
  }

  /// Huellas de los compañeros (las fijadas aquí).
  Map<String, String> get fingerprints => Map.of(pinned);

  // ───────────── Con el servidor ─────────────

  /// Trae del servidor la clave de la cuenta, las de las huchas y las claves públicas de los compañeros; abre lo que se
  /// pueda y, en las huchas compartidas de las que es propietario, da la clave a quien le falte y la cambia si alguien
  /// ya no está.
  Future<void> refresh(SyncApi api, String user) async {
    available = api.e2e;
    if (!api.e2e) return;
    if (userId != null && userId != user) await clear();
    userId = user;
    final r = await api.keys();
    _userBundle = (r['user'] as Map?)?.cast<String, Object?>();
    final server = ((r['jars'] as Map?) ?? const {}).cast<String, dynamic>();
    final members = ((r['members'] as Map?) ?? const {}).map((k, v) => MapEntry(k as String, [for (final x in v as List) x as String]));
    final pubs = (r['pubs'] as Map?) ?? const {};
    locked.clear();
    tampered.clear();
    keyChanged.clear();
    waiting.clear();
    // Mi clave pública, publicada (la primera vez, o si el servidor tiene otra).
    if (account != null) {
      share ??= await ShareKeys.fromAccount(account!);
      final mine = pubs[user];
      if (mine is! Map || mine['x'] != share!.public['x'] || mine['k'] != share!.public['k']) await api.putUserPub(share!.public);
    }
    // Compañeros cuya clave pública ya no es la que este dispositivo conoce (se avisa; no se usa hasta aceptarla).
    for (final e in pubs.entries) {
      final known = pinned[e.key];
      if (known != null && ShareKeys.validPublic(e.value) && ShareKeys.fingerprint(e.value as Map) != known) keyChanged.add(e.key as String);
    }
    bool validOff(String jar, Map m) {
      if (m['disabled'] != true || m['mac'] is! String) return false;
      return [?jars[jar], ...?retired[jar]].any((k) => m['mac'] == E2e.offMark(k, jar));
    }

    for (final e in server.entries) {
      final jar = e.key;
      final m = e.value as Map;
      if (m['disabled'] == true) continue; // se mira abajo
      final entry = (m['wrapped'] as Map?)?[user];
      Uint8List? dek;
      if (account != null && entry is String) {
        dek = E2e.unwrap(account!, entry, E2e.aadJarKey(jar, user));
      } else if (share != null && entry is Map) {
        final from = entry['f'];
        final fromPub = from is String ? _trustedPub(pubs, from) : null;
        if (fromPub != null) dek = await share!.unwrapFrom(entry, jar, user, fromPub);
      }
      if (dek == null) {
        if (!jars.containsKey(jar)) locked.add(jar);
        continue;
      }
      final old = jars[jar];
      if (old != null && !_eq(old, dek)) _retire(jar, old); // la clave cambió (alguien salió de la hucha)
      jars[jar] = dek;
      // Propietario: a cada miembro su clave; si alguien ya no está, clave nueva.
      if (m['owner'] == user) await _ownerDuties(api, jar, m, members[jar] ?? [user], pubs);
    }
    // Las que se dejaron de cifrar (con su marca): su clave se guarda aparte (puede quedar algo cifrado por bajar). Las
    // que simplemente ya no están, o con una marca falsa, se siguen cifrando.
    for (final jar in jars.keys.toList()) {
      final m = server[jar] as Map?;
      if (m != null && m['disabled'] != true) continue;
      if (m != null && validOff(jar, m)) {
        _retire(jar, jars.remove(jar)!);
      } else {
        tampered.add(jar);
      }
    }
    await save();
  }

  Future<void> _ownerDuties(SyncApi api, String jar, Map m, List<String> members, Map pubs) async {
    final wrapped = Map<String, Object?>.from((m['wrapped'] as Map?) ?? const {});
    final gone = wrapped.keys.where((u) => !members.contains(u)).toList();
    if (gone.isNotEmpty) {
      // Alguien salió (o lo quitaron): clave nueva, para todos los que siguen, y la hucha se vuelve a subir con ella.
      _retire(jar, jars[jar]!);
      jars[jar] = E2e.random(E2e.keyBytes);
      rekey.add(jar);
      await _putKey(api, jar, members, pubs);
      return;
    }
    final missing = members.where((u) => u != userId && !wrapped.containsKey(u)).toList();
    if (missing.isEmpty) return;
    for (final u in missing) {
      final pub = _trustedPub(pubs, u);
      if (pub == null) {
        (waiting[jar] ??= {}).add(u);
        continue;
      }
      wrapped[u] = await share!.wrapFor(jars[jar]!, jar, userId!, u, pub);
    }
    if (wrapped.length > ((m['wrapped'] as Map?)?.length ?? 0)) await api.putJarKey(jar, {'v': 2, 'owner': userId, 'wrapped': wrapped});
  }

  /// La clave de [jar] envuelta para mí (con la de la cuenta) y para cada miembro con clave pública conocida.
  Future<void> _putKey(SyncApi api, String jar, List<String> members, Map pubs) async {
    final user = userId!, dek = jars[jar]!;
    final wrapped = <String, Object?>{user: E2e.wrap(account!, dek, E2e.aadJarKey(jar, user))};
    for (final u in members.where((u) => u != user)) {
      final pub = _trustedPub(pubs, u);
      if (pub == null) {
        (waiting[jar] ??= {}).add(u);
        continue;
      }
      wrapped[u] = await share!.wrapFor(dek, jar, user, u, pub);
    }
    await api.putJarKey(jar, {'v': 2, 'owner': user, 'wrapped': wrapped});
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
    share = await ShareKeys.fromAccount(account!);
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
    share = await ShareKeys.fromAccount(account!);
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

  /// Cifrar una hucha (personal o compartida, siendo su propietario): clave nueva, envuelta para mí y para cada
  /// miembro con clave pública (los demás la reciben cuando activen el cifrado); y volver a subirla entera, cifrada.
  Future<void> encryptJar(SyncApi api, String jarId) async {
    final r = await api.keys();
    final members = [for (final x in ((r['members'] as Map?)?[jarId] as List?) ?? const []) x as String];
    jars[jarId] = E2e.random(E2e.keyBytes);
    await _putKey(api, jarId, members.isEmpty ? [userId!] : members, (r['pubs'] as Map?) ?? const {});
    rekey.add(jarId);
    await save();
  }

  /// Dejar de cifrarla: la marca firmada con la clave de la hucha (los demás miembros la comprueban) y se vuelve a subir
  /// entera, sin cifrar (lo cifrado que aún llegue se sigue pudiendo leer).
  Future<void> decryptJar(SyncApi api, String jarId) async {
    final dek = jars[jarId]!;
    await api.putJarKey(jarId, {'v': 2, 'owner': userId, 'disabled': true, 'mac': E2e.offMark(dek, jarId)});
    _retire(jarId, jars.remove(jarId)!);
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

  /// Lo que baja, descifrado (con la clave de ahora o con alguna de antes). Lanza [E2eError] si algo cifrado no se abre
  /// (la fila se salta).
  SyncChange incoming(SyncChange c) {
    if (!Scope.isJar(c.scope)) return c;
    final jar = Scope.idOf(c.scope);
    final keys = [?jars[jar], ...?retired[jar]];
    if (keys.isEmpty) {
      if (c.row.data.values.any(E2e.isSealed)) throw E2eError('${c.table}/${c.id}');
      return c;
    }
    for (final k in keys) {
      try {
        return SyncChange(scope: c.scope, table: c.table, id: c.id, row: SyncRow(E2e.decryptRow(k, jar, c.table, c.id, c.row.data), c.row.clock), seq: c.seq);
      } on E2eError {
        // con otra
      }
    }
    throw E2eError('${c.table}/${c.id}');
  }
}
