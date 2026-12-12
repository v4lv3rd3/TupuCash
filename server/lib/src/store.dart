import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:sqlite3/sqlite3.dart';
import 'package:tupucash_core/tupucash_core.dart';

import 'auth.dart' show newId, randomBytes;
import 'credentials.dart' show Kdf;

/// Un usuario del servidor.
class User {
  final String id, username, displayName;
  final bool isAdmin;
  final int? disabledAt;

  /// Verificación en dos pasos activada, y si (siendo administrador) ha dicho «ahora no» a activarla.
  final bool twoFactor, twoFactorSkipped;
  const User(this.id, this.username, this.displayName, this.isAdmin, this.disabledAt, {this.twoFactor = false, this.twoFactorSkipped = false});
  Map<String, Object?> toJson() => {
        'id': id,
        'username': username,
        'displayName': displayName,
        'isAdmin': isAdmin,
        'disabled': disabledAt != null,
        'twoFactor': twoFactor,
        if (isAdmin) 'twoFactorSkipped': twoFactorSkipped,
      };
}

/// La verificación en dos pasos de un usuario, tal como está guardada.
class TwoFactor {
  final String? secret, pending;
  final int lastStep;
  final List<String> recoveryHashes;
  const TwoFactor(this.secret, this.pending, this.lastStep, this.recoveryHashes);
  bool get enabled => secret != null;
}

/// Un dispositivo con sesión iniciada.
class Device {
  final String id, userId, name, platform;
  final int createdAt;
  final int? lastSeenAt, revokedAt;
  const Device(this.id, this.userId, this.name, this.platform, this.createdAt, this.lastSeenAt, this.revokedAt);
  Map<String, Object?> toJson() =>
      {'id': id, 'name': name, 'platform': platform, 'createdAt': createdAt, 'lastSeenAt': lastSeenAt, 'revoked': revokedAt != null};
}

/// Base de datos del servidor (SQLite): usuarios, dispositivos, miembros de cada hucha y las filas sincronizadas.
///
/// Las filas se guardan como documentos (`data`, `clock` en JSON) por alcance (hucha o usuario), tabla e id: el
/// servidor no conoce las tablas de la app. `seq` ordena los cambios para que cada dispositivo pida solo lo nuevo.
class Store {
  final Database db;
  Store(this.db) {
    // Que el esquema de un fichero ajeno (una copia subida) no pueda ejecutar funciones al leerlo.
    db.execute('PRAGMA trusted_schema = OFF');
    db.execute('PRAGMA journal_mode = WAL');
    db.execute('PRAGMA synchronous = NORMAL');
    db.execute('PRAGMA busy_timeout = 5000');
    // Lo que se borra o se sustituye se sobrescribe con ceros: al cifrar una hucha, lo de antes (a la vista) no se queda
    // en el fichero esperando a que se reaproveche su sitio.
    db.execute('PRAGMA secure_delete = ON');
    _migrate();
  }

  factory Store.open(String path) => Store(sqlite3.open(path));
  factory Store.memory() => Store(sqlite3.openInMemory());

  static const schemaVersion = 8;

  void _migrate() {
    final v = db.select('PRAGMA user_version').first.values.first as int;
    if (v < 1) {
      db.execute('''
        CREATE TABLE users (
          id TEXT PRIMARY KEY, username TEXT NOT NULL UNIQUE COLLATE NOCASE, display_name TEXT NOT NULL DEFAULT '',
          password_hash TEXT NOT NULL, is_admin INTEGER NOT NULL DEFAULT 0, created_at INTEGER NOT NULL, disabled_at INTEGER
        );
        CREATE TABLE devices (
          id TEXT PRIMARY KEY, user_id TEXT NOT NULL REFERENCES users(id), name TEXT NOT NULL DEFAULT '',
          platform TEXT NOT NULL DEFAULT '', token_hash TEXT NOT NULL UNIQUE, created_at INTEGER NOT NULL,
          last_seen_at INTEGER, revoked_at INTEGER
        );
        CREATE TABLE members (
          jar_id TEXT NOT NULL, user_id TEXT NOT NULL REFERENCES users(id), role TEXT NOT NULL, created_at INTEGER NOT NULL,
          PRIMARY KEY (jar_id, user_id)
        );
        CREATE TABLE rows (
          scope TEXT NOT NULL, tbl TEXT NOT NULL, id TEXT NOT NULL, data TEXT NOT NULL, clock TEXT NOT NULL,
          seq INTEGER NOT NULL, updated_at INTEGER NOT NULL, PRIMARY KEY (scope, tbl, id)
        );
        CREATE INDEX rows_scope_seq ON rows(scope, seq);
        CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
        INSERT INTO meta VALUES ('seq', '0');
      ''');
      db.execute('PRAGMA user_version = 1');
    }
    if (v < 2) {
      // Registros de errores que envían las apps (anónimos: sin importes, nombres ni notas).
      db.execute('''
        CREATE TABLE client_logs (
          id TEXT PRIMARY KEY, user_id TEXT NOT NULL, device_id TEXT NOT NULL, received_at INTEGER NOT NULL,
          app_version TEXT NOT NULL DEFAULT '', platform TEXT NOT NULL DEFAULT '', errors INTEGER NOT NULL DEFAULT 0,
          lines TEXT NOT NULL
        );
        CREATE INDEX client_logs_device ON client_logs(device_id, received_at);
      ''');
      db.execute('PRAGMA user_version = 2');
    }
    if (v < 3) {
      // Huchas compartidas y panel de administración.
      db.execute('''
        CREATE TABLE invites (
          code TEXT PRIMARY KEY, kind TEXT NOT NULL, jar_id TEXT, role TEXT, created_by TEXT NOT NULL,
          created_at INTEGER NOT NULL, expires_at INTEGER NOT NULL, used_by TEXT, used_at INTEGER, cancelled_at INTEGER
        );
        CREATE TABLE admin_sessions (
          token_hash TEXT PRIMARY KEY, user_id TEXT NOT NULL, created_at INTEGER NOT NULL, expires_at INTEGER NOT NULL
        );
        CREATE TABLE admin_audit (
          id TEXT PRIMARY KEY, at INTEGER NOT NULL, user_id TEXT, action TEXT NOT NULL, target TEXT NOT NULL DEFAULT '',
          detail TEXT NOT NULL DEFAULT ''
        );
        CREATE INDEX admin_audit_at ON admin_audit(at);
        CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL);
        ALTER TABLE client_logs ADD COLUMN seen_at INTEGER;
      ''');
      db.execute('PRAGMA user_version = 3');
    }
    if (v < 4) {
      // Preferencias de cada administrador en el panel (color de acento).
      db.execute("CREATE TABLE admin_prefs (user_id TEXT PRIMARY KEY, accent TEXT NOT NULL DEFAULT 'green')");
      db.execute('PRAGMA user_version = 4');
    }
    if (v < 5) {
      // Verificación en dos pasos (TOTP): el secreto (el que está a medias, hasta confirmar un código), el último periodo
      // usado (un código no vale dos veces), las huellas de los códigos de recuperación y si un administrador ha dicho
      // «ahora no» a activarla.
      db.execute('''
        ALTER TABLE users ADD COLUMN totp_secret TEXT;
        ALTER TABLE users ADD COLUMN totp_pending TEXT;
        ALTER TABLE users ADD COLUMN totp_last_step INTEGER NOT NULL DEFAULT 0;
        ALTER TABLE users ADD COLUMN recovery_codes TEXT;
        ALTER TABLE users ADD COLUMN totp_skipped INTEGER NOT NULL DEFAULT 0;
      ''');
      db.execute('PRAGMA user_version = 5');
    }
    if (v < 6) {
      // «Medir el rendimiento»: los resúmenes que envían las apps (anónimos: tiempos, fotogramas y memoria).
      db.execute('''
        CREATE TABLE client_perf (
          id TEXT PRIMARY KEY, user_id TEXT NOT NULL, device_id TEXT NOT NULL, received_at INTEGER NOT NULL,
          app_version TEXT NOT NULL DEFAULT '', platform TEXT NOT NULL DEFAULT '', data TEXT NOT NULL
        );
        CREATE INDEX client_perf_device ON client_perf(device_id, received_at);
      ''');
      db.execute('PRAGMA user_version = 6');
    }
    if (v < 7) {
      // Cifrado de extremo a extremo (fase 3): con qué sal y parámetros saca cada cuenta su clave maestra (vacío: cuenta
      // de antes, con el hash de la contraseña), la clave de la cuenta envuelta (con la contraseña y con la de
      // recuperación) y la de cada hucha cifrada (envuelta con la de la cuenta de su dueño). El servidor no puede abrir
      // ninguna.
      db.execute('''
        ALTER TABLE users ADD COLUMN kdf TEXT;
        CREATE TABLE user_keys (user_id TEXT PRIMARY KEY, data TEXT NOT NULL, updated_at INTEGER NOT NULL);
        CREATE TABLE jar_keys (jar_id TEXT PRIMARY KEY, data TEXT NOT NULL, set_by TEXT NOT NULL, updated_at INTEGER NOT NULL);
      ''');
      db.execute('PRAGMA user_version = 7');
    }
    if (v < 8) {
      // Huchas compartidas cifradas (fase 4): la clave pública de cada cuenta (X25519 y ML-KEM-768), para que los
      // miembros de una hucha se pasen su clave. Pública: no protege nada por sí sola.
      db.execute('CREATE TABLE user_pub (user_id TEXT PRIMARY KEY, data TEXT NOT NULL, updated_at INTEGER NOT NULL)');
      db.execute('PRAGMA user_version = 8');
    }
    // «Época» de los datos: cambia al recuperar una copia, para que los dispositivos lo noten y vuelvan a subir lo suyo.
    db.execute("INSERT OR IGNORE INTO meta (key, value) VALUES ('epoch', ?)", [newId()]);
    // Identificador fijo del servidor: con él la app sabe que otra dirección (VPN, dominio…) es el mismo servidor.
    db.execute("INSERT OR IGNORE INTO meta (key, value) VALUES ('server_id', ?)", [newId()]);
  }

  String get serverId => db.select("SELECT value FROM meta WHERE key = 'server_id'").first['value'] as String;

  String get epoch => db.select("SELECT value FROM meta WHERE key = 'epoch'").first['value'] as String;

  void close() {
    for (final st in [_selRow, _putRow, _since]) {
      try {
        st.close();
      } catch (_) {}
    }
    db.close();
  }

  /// Contador de orden dentro de la transacción en curso: se lee una vez y se guarda una vez al confirmar (no dos
  /// sentencias por fila).
  int? _txSeq;
  bool _seqDirty = false;

  T transaction<T>(T Function() f) {
    db.execute('BEGIN IMMEDIATE');
    try {
      final r = f();
      if (_seqDirty) db.execute("UPDATE meta SET value = ? WHERE key = 'seq'", ['$_txSeq']);
      db.execute('COMMIT');
      return r;
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    } finally {
      _txSeq = null;
      _seqDirty = false;
    }
  }

  // Sentencias preparadas una vez y reutilizadas (las de cada fila sincronizada).
  late final PreparedStatement _selRow = db.prepare('SELECT data, clock FROM rows WHERE scope = ? AND tbl = ? AND id = ?');
  late final PreparedStatement _putRow =
      db.prepare('INSERT OR REPLACE INTO rows (scope, tbl, id, data, clock, seq, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?)');
  late final PreparedStatement _since =
      db.prepare('SELECT tbl, id, data, clock, seq FROM rows WHERE scope = ? AND seq > ? ORDER BY seq LIMIT ?');

  // ───────────── Registros de errores de las apps ─────────────

  /// Cuánto se guardan y cuántos envíos por dispositivo como mucho.
  static const logDays = 90, logsPerDevice = 200;

  void addClientLog(Device d, {required String appVersion, required String platform, required List<String> lines, required int errors}) {
    db.execute(
        'INSERT INTO client_logs (id, user_id, device_id, received_at, app_version, platform, errors, lines) VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
        [newId(), d.userId, d.id, _now(), appVersion, platform, errors, lines.join('\n')]);
    db.execute('DELETE FROM client_logs WHERE received_at < ?', [_now() - logDays * 86400000]);
    db.execute('''
      DELETE FROM client_logs WHERE device_id = ? AND id NOT IN (
        SELECT id FROM client_logs WHERE device_id = ? ORDER BY received_at DESC LIMIT ?)''', [d.id, d.id, logsPerDevice]);
  }

  /// Resumen por dispositivo: quién, qué app, cuántos envíos y errores, y el último.
  List<Map<String, Object?>> clientLogDevices() => [
        for (final r in db.select('''
          SELECT l.device_id, d.name AS device, d.platform AS device_platform, u.username, COUNT(*) AS reports,
                 SUM(l.errors) AS errors, SUM(CASE WHEN l.seen_at IS NULL THEN l.errors ELSE 0 END) AS unseen,
                 MAX(l.received_at) AS last, (SELECT app_version FROM client_logs x
                   WHERE x.device_id = l.device_id ORDER BY received_at DESC LIMIT 1) AS app
          FROM client_logs l LEFT JOIN devices d ON d.id = l.device_id LEFT JOIN users u ON u.id = l.user_id
          GROUP BY l.device_id ORDER BY last DESC'''))
          {
            'deviceId': r['device_id'],
            'device': r['device'] ?? '',
            'platform': r['device_platform'] ?? '',
            'user': r['username'] ?? '',
            'app': r['app'] ?? '',
            'reports': r['reports'],
            'errors': r['errors'] ?? 0,
            'unseen': r['unseen'] ?? 0,
            'last': r['last'],
          },
      ];

  /// Los envíos de un dispositivo (o de todos), del más nuevo al más viejo.
  List<Map<String, Object?>> clientLogs({String? deviceId, int limit = 20}) => [
        for (final r in db.select(
            'SELECT * FROM client_logs ${deviceId == null ? '' : 'WHERE device_id = ? '}ORDER BY received_at DESC LIMIT ?',
            [?deviceId, limit]))
          {
            'id': r['id'],
            'deviceId': r['device_id'],
            'receivedAt': r['received_at'],
            'app': r['app_version'],
            'platform': r['platform'],
            'errors': r['errors'],
            'seen': r['seen_at'] != null,
            'lines': (r['lines'] as String).split('\n'),
          },
      ];

  void markLogsSeen(String deviceId) =>
      db.execute('UPDATE client_logs SET seen_at = ? WHERE device_id = ? AND seen_at IS NULL', [_now(), deviceId]);

  void deleteLogs(String deviceId) => db.execute('DELETE FROM client_logs WHERE device_id = ?', [deviceId]);

  // ───────────── Rendimiento de las apps («Medir el rendimiento») ─────────────

  /// Cuánto se guardan y cuántos resúmenes por dispositivo como mucho (uno cada 5 minutos: unas 48 h de medir).
  static const perfDays = 30, perfPerDevice = 600;

  /// Guarda los resúmenes (ya comprobados y en JSON) de un envío.
  void addPerfReports(Device d, {required String appVersion, required String platform, required List<String> reports}) {
    transaction(() {
      final now = _now();
      for (final r in reports) {
        db.execute(
            'INSERT INTO client_perf (id, user_id, device_id, received_at, app_version, platform, data) VALUES (?, ?, ?, ?, ?, ?, ?)',
            [newId(), d.userId, d.id, now, appVersion, platform, r]);
      }
      db.execute('DELETE FROM client_perf WHERE received_at < ?', [now - perfDays * 86400000]);
      db.execute('''
        DELETE FROM client_perf WHERE device_id = ? AND id NOT IN (
          SELECT id FROM client_perf WHERE device_id = ? ORDER BY received_at DESC, rowid DESC LIMIT ?)''', [d.id, d.id, perfPerDevice]);
    });
  }

  /// Por dispositivo: quién, qué app y sistema, cuántos resúmenes y el último.
  List<Map<String, Object?>> perfDevices() => [
        for (final r in db.select('''
          SELECT p.device_id, d.name AS device, u.username, COUNT(*) AS reports, MAX(p.received_at) AS last,
                 (SELECT app_version FROM client_perf x WHERE x.device_id = p.device_id ORDER BY received_at DESC LIMIT 1) AS app,
                 (SELECT platform FROM client_perf x WHERE x.device_id = p.device_id ORDER BY received_at DESC LIMIT 1) AS platform
          FROM client_perf p LEFT JOIN devices d ON d.id = p.device_id LEFT JOIN users u ON u.id = p.user_id
          GROUP BY p.device_id ORDER BY last DESC'''))
          {
            'deviceId': r['device_id'],
            'device': r['device'] ?? '',
            'user': r['username'] ?? '',
            'app': r['app'] ?? '',
            'platform': r['platform'] ?? '',
            'reports': r['reports'],
            'last': r['last'],
          },
      ];

  /// Los resúmenes de un dispositivo, del más nuevo al más viejo.
  List<Map<String, Object?>> perfReports(String deviceId, {int limit = 600}) => [
        for (final r in db.select(
            'SELECT received_at, app_version, platform, data FROM client_perf WHERE device_id = ? ORDER BY received_at DESC, rowid DESC LIMIT ?',
            [deviceId, limit]))
          {'receivedAt': r['received_at'], 'app': r['app_version'], 'platform': r['platform'], 'report': jsonDecode(r['data'] as String)},
      ];

  void deletePerf(String deviceId) => db.execute('DELETE FROM client_perf WHERE device_id = ?', [deviceId]);

  int unseenLogErrors() => db.select('SELECT COALESCE(SUM(errors), 0) AS n FROM client_logs WHERE seen_at IS NULL').first['n'] as int;

  // ───────────── Usuarios y dispositivos ─────────────

  int userCount() => db.select('SELECT COUNT(*) AS n FROM users').first['n'] as int;

  User _user(Row r) => User(r['id'] as String, r['username'] as String, r['display_name'] as String, (r['is_admin'] as int) == 1,
      r['disabled_at'] as int?, twoFactor: r['totp_secret'] != null, twoFactorSkipped: (r['totp_skipped'] as int? ?? 0) == 1);

  TwoFactor twoFactorOf(String userId) {
    final r = db.select('SELECT totp_secret, totp_pending, totp_last_step, recovery_codes FROM users WHERE id = ?', [userId]).firstOrNull;
    if (r == null) return const TwoFactor(null, null, 0, []);
    final codes = r['recovery_codes'] as String?;
    return TwoFactor(r['totp_secret'] as String?, r['totp_pending'] as String?, r['totp_last_step'] as int,
        codes == null ? const [] : (jsonDecode(codes) as List).cast<String>());
  }

  void setTotpPending(String userId, String? secret) => db.execute('UPDATE users SET totp_pending = ? WHERE id = ?', [secret, userId]);

  void enableTotp(String userId, String secret, int step, List<String> recoveryHashes) => db.execute(
      'UPDATE users SET totp_secret = ?, totp_pending = NULL, totp_last_step = ?, recovery_codes = ?, totp_skipped = 0 WHERE id = ?',
      [secret, step, jsonEncode(recoveryHashes), userId]);

  void disableTotp(String userId) => db.execute(
      'UPDATE users SET totp_secret = NULL, totp_pending = NULL, totp_last_step = 0, recovery_codes = NULL WHERE id = ?', [userId]);

  void setTotpLastStep(String userId, int step) => db.execute('UPDATE users SET totp_last_step = ? WHERE id = ?', [step, userId]);

  void setRecoveryHashes(String userId, List<String> hashes) =>
      db.execute('UPDATE users SET recovery_codes = ? WHERE id = ?', [jsonEncode(hashes), userId]);

  void setTotpSkipped(String userId, bool skipped) => db.execute('UPDATE users SET totp_skipped = ? WHERE id = ?', [skipped ? 1 : 0, userId]);

  User? userByName(String username) {
    final r = db.select('SELECT * FROM users WHERE username = ?', [username]);
    return r.isEmpty ? null : _user(r.first);
  }

  User? userById(String id) {
    final r = db.select('SELECT * FROM users WHERE id = ?', [id]);
    return r.isEmpty ? null : _user(r.first);
  }

  String? passwordHashOf(String userId) =>
      db.select('SELECT password_hash FROM users WHERE id = ?', [userId]).firstOrNull?['password_hash'] as String?;

  List<User> users() => [for (final r in db.select('SELECT * FROM users ORDER BY username')) _user(r)];

  /// [kdf]: sal y parámetros de la clave maestra (sin ellos, [passwordHash] es el de la contraseña: cuenta de antes).
  void addUser(String id, String username, String passwordHash,
          {bool admin = false, String displayName = '', ({Uint8List salt, Kdf kdf})? kdf}) =>
      db.execute(
          'INSERT INTO users (id, username, display_name, password_hash, is_admin, created_at, kdf) VALUES (?, ?, ?, ?, ?, ?, ?)',
          [id, username, displayName, passwordHash, admin ? 1 : 0, _now(), kdf == null ? null : _kdfJson(kdf.salt, kdf.kdf)]);

  /// Solo para cuentas de antes (hash de la contraseña): las de ahora van con [setCredential].
  void setPassword(String userId, String hash) => db.execute('UPDATE users SET password_hash = ?, kdf = NULL WHERE id = ?', [hash, userId]);

  static String _kdfJson(Uint8List salt, Kdf k) =>
      jsonEncode({'salt': base64.encode(salt), 'm': k.memoryKiB, 't': k.iterations, 'p': k.lanes});

  /// La credencial de una cuenta: el hash de su clave de entrar y con qué la saca de la contraseña.
  void setCredential(String userId, String hash, Uint8List salt, Kdf k) =>
      db.execute('UPDATE users SET password_hash = ?, kdf = ? WHERE id = ?', [hash, _kdfJson(salt, k), userId]);

  ({Uint8List salt, Kdf kdf})? kdfOf(String userId) {
    final raw = db.select('SELECT kdf FROM users WHERE id = ?', [userId]).firstOrNull?['kdf'] as String?;
    if (raw == null) return null;
    final m = jsonDecode(raw) as Map;
    return (salt: base64.decode(m['salt'] as String), kdf: Kdf(m['m'] as int, m['t'] as int, m['p'] as int));
  }

  /// Secreto del servidor para las sales de las cuentas que no existen o son de antes (se crea la primera vez).
  late final Uint8List kdfSecret = () {
    final r = db.select("SELECT value FROM meta WHERE key = 'kdf_secret'");
    if (r.isNotEmpty) return base64.decode(r.first['value'] as String);
    final v = randomBytes(32);
    db.execute("INSERT OR IGNORE INTO meta (key, value) VALUES ('kdf_secret', ?)", [base64.encode(v)]);
    return base64.decode(db.select("SELECT value FROM meta WHERE key = 'kdf_secret'").first['value'] as String);
  }();

  // ───────────── Claves del cifrado de extremo a extremo (envueltas: el servidor no las puede abrir) ─────────────

  String? userKeys(String userId) => db.select('SELECT data FROM user_keys WHERE user_id = ?', [userId]).firstOrNull?['data'] as String?;

  void setUserKeys(String userId, String data) => db.execute(
      'INSERT INTO user_keys (user_id, data, updated_at) VALUES (?, ?, ?) ON CONFLICT(user_id) DO UPDATE SET data = excluded.data, updated_at = excluded.updated_at',
      [userId, data, _now()]);

  void setUserPub(String userId, String data) => db.execute(
      'INSERT INTO user_pub (user_id, data, updated_at) VALUES (?, ?, ?) ON CONFLICT(user_id) DO UPDATE SET data = excluded.data, updated_at = excluded.updated_at',
      [userId, data, _now()]);

  /// Las claves públicas de quienes comparten alguna hucha con [userId] (y la suya).
  Map<String, String> pubsNear(String userId) => {
        for (final r in db.select('''
          SELECT DISTINCT p.user_id, p.data FROM user_pub p
          WHERE p.user_id = ? OR p.user_id IN (
            SELECT m2.user_id FROM members m1 JOIN members m2 ON m2.jar_id = m1.jar_id WHERE m1.user_id = ?)''', [userId, userId]))
          r['user_id'] as String: r['data'] as String,
      };

  String? jarKey(String jarId) => db.select('SELECT data FROM jar_keys WHERE jar_id = ?', [jarId]).firstOrNull?['data'] as String?;

  /// Cifrada: con clave (no con la marca de «dejar de cifrar», que también se guarda aquí para los dispositivos).
  bool isEncrypted(String jarId) =>
      db.select("SELECT 1 FROM jar_keys WHERE jar_id = ? AND json_extract(data, '\$.disabled') IS NOT 1", [jarId]).isNotEmpty;

  /// ¿Tiene [userId] alguna hucha cifrada?
  bool hasEncryptedJars(String userId) => db.select(
      "SELECT 1 FROM jar_keys k JOIN members m ON m.jar_id = k.jar_id WHERE m.user_id = ? AND json_extract(k.data, '\$.disabled') IS NOT 1 LIMIT 1",
      [userId]).isNotEmpty;

  /// Las claves de las huchas cifradas de las que es miembro [userId].
  Map<String, String> jarKeysOf(String userId) => {
        for (final r in db.select('SELECT k.jar_id, k.data FROM jar_keys k JOIN members m ON m.jar_id = k.jar_id WHERE m.user_id = ?', [userId]))
          r['jar_id'] as String: r['data'] as String,
      };

  Set<String> get encryptedJars => {for (final r in db.select('SELECT jar_id FROM jar_keys')) r['jar_id'] as String};

  void setJarKey(String jarId, String data, String userId) => db.execute(
      'INSERT INTO jar_keys (jar_id, data, set_by, updated_at) VALUES (?, ?, ?, ?) '
      'ON CONFLICT(jar_id) DO UPDATE SET data = excluded.data, set_by = excluded.set_by, updated_at = excluded.updated_at',
      [jarId, data, userId, _now()]);

  void deleteJarKey(String jarId) => db.execute('DELETE FROM jar_keys WHERE jar_id = ?', [jarId]);

  void setDisabled(String userId, bool disabled) {
    db.execute('UPDATE users SET disabled_at = ? WHERE id = ?', [disabled ? _now() : null, userId]);
    if (disabled) db.execute('UPDATE devices SET revoked_at = ? WHERE user_id = ? AND revoked_at IS NULL', [_now(), userId]);
  }

  void addDevice(String id, String userId, String tokenHash, String name, String platform) => db.execute(
      'INSERT INTO devices (id, user_id, name, platform, token_hash, created_at, last_seen_at) VALUES (?, ?, ?, ?, ?, ?, ?)',
      [id, userId, name, platform, tokenHash, _now(), _now()]);

  /// Dispositivo vigente con ese token (y su usuario activo).
  (Device, User)? deviceByToken(String tokenHash) {
    final r = db.select('''
      SELECT d.*, u.username, u.display_name, u.is_admin, u.disabled_at, u.totp_secret IS NOT NULL AS tf, u.totp_skipped
      FROM devices d JOIN users u ON u.id = d.user_id
      WHERE d.token_hash = ? AND d.revoked_at IS NULL AND u.disabled_at IS NULL''', [tokenHash]);
    if (r.isEmpty) return null;
    final x = r.first;
    return (
      Device(x['id'] as String, x['user_id'] as String, x['name'] as String, x['platform'] as String, x['created_at'] as int,
          x['last_seen_at'] as int?, x['revoked_at'] as int?),
      User(x['user_id'] as String, x['username'] as String, x['display_name'] as String, (x['is_admin'] as int) == 1, null,
          twoFactor: (x['tf'] as int) == 1, twoFactorSkipped: (x['totp_skipped'] as int) == 1),
    );
  }

  void touchDevice(String id) => db.execute('UPDATE devices SET last_seen_at = ? WHERE id = ?', [_now(), id]);

  /// Borra del todo un dispositivo con la sesión ya cerrada (y sus registros de errores). Devuelve si lo había.
  bool deleteRevokedDevice(String id) {
    final ok = db.select('SELECT 1 FROM devices WHERE id = ? AND revoked_at IS NOT NULL', [id]).isNotEmpty;
    if (ok) {
      transaction(() {
        db.execute('DELETE FROM client_logs WHERE device_id = ?', [id]);
        db.execute('DELETE FROM client_perf WHERE device_id = ?', [id]);
        db.execute('DELETE FROM devices WHERE id = ?', [id]);
      });
    }
    return ok;
  }

  /// Borra todos los dispositivos con la sesión cerrada de [userId]. Devuelve cuántos.
  int deleteRevokedDevicesOf(String userId) {
    final ids = [for (final r in db.select('SELECT id FROM devices WHERE user_id = ? AND revoked_at IS NOT NULL', [userId])) r['id'] as String];
    for (final id in ids) {
      deleteRevokedDevice(id);
    }
    return ids.length;
  }

  String adminAccent(String userId) =>
      (db.select('SELECT accent FROM admin_prefs WHERE user_id = ?', [userId]).firstOrNull?['accent'] as String?) ?? 'green';

  void setAdminAccent(String userId, String accent) => db.execute(
      'INSERT INTO admin_prefs (user_id, accent) VALUES (?, ?) ON CONFLICT(user_id) DO UPDATE SET accent = excluded.accent',
      [userId, accent]);

  void revokeDevice(String id) => db.execute('UPDATE devices SET revoked_at = ? WHERE id = ? AND revoked_at IS NULL', [_now(), id]);

  List<Device> devicesOf(String userId) => [
        for (final x in db.select('SELECT * FROM devices WHERE user_id = ? ORDER BY created_at', [userId]))
          Device(x['id'] as String, x['user_id'] as String, x['name'] as String, x['platform'] as String, x['created_at'] as int,
              x['last_seen_at'] as int?, x['revoked_at'] as int?),
      ];

  // ───────────── Huchas y miembros ─────────────

  /// Rol del usuario en la hucha (null si no es miembro). Y si la hucha tiene algún miembro.
  ({String? role, bool exists}) roleIn(String jarId, String userId) {
    final rows = db.select('SELECT user_id, role FROM members WHERE jar_id = ?', [jarId]);
    final mine = rows.where((r) => r['user_id'] == userId).firstOrNull;
    return (role: mine?['role'] as String?, exists: rows.isNotEmpty);
  }

  void addMember(String jarId, String userId, String role) =>
      db.execute('INSERT OR REPLACE INTO members (jar_id, user_id, role, created_at) VALUES (?, ?, ?, ?)', [jarId, userId, role, _now()]);

  void removeMember(String jarId, String userId) => db.execute('DELETE FROM members WHERE jar_id = ? AND user_id = ?', [jarId, userId]);

  void setRole(String jarId, String userId, String role) =>
      db.execute('UPDATE members SET role = ? WHERE jar_id = ? AND user_id = ?', [role, jarId, userId]);

  /// Pasa la propiedad: el nuevo pasa a propietario y el anterior a editor (una hucha tiene un solo propietario).
  void transferOwner(String jarId, String newOwner) => transaction(() {
        db.execute("UPDATE members SET role = 'editor' WHERE jar_id = ? AND role = 'owner'", [jarId]);
        db.execute("UPDATE members SET role = 'owner' WHERE jar_id = ? AND user_id = ?", [jarId, newOwner]);
      });

  /// Miembros de una hucha (propietario primero, luego por antigüedad).
  List<({String userId, String username, String displayName, String role, int since})> membersOf(String jarId) => [
        for (final r in db.select('''
          SELECT m.user_id, m.role, m.created_at, u.username, u.display_name FROM members m JOIN users u ON u.id = m.user_id
          WHERE m.jar_id = ? ORDER BY CASE m.role WHEN 'owner' THEN 0 ELSE 1 END, m.created_at''', [jarId]))
          (
            userId: r['user_id'] as String,
            username: r['username'] as String,
            displayName: r['display_name'] as String,
            role: r['role'] as String,
            since: r['created_at'] as int,
          ),
      ];

  /// Nombre de la hucha, de su propia fila (el servidor no conoce las tablas, pero el nombre está en el documento).
  String jarName(String jarId) {
    final r = _selRow.select([Scope.jar(jarId), 'jars', jarId]);
    if (r.isEmpty) return '';
    final d = jsonDecode(r.first['data'] as String);
    // Cifrada: el nombre tampoco se ve.
    return d is Map && d['name'] is String && !E2e.isSealed(d['name']) ? d['name'] as String : '';
  }

  /// Todas las huchas con algún miembro: nombre, filas, último cambio y si está borrada en la app.
  List<({String jarId, String name, int rows, int? lastChange, bool deleted, bool encrypted})> jars() {
    final stats = {
      for (final r in db.select("SELECT scope, COUNT(*) AS n, MAX(updated_at) AS last FROM rows WHERE scope LIKE 'j:%' GROUP BY scope"))
        Scope.idOf(r['scope'] as String): (r['n'] as int, r['last'] as int?),
    };
    return [
      for (final r in db.select('SELECT DISTINCT jar_id FROM members ORDER BY jar_id'))
        () {
          final id = r['jar_id'] as String;
          final row = _selRow.select([Scope.jar(id), 'jars', id]);
          final data = row.isEmpty ? null : jsonDecode(row.first['data'] as String) as Map;
          final name = data?['name'];
          return (
            jarId: id,
            name: name is String && !E2e.isSealed(name) ? name : '',
            rows: stats[id]?.$1 ?? 0,
            lastChange: stats[id]?.$2,
            deleted: data?['deleted_at'] != null,
            encrypted: isEncrypted(id),
          );
        }(),
    ];
  }

  /// Borra la hucha del servidor: sus miembros, sus filas y sus invitaciones. Desaparece de todos los dispositivos.
  void deleteJar(String jarId) => transaction(() {
        db.execute('DELETE FROM members WHERE jar_id = ?', [jarId]);
        db.execute('DELETE FROM rows WHERE scope = ?', [Scope.jar(jarId)]);
        db.execute('DELETE FROM jar_keys WHERE jar_id = ?', [jarId]);
        db.execute('UPDATE invites SET cancelled_at = ? WHERE jar_id = ? AND used_at IS NULL AND cancelled_at IS NULL', [_now(), jarId]);
      });

  /// Qué pasaría al borrar a un usuario: huchas compartidas que hay que pasar a otro y huchas solo suyas que se borran.
  ({List<String> sharedOwned, List<String> soloOwned}) userImpact(String userId) {
    final shared = <String>[], solo = <String>[];
    for (final j in jarsOf(userId).where((j) => j.role == 'owner')) {
      (membersOf(j.jarId).length > 1 ? shared : solo).add(j.jarId);
    }
    return (sharedOwned: shared, soloOwned: solo);
  }

  /// Borra un usuario: [newOwners] dice a quién pasa cada hucha compartida suya (si falta, al editor más antiguo, o al
  /// miembro más antiguo); las huchas solo suyas se borran. Sus dispositivos, filas personales y errores, también.
  void deleteUser(String userId, {Map<String, String> newOwners = const {}}) {
    final impact = userImpact(userId);
    transaction(() {
      for (final jar in impact.sharedOwned) {
        final others = membersOf(jar).where((m) => m.userId != userId).toList();
        final chosen = newOwners[jar];
        final target = others.where((m) => m.userId == chosen).firstOrNull ??
            others.where((m) => m.role == 'editor').firstOrNull ??
            others.first;
        db.execute("UPDATE members SET role = 'owner' WHERE jar_id = ? AND user_id = ?", [jar, target.userId]);
      }
      for (final jar in impact.soloOwned) {
        db.execute('DELETE FROM members WHERE jar_id = ?', [jar]);
        db.execute('DELETE FROM rows WHERE scope = ?', [Scope.jar(jar)]);
        db.execute('DELETE FROM jar_keys WHERE jar_id = ?', [jar]);
      }
      db.execute('DELETE FROM members WHERE user_id = ?', [userId]);
      db.execute('DELETE FROM rows WHERE scope = ?', [Scope.user(userId)]);
      db.execute('DELETE FROM devices WHERE user_id = ?', [userId]);
      db.execute('DELETE FROM client_logs WHERE user_id = ?', [userId]);
      db.execute('DELETE FROM client_perf WHERE user_id = ?', [userId]);
      db.execute('DELETE FROM user_keys WHERE user_id = ?', [userId]);
      db.execute('DELETE FROM user_pub WHERE user_id = ?', [userId]);
      db.execute('DELETE FROM admin_sessions WHERE user_id = ?', [userId]);
      db.execute('DELETE FROM users WHERE id = ?', [userId]);
    });
  }

  int adminCount() => db.select('SELECT COUNT(*) AS n FROM users WHERE is_admin = 1 AND disabled_at IS NULL').first['n'] as int;

  void setAdmin(String userId, bool admin) => db.execute('UPDATE users SET is_admin = ? WHERE id = ?', [admin ? 1 : 0, userId]);

  void renameUser(String userId, {String? username, String? displayName}) {
    if (username != null) db.execute('UPDATE users SET username = ? WHERE id = ?', [username, userId]);
    if (displayName != null) db.execute('UPDATE users SET display_name = ? WHERE id = ?', [displayName, userId]);
  }

  List<({String jarId, String role})> jarsOf(String userId) => [
        for (final r in db.select('SELECT jar_id, role FROM members WHERE user_id = ? ORDER BY created_at', [userId]))
          (jarId: r['jar_id'] as String, role: r['role'] as String),
      ];

  // ───────────── Filas sincronizadas ─────────────

  SyncRow? row(String scope, String table, String id) {
    final r = _selRow.select([scope, table, id]);
    if (r.isEmpty) return null;
    return _syncRow(r.first['data'] as String, r.first['clock'] as String);
  }

  static SyncRow _syncRow(String data, String clock) {
    final d = (jsonDecode(data) as Map).cast<String, Object?>();
    return SyncRow(d, unpackClock(clock, d.keys));
  }

  int nextSeq() {
    if (!db.autocommit) {
      _txSeq ??= int.parse(db.select("SELECT value FROM meta WHERE key = 'seq'").first['value'] as String);
      _seqDirty = true;
      return _txSeq = _txSeq! + 1;
    }
    db.execute("UPDATE meta SET value = CAST(value AS INTEGER) + 1 WHERE key = 'seq'");
    return int.parse(db.select("SELECT value FROM meta WHERE key = 'seq'").first['value'] as String);
  }

  void putRow(String scope, String table, String id, SyncRow row, int seq) =>
      _putRow.execute([scope, table, id, jsonEncode(row.data), packClock(row.clock), seq, _now()]);

  /// Cambios de un alcance posteriores a [since], en orden.
  List<SyncChange> changesSince(String scope, int since, int limit) => [
        for (final r in _since.select([scope, since, limit]))
          SyncChange(
            scope: scope,
            table: r['tbl'] as String,
            id: r['id'] as String,
            row: _syncRow(r['data'] as String, r['clock'] as String),
            seq: r['seq'] as int,
          ),
      ];

  /// Como [changesSince], pero sin pasar de [maxBytes] (aprox., lo guardado de cada fila; al menos una fila) ni de
  /// [limit] filas. `more`: quedan más.
  ({List<SyncChange> changes, int bytes, bool more}) changesPage(String scope, int since, int limit, int maxBytes) {
    final out = <SyncChange>[];
    var bytes = 0, more = false;
    for (final r in _since.select([scope, since, limit + 1])) {
      if (out.length >= limit) {
        more = true;
        break;
      }
      final data = r['data'] as String, clock = r['clock'] as String;
      final size = data.length + clock.length + 100;
      if (out.isNotEmpty && bytes + size > maxBytes) {
        more = true;
        break;
      }
      bytes += size;
      out.add(SyncChange(scope: scope, table: r['tbl'] as String, id: r['id'] as String, row: _syncRow(data, clock), seq: r['seq'] as int));
    }
    return (changes: out, bytes: bytes, more: more);
  }

  /// Huchas de las que [userId] es propietario.
  int ownedJars(String userId) =>
      db.select("SELECT COUNT(*) AS n FROM members WHERE user_id = ? AND role = 'owner'", [userId]).first['n'] as int;

  /// Dispositivos con sesión abierta de [userId].
  int activeDevices(String userId) =>
      db.select('SELECT COUNT(*) AS n FROM devices WHERE user_id = ? AND revoked_at IS NULL', [userId]).first['n'] as int;

  /// Cierra la sesión del dispositivo de [userId] que lleva más tiempo sin conectarse.
  void revokeOldestDevice(String userId) => db.execute('''
      UPDATE devices SET revoked_at = ? WHERE id = (
        SELECT id FROM devices WHERE user_id = ? AND revoked_at IS NULL ORDER BY COALESCE(last_seen_at, created_at) LIMIT 1)''',
      [_now(), userId]);

  /// Cierra todas las sesiones de [userId] (dispositivos y panel), salvo el dispositivo [exceptDevice] y la sesión del
  /// panel [exceptAdminSession] (hash). Al cambiar la contraseña.
  void revokeSessionsOf(String userId, {String? exceptDevice, String? exceptAdminSession}) {
    db.execute('UPDATE devices SET revoked_at = ? WHERE user_id = ? AND revoked_at IS NULL AND id IS NOT ?',
        [_now(), userId, exceptDevice]);
    db.execute('DELETE FROM admin_sessions WHERE user_id = ? AND token_hash IS NOT ?', [userId, exceptAdminSession]);
  }

  int rowCount() => db.select('SELECT COUNT(*) AS n FROM rows').first['n'] as int;

  /// Filas de un alcance (usa el índice de la clave primaria).
  int scopeRowCount(String scope) => db.select('SELECT COUNT(*) AS n FROM rows WHERE scope = ?', [scope]).first['n'] as int;

  /// Espacio libre dentro del fichero (tras borrar filas): se recupera compactando.
  int reclaimableBytes() {
    final free = db.select('PRAGMA freelist_count').first.values.first as int;
    final page = db.select('PRAGMA page_size').first.values.first as int;
    return free * page;
  }

  /// Compacta la base (VACUUM) para que el fichero encoja tras borrar mucho. Devuelve los bytes recuperados.
  int compact() {
    final before = reclaimableBytes();
    db.execute('VACUUM');
    db.execute('PRAGMA wal_checkpoint(TRUNCATE)');
    return before;
  }

  /// Copia coherente del fichero (aunque se esté usando).
  void backupTo(String path) {
    final f = File(path);
    if (f.existsSync()) f.deleteSync();
    db.execute('VACUUM INTO ?', [path]);
  }

  // ───────────── Invitaciones ─────────────

  /// Código legible de 8 caracteres (sin 0/O ni 1/I/L para que no se confundan al dictarlo).
  static String newInviteCode() {
    const abc = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
    final b = randomBytes(8);
    return String.fromCharCodes([for (final x in b) abc.codeUnitAt(x % abc.length)]);
  }

  ({String code, int expiresAt}) createInvite({required String kind, String? jarId, String? role, required String createdBy, required Duration valid}) {
    final code = newInviteCode();
    final exp = _now() + valid.inMilliseconds;
    db.execute('INSERT INTO invites (code, kind, jar_id, role, created_by, created_at, expires_at) VALUES (?, ?, ?, ?, ?, ?, ?)',
        [code, kind, jarId, role, createdBy, _now(), exp]);
    return (code: code, expiresAt: exp);
  }

  /// Invitaciones vigentes creadas por [userId].
  int activeInvites(String userId) => db.select(
      'SELECT COUNT(*) AS n FROM invites WHERE created_by = ? AND used_at IS NULL AND cancelled_at IS NULL AND expires_at > ?',
      [userId, _now()]).first['n'] as int;

  /// Una invitación vigente (sin usar, sin anular y sin caducar).
  ({String code, String kind, String? jarId, String? role, String createdBy})? validInvite(String code) {
    final r = db.select('SELECT * FROM invites WHERE code = ? AND used_at IS NULL AND cancelled_at IS NULL AND expires_at > ?',
        [code.trim().toUpperCase().replaceAll(RegExp(r'[\s-]'), ''), _now()]);
    if (r.isEmpty) return null;
    final x = r.first;
    return (code: x['code'] as String, kind: x['kind'] as String, jarId: x['jar_id'] as String?, role: x['role'] as String?,
        createdBy: x['created_by'] as String);
  }

  void useInvite(String code, String userId) =>
      db.execute('UPDATE invites SET used_by = ?, used_at = ? WHERE code = ?', [userId, _now(), code]);

  void cancelInvite(String code) => db.execute('UPDATE invites SET cancelled_at = ? WHERE code = ? AND used_at IS NULL', [_now(), code]);

  List<Map<String, Object?>> invites({String? jarId, int limit = 200}) => [
        for (final r in db.select('''
          SELECT i.*, c.username AS creator, u.username AS user FROM invites i
          LEFT JOIN users c ON c.id = i.created_by LEFT JOIN users u ON u.id = i.used_by
          ${jarId == null ? '' : 'WHERE i.jar_id = ?'} ORDER BY i.created_at DESC LIMIT ?''', [?jarId, limit]))
          {
            'code': r['code'],
            'kind': r['kind'],
            'jarId': r['jar_id'],
            'jarName': r['jar_id'] == null ? null : jarName(r['jar_id'] as String),
            'role': r['role'],
            'createdBy': r['creator'] ?? '',
            'createdAt': r['created_at'],
            'expiresAt': r['expires_at'],
            'usedBy': r['user'],
            'usedAt': r['used_at'],
            'state': r['used_at'] != null
                ? 'used'
                : r['cancelled_at'] != null
                    ? 'cancelled'
                    : (r['expires_at'] as int) <= _now()
                        ? 'expired'
                        : 'active',
          },
      ];

  // ───────────── Sesiones del panel ─────────────

  void addAdminSession(String tokenHash, String userId, Duration valid) {
    db.execute('DELETE FROM admin_sessions WHERE expires_at < ?', [_now()]);
    db.execute('INSERT INTO admin_sessions (token_hash, user_id, created_at, expires_at) VALUES (?, ?, ?, ?)',
        [tokenHash, userId, _now(), _now() + valid.inMilliseconds]);
  }

  /// El administrador de esa sesión, si sigue vigente y sigue siendo administrador activo.
  User? adminBySession(String tokenHash) {
    final r = db.select('''
      SELECT u.* FROM admin_sessions s JOIN users u ON u.id = s.user_id
      WHERE s.token_hash = ? AND s.expires_at > ? AND u.is_admin = 1 AND u.disabled_at IS NULL''', [tokenHash, _now()]);
    return r.isEmpty ? null : _user(r.first);
  }

  void removeAdminSession(String tokenHash) => db.execute('DELETE FROM admin_sessions WHERE token_hash = ?', [tokenHash]);

  // ───────────── Registro de administración ─────────────

  static const maxAudit = 20000;

  void audit(String? userId, String action, {String target = '', String detail = ''}) {
    db.execute('INSERT INTO admin_audit (id, at, user_id, action, target, detail) VALUES (?, ?, ?, ?, ?, ?)',
        [newId(), _now(), userId, action, target, detail]);
    db.execute('DELETE FROM admin_audit WHERE at < ?', [_now() - 365 * 86400000]);
    // Y como mucho las últimas [maxAudit] entradas.
    db.execute('DELETE FROM admin_audit WHERE rowid <= (SELECT rowid FROM admin_audit ORDER BY rowid DESC LIMIT 1 OFFSET ?)', [maxAudit]);
  }

  List<Map<String, Object?>> auditLog({int limit = 200}) => [
        for (final r in db.select('''
          SELECT a.*, u.username FROM admin_audit a LEFT JOIN users u ON u.id = a.user_id ORDER BY a.at DESC LIMIT ?''', [limit]))
          {'at': r['at'], 'user': r['username'] ?? '', 'action': r['action'], 'target': r['target'], 'detail': r['detail']},
      ];

  // ───────────── Ajustes guardados ─────────────

  String? setting(String key) => db.select('SELECT value FROM settings WHERE key = ?', [key]).firstOrNull?['value'] as String?;

  void setSetting(String key, String? value) => value == null
      ? db.execute('DELETE FROM settings WHERE key = ?', [key])
      : db.execute('INSERT OR REPLACE INTO settings (key, value) VALUES (?, ?)', [key, value]);

  // ───────────── Recuperar una copia en caliente ─────────────

  /// Tablas que no vuelven atrás al recuperar una copia: la configuración, las sesiones del panel y su registro.
  static const _keepOnRestore = {'settings', 'admin_sessions', 'admin_audit', 'admin_prefs'};

  /// Pone el contenido de la copia [path] (ya comprobada y al día con el esquema) en la base abierta, en una sola
  /// transacción. Conserva el identificador del servidor y lo de [_keepOnRestore]; época nueva.
  void restoreFrom(String path) {
    final id = serverId;
    db.execute('ATTACH DATABASE ? AS r', [path]);
    try {
      transaction(() {
        final tables = [
          for (final r in db.select("SELECT name FROM main.sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'"))
            r['name'] as String,
        ].where((n) => !_keepOnRestore.contains(n));
        for (final tb in tables) {
          db.execute('DELETE FROM main."$tb"');
          db.execute('INSERT INTO main."$tb" SELECT * FROM r."$tb"');
        }
        db.execute("INSERT OR REPLACE INTO meta (key, value) VALUES ('server_id', ?)", [id]);
        db.execute("INSERT OR REPLACE INTO meta (key, value) VALUES ('epoch', ?)", [newId()]);
      });
    } finally {
      db.execute('DETACH DATABASE r');
    }
  }

  static int _now() => DateTime.now().millisecondsSinceEpoch;
}
