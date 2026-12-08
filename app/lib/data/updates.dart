import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:pointycastle/digests/sha256.dart';

import 'net.dart';
import 'repository.dart';

/// Versión de esta compilación (la misma que `pubspec.yaml`; un test comprueba que coinciden).
const appVersion = '0.9.9.1';

/// Repositorio público donde se publican las versiones (GitHub Releases con las APK).
const updateRepo = 'v4lv3rd3/TupuCash';

/// Una versión publicada.
class AppRelease {
  final String version; // «0.8.8» (sin la «v» de la etiqueta)
  final String notes;
  final String pageUrl;
  final List<Apk> apks;

  /// Fichero con los SHA-256 de las APK («SHA256SUMS.txt»), por si la API no da el de cada una.
  final String? sumsUrl;
  const AppRelease({required this.version, required this.notes, required this.pageUrl, required this.apks, this.sumsUrl});

  /// La APK para este móvil: la de arm64 si el procesador lo es; si no, la universal.
  Apk? apkFor(List<String> abis) {
    final arm64 = abis.any((a) => a.contains('arm64'));
    return apks.where((a) => arm64 && a.name.contains('arm64')).firstOrNull ??
        apks.where((a) => a.name.contains('universal')).firstOrNull ??
        apks.firstOrNull;
  }

  static AppRelease? fromGitHub(Map<String, dynamic> j) {
    final tag = (j['tag_name'] as String?)?.trim();
    if (tag == null || tag.isEmpty || j['draft'] == true || j['prerelease'] == true) return null;
    return AppRelease(
      version: tag.startsWith('v') ? tag.substring(1) : tag,
      notes: (j['body'] as String?) ?? '',
      pageUrl: (j['html_url'] as String?) ?? 'https://github.com/$updateRepo/releases',
      apks: [
        for (final a in (j['assets'] as List? ?? const []).cast<Map>())
          if ((a['name'] as String? ?? '').endsWith('.apk'))
            (
              name: a['name'] as String,
              url: a['browser_download_url'] as String,
              size: (a['size'] as num?)?.toInt() ?? 0,
              // GitHub da el SHA-256 de cada fichero publicado («sha256:…»).
              sha256: (a['digest'] as String?)?.startsWith('sha256:') == true ? (a['digest'] as String).substring(7).toLowerCase() : null,
            ),
      ],
      sumsUrl: [
        for (final a in (j['assets'] as List? ?? const []).cast<Map>())
          if (a['name'] == 'SHA256SUMS.txt') a['browser_download_url'] as String,
      ].firstOrNull,
    );
  }
}

/// Una APK publicada: nombre, enlace, tamaño y su SHA-256 (si se conoce).
typedef Apk = ({String name, String url, int size, String? sha256});

/// «hash  nombre» por línea (formato de `sha256sum`) → nombre: hash.
Map<String, String> parseSha256Sums(String text) => {
      for (final m in RegExp(r'^([0-9a-fA-F]{64})\s+\*?(\S+)\s*$', multiLine: true).allMatches(text)) m.group(2)!: m.group(1)!.toLowerCase(),
    };

/// SHA-256 de un fichero, en hexadecimal.
Future<String> sha256OfFile(File f) async {
  final d = SHA256Digest();
  await for (final chunk in f.openRead()) {
    final b = chunk is Uint8List ? chunk : Uint8List.fromList(chunk);
    d.update(b, 0, b.length);
  }
  final out = Uint8List(d.digestSize);
  d.doFinal(out, 0);
  return out.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
}

/// La descarga no coincide con lo publicado (tamaño o SHA-256): no se instala.
class UpdateIntegrityException implements Exception {
  final String reason;
  const UpdateIntegrityException(this.reason);
  @override
  String toString() => 'UpdateIntegrityException($reason)';
}

/// Compara versiones «1.2.3», «1.2.3.4» (arreglos) y «1.2.3+4»: negativo si a < b.
int compareVersions(String a, String b) {
  List<int> parts(String v) => v.split('+').first.split('.').map((x) => int.tryParse(x.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0).toList();
  final x = parts(a), y = parts(b);
  for (var i = 0; i < (x.length > y.length ? x.length : y.length); i++) {
    final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
    if (d != 0) return d;
  }
  return 0;
}

/// Cada cuánto se busca sola una versión nueva (en Ajustes). Valor guardado en `updateEvery`.
enum UpdateEvery { open, day, week, month, never }

UpdateEvery updateEveryOf(String? v) => UpdateEvery.values.where((e) => e.name == v).firstOrNull ?? UpdateEvery.day;

/// Busca versiones nuevas en GitHub. Solo consulta la lista pública de versiones: no envía nada del usuario.
class Updates {
  final Repository repo;

  /// Para tests: devuelve el JSON de la última versión (o null sin red).
  final Future<Map<String, dynamic>?> Function()? fetchLatest;
  final String current;
  Updates(this.repo, {this.fetchLatest, this.current = appVersion});

  Future<Map<String, dynamic>?> _fetch() async {
    if (fetchLatest != null) return fetchLatest!();
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    try {
      final req = await client.getUrl(Uri.parse('https://api.github.com/repos/$updateRepo/releases/latest'));
      req.headers.set(HttpHeaders.userAgentHeader, 'TupuCash');
      req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      final res = await req.close().timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) return null;
      return (jsonDecode(await readCapped(res, max: 2 * 1024 * 1024)) as Map).cast<String, dynamic>();
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// Comprueba si hay una versión más nueva que esta. [force]: aunque no toque o esté desactivado (botón «Buscar ahora»).
  /// Devuelve la versión nueva (si la hay), salvo que el usuario la descartara con «Ahora no» y no sea [force].
  Future<({AppRelease? release, bool checked})> check({bool force = false, DateTime? now}) async {
    final p = await repo.readPrefs();
    final every = updateEveryOf(p['updateEvery']);
    final t = now ?? DateTime.now();
    if (!force) {
      if (every == UpdateEvery.never) return (release: null, checked: false);
      final last = int.tryParse(p['lastUpdateCheck'] ?? '');
      final gap = switch (every) {
        UpdateEvery.open => Duration.zero,
        UpdateEvery.day => const Duration(hours: 20),
        UpdateEvery.week => const Duration(days: 7),
        _ => const Duration(days: 30),
      };
      if (last != null && t.difference(DateTime.fromMillisecondsSinceEpoch(last)) < gap) {
        // Aún no toca: se usa lo último encontrado (si sigue siendo más nuevo y no se descartó).
        final known = p['updateLatest'];
        if (known == null || known.isEmpty) return (release: null, checked: false);
        final r = AppRelease.fromGitHub((jsonDecode(known) as Map).cast<String, dynamic>());
        return (release: _relevant(r, p['updateSkip'], force), checked: false);
      }
    }
    final j = await _fetch();
    if (j == null) return (release: null, checked: false);
    await repo.setPref('lastUpdateCheck', '${t.millisecondsSinceEpoch}');
    await repo.setPref('updateLatest', jsonEncode(j));
    final r = AppRelease.fromGitHub(j);
    return (release: _relevant(r, p['updateSkip'], force), checked: true);
  }

  AppRelease? _relevant(AppRelease? r, String? skipped, bool force) {
    if (r == null || compareVersions(r.version, current) <= 0) return null;
    if (!force && skipped == r.version) return null;
    return r;
  }

  /// «Ahora no»: no volver a avisar de esta versión (sí de la siguiente).
  Future<void> skip(String version) => repo.setPref('updateSkip', version);

  /// SHA-256 esperado de [apk]: el que da GitHub o, si no, el de «SHA256SUMS.txt» de la versión.
  static Future<String?> expectedSha256(AppRelease r, Apk apk) async {
    if (apk.sha256 != null) return apk.sha256;
    if (r.sumsUrl == null) return null;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    try {
      final req = await client.getUrl(Uri.parse(r.sumsUrl!));
      req.headers.set(HttpHeaders.userAgentHeader, 'TupuCash');
      final res = await req.close().timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) return null;
      return parseSha256Sums(await readCapped(res, max: 64 * 1024))[apk.name];
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// Descarga la APK en [dir] avisando del progreso (0-1) y comprueba tamaño y SHA-256 ([sha256], si se conoce).
  /// Si no coincide, borra el fichero y lanza [UpdateIntegrityException].
  static Future<File> download(Apk apk, Directory dir, {String? sha256, void Function(double)? onProgress}) async {
    await dir.create(recursive: true);
    final file = File('${dir.path}/${apk.name}');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.getUrl(Uri.parse(apk.url));
      req.headers.set(HttpHeaders.userAgentHeader, 'TupuCash');
      final res = await req.close();
      if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
      final total = apk.size > 0 ? apk.size : res.contentLength;
      final sink = file.openWrite();
      var got = 0;
      // Tope: el tamaño anunciado (o 300 MB si no se sabe). Nada de llenar el móvil con una descarga sin fin.
      final cap = apk.size > 0 ? apk.size : 300 * 1024 * 1024;
      await for (final chunk in res) {
        got += chunk.length;
        if (got > cap) {
          await sink.close();
          await file.delete();
          throw const UpdateIntegrityException('size');
        }
        sink.add(chunk);
        if (total > 0) onProgress?.call(got / total);
      }
      await sink.close();
      if (apk.size > 0 && await file.length() != apk.size) {
        await file.delete();
        throw const UpdateIntegrityException('size');
      }
      final want = sha256 ?? apk.sha256;
      if (want != null && await sha256OfFile(file) != want.toLowerCase()) {
        await file.delete();
        throw const UpdateIntegrityException('sha256');
      }
      return file;
    } finally {
      client.close(force: true);
    }
  }
}
