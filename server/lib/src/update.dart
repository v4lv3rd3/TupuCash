import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:basic_utils/basic_utils.dart';
import 'package:pointycastle/export.dart' show SHA256Digest;

import 'version.dart';

/// Dónde se publican las versiones (lista pública de GitHub).
const updateRepo = 'v4lv3rd3/TupuCash';

/// Clave pública con la que se firman las versiones (`SHA256SUMS.txt.sig`, ECDSA P-256 con SHA-256). El instalador
/// automático solo instala lo firmado con su pareja privada: ni quien controle este servidor ni quien controle la
/// cuenta de GitHub puede colarle otra cosa.
const releasePublicKey = '''-----BEGIN PUBLIC KEY-----
MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAELZK9UeuDMFCXYF+GA3Xx8guzZ4La
4K6Kb5ANHcFrx7i1va2WsKn03XLHf0XkRkRoc0wdVYWXYhCSlQ281mMOIQ==
-----END PUBLIC KEY-----''';

/// Fichero que el servidor (sin privilegios) crea para pedir la actualización; lo vigila `tupucash-update.path`.
const updateRequestName = 'update-request';

/// Carpeta del actualizador (de root, legible por el servidor): su estado y su espacio de trabajo.
const updateStateDir = '/var/lib/tupucash-update';

/// Compara versiones `0.9.7`, `0.9.5.1`, `v1.0.0`: negativo si [a] < [b].
int compareVersions(String a, String b) {
  List<int> parts(String v) => [for (final p in v.replaceFirst(RegExp('^v'), '').split('.')) int.tryParse(p) ?? 0];
  final x = parts(a), y = parts(b);
  for (var i = 0; i < (x.length > y.length ? x.length : y.length); i++) {
    final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
    if (d != 0) return d;
  }
  return 0;
}

final _versionRe = RegExp(r'^v?\d{1,4}(\.\d{1,4}){2,3}$');

/// Descarga con tope (bytes ya descomprimidos) y tiempo máximo.
typedef Fetch = Future<Uint8List> Function(Uri url, int max);

Future<Uint8List> httpFetch(Uri url, int max) async {
  if (url.scheme != 'https') throw const HttpException('solo https');
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 15)
    ..userAgent = 'TupuCash-server/$serverVersion';
  try {
    final rq = await client.getUrl(url).timeout(const Duration(seconds: 20));
    rq.headers.set('accept', 'application/vnd.github+json, application/octet-stream');
    final rs = await rq.close().timeout(const Duration(seconds: 30));
    if (rs.statusCode != 200) throw HttpException('HTTP ${rs.statusCode}', uri: url);
    final b = BytesBuilder(copy: false);
    await for (final c in rs.timeout(const Duration(minutes: 5))) {
      b.add(c);
      if (b.length > max) throw HttpException('demasiado grande', uri: url);
    }
    return b.takeBytes();
  } finally {
    client.close(force: true);
  }
}

/// La última versión publicada, según GitHub.
class LatestRelease {
  final String version, notes, url;
  final Map<String, String> assets; // nombre → URL de descarga
  const LatestRelease(this.version, this.notes, this.url, this.assets);

  static Future<LatestRelease> fetch(Fetch fetch) async {
    final raw = await fetch(Uri.parse('https://api.github.com/repos/$updateRepo/releases/latest'), 2 * 1024 * 1024);
    final j = jsonDecode(utf8.decode(raw)) as Map<String, dynamic>;
    final tag = j['tag_name'] as String? ?? '';
    if (!_versionRe.hasMatch(tag)) throw FormatException('Versión no válida: $tag');
    final body = j['body'] as String? ?? '';
    return LatestRelease(
      tag.replaceFirst('v', ''),
      body.length > 20000 ? body.substring(0, 20000) : body,
      // El enlace se abre desde el panel: solo una página de GitHub.
      (j['html_url'] is String && (j['html_url'] as String).startsWith('https://github.com/'))
          ? j['html_url'] as String
          : 'https://github.com/$updateRepo/releases',
      {
        for (final a in (j['assets'] as List? ?? const []))
          if (a is Map && a['name'] is String && a['browser_download_url'] is String)
            a['name'] as String: a['browser_download_url'] as String,
      },
    );
  }
}

/// Comprobar si hay versión nueva (en el servidor, sin privilegios) y pedir que se instale.
class UpdateChecker {
  final String dataDir;
  final Fetch fetch;
  final bool Function() enabled;
  final String stateDir;
  LatestRelease? latest;
  DateTime? checkedAt;
  String? error;
  Timer? _timer;

  UpdateChecker({required this.dataDir, required this.enabled, Fetch? fetch, this.stateDir = updateStateDir})
      : fetch = fetch ?? httpFetch;

  /// Con el servicio de systemd instalado por `install.sh` (no en Docker ni a mano).
  bool get canSelfUpdate =>
      Platform.environment['TUPUCASH_SELF_UPDATE'] == '1' && !inDocker && Directory(stateDir).existsSync();

  static bool get inDocker => File('/.dockerenv').existsSync() || Platform.environment['TUPUCASH_DOCKER'] == '1';

  bool get available => latest != null && compareVersions(latest!.version, serverVersion) > 0;

  Future<void> check() async {
    try {
      latest = await LatestRelease.fetch(fetch);
      error = null;
    } catch (e) {
      error = '$e';
    }
    checkedAt = DateTime.now();
  }

  /// Una vez al día (si está activado), empezando al poco de arrancar.
  void schedule() {
    _timer?.cancel();
    Future<void> tick() async {
      if (enabled()) await check();
    }

    _timer = Timer(const Duration(minutes: 1), () {
      tick();
      _timer = Timer.periodic(const Duration(hours: 24), (_) => tick());
    });
  }

  void cancel() => _timer?.cancel();

  /// Lo último que hizo el actualizador (lo escribe él, como root).
  Map<String, dynamic>? get status {
    final f = File('$stateDir/status.json');
    try {
      if (!f.existsSync() || f.lengthSync() > 64 * 1024) return null;
      return (jsonDecode(f.readAsStringSync()) as Map).cast<String, dynamic>();
    } catch (_) {
      return null;
    }
  }

  /// Pide la actualización: crea el fichero que vigila systemd. No lleva nada dentro (el actualizador instala siempre
  /// la última versión firmada, y solo si es más nueva): quien pudiera escribirlo no puede elegir qué se instala.
  void request() {
    final f = File('$dataDir/$updateRequestName');
    if (!f.existsSync()) f.writeAsStringSync('');
  }

  Map<String, Object?> toJson() => {
        'current': serverVersion,
        'latest': latest?.version,
        'available': available,
        'notes': available ? latest!.notes : null,
        'url': latest?.url,
        'checkedAt': checkedAt?.millisecondsSinceEpoch,
        'error': error,
        'enabled': enabled(),
        'selfUpdate': canSelfUpdate,
        'docker': inDocker,
        'status': status,
        'pending': File('$dataDir/$updateRequestName').existsSync(),
      };
}

/// Comprueba la firma de `SHA256SUMS.txt` con [publicKeyPem].
bool verifySums(Uint8List sums, Uint8List signatureDer, {String publicKeyPem = releasePublicKey}) {
  try {
    final key = CryptoUtils.ecPublicKeyFromPem(publicKeyPem);
    final sig = CryptoUtils.ecSignatureFromDerBytes(signatureDer);
    return CryptoUtils.ecVerify(key, sums, sig, algorithm: 'SHA-256/ECDSA');
  } catch (_) {
    return false;
  }
}

String sha256Hex(Uint8List data) => SHA256Digest().process(data).map((b) => b.toRadixString(16).padLeft(2, '0')).join();

/// El actualizador (como root, lo lanza `tupucash-update.service`): baja la última versión de GitHub, comprueba la
/// firma y el SHA-256 del paquete, y la instala con su `install.sh`. Nunca instala una versión igual o más vieja que la
/// que hay.
class SelfUpdater {
  final Fetch fetch;
  final String stateDir, publicKeyPem, current, arch;

  /// Ejecuta el instalador del paquete descomprimido en [dir]; devuelve el código de salida.
  final Future<int> Function(String dir) install;
  SelfUpdater({
    Fetch? fetch,
    this.stateDir = updateStateDir,
    this.publicKeyPem = releasePublicKey,
    this.current = serverVersion,
    String? arch,
    Future<int> Function(String dir)? install,
  })  : fetch = fetch ?? httpFetch,
        arch = arch ?? (Platform.version.contains('arm64') ? 'arm64' : 'x64'),
        install = install ?? _runInstall;

  static Future<int> _runInstall(String dir) async {
    final p = await Process.start('sh', ['$dir/install.sh'], workingDirectory: dir, mode: ProcessStartMode.inheritStdio);
    return p.exitCode;
  }

  void _status(String state, {String? to, String? message}) {
    Directory(stateDir).createSync(recursive: true);
    final f = File('$stateDir/status.json');
    final tmp = File('$stateDir/.status.tmp');
    tmp.writeAsStringSync(jsonEncode({
      'state': state,
      'from': current,
      'to': ?to,
      'message': ?message,
      'at': DateTime.now().millisecondsSinceEpoch,
    }));
    tmp.renameSync(f.path);
  }

  /// Devuelve la versión instalada, o null si no había nada que hacer. Lanza si algo no cuadra (y lo deja en el estado).
  Future<String?> run() async {
    _status('checking');
    try {
      final rel = await LatestRelease.fetch(fetch);
      if (compareVersions(rel.version, current) <= 0) {
        _status('up_to_date', to: rel.version);
        return null;
      }
      final name = 'tupucash-server-${rel.version}-linux-$arch.tar.gz';
      // Solo de las descargas de las versiones del proyecto en GitHub (nada de direcciones que vengan en la respuesta).
      String url(String n) {
        final u = rel.assets[n] ?? (throw StateError('La versión ${rel.version} no trae $n'));
        if (!u.startsWith('https://github.com/$updateRepo/releases/download/')) {
          throw StateError('Descarga fuera de las versiones del proyecto: no se instala');
        }
        return u;
      }
      final sums = await fetch(Uri.parse(url('SHA256SUMS.txt')), 64 * 1024);
      final sig = await fetch(Uri.parse(url('SHA256SUMS.txt.sig')), 4 * 1024);
      if (!verifySums(sums, sig, publicKeyPem: publicKeyPem)) {
        throw StateError('La firma de la versión ${rel.version} no es la del proyecto: no se instala');
      }
      final want = RegExp('^([0-9a-f]{64})\\s+\\*?${RegExp.escape(name)}\$', multiLine: true).firstMatch(utf8.decode(sums))?.group(1);
      if (want == null) throw StateError('SHA256SUMS.txt no incluye $name');
      _status('downloading', to: rel.version);
      final tar = await fetch(Uri.parse(url(name)), 300 * 1024 * 1024);
      if (sha256Hex(tar) != want) throw StateError('El paquete descargado no coincide con su SHA-256: no se instala');
      final work = Directory('$stateDir/work');
      if (work.existsSync()) work.deleteSync(recursive: true);
      work.createSync(recursive: true);
      Process.runSync('chmod', ['700', work.path]);
      final file = File('${work.path}/$name')..writeAsBytesSync(tar);
      final x = Process.runSync('tar', ['-xzf', file.path, '-C', work.path, '--no-same-owner']);
      if (x.exitCode != 0) throw StateError('No se pudo descomprimir: ${x.stderr}');
      final dir = '${work.path}/${name.replaceAll('.tar.gz', '')}';
      if (!File('$dir/install.sh').existsSync()) throw StateError('El paquete no trae install.sh');
      _status('installing', to: rel.version);
      final code = await install(dir);
      if (code != 0) throw StateError('install.sh terminó con el código $code');
      work.deleteSync(recursive: true);
      _status('done', to: rel.version);
      return rel.version;
    } catch (e) {
      _status('error', message: '$e'.replaceFirst('Bad state: ', ''));
      rethrow;
    }
  }
}
