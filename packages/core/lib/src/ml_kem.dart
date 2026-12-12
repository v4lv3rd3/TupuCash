import 'dart:typed_data';

import 'package:pointycastle/digests/sha3.dart';
import 'package:pointycastle/digests/shake.dart';

/// **ML-KEM-768** (FIPS 203, el encapsulado de clave postcuántico de NIST), para envolver la clave de una hucha
/// compartida para cada miembro (fase 4), siempre junto con X25519 (híbrido: para leerla habría que romper los dos).
///
/// Sigue la norma paso a paso, sin optimizaciones y sin divisiones sobre datos secretos (ver «Aritmética módulo q»). No
/// hay librería de Dart con buena reputación; esta se prueba con los vectores oficiales de NIST (generación de claves,
/// encapsular, desencapsular con su rechazo implícito y comprobación de claves), contra OpenSSL 3.5 en los dos sentidos
/// y con 10 000 casos al azar acumulados (procedimiento de C2SP) que dan lo mismo que OpenSSL. Como va en híbrido con
/// X25519 (de la librería `cryptography`), aunque tuviera un fallo la clave seguiría protegida por X25519.
abstract final class MlKem768 {
  static const n = 256, q = 3329, k = 3, eta1 = 2, eta2 = 2, du = 10, dv = 4;
  static const ekBytes = 384 * k + 32, dkBytes = 768 * k + 96, ctBytes = 32 * (du * k + dv), sharedBytes = 32;

  // ───────────── Funciones auxiliares (sección 4) ─────────────

  static Uint8List _sha3(int bits, List<Uint8List> parts) {
    final d = SHA3Digest(bits);
    for (final p in parts) {
      d.update(p, 0, p.length);
    }
    final out = Uint8List(bits ~/ 8);
    d.doFinal(out, 0);
    return out;
  }

  static Uint8List _shake(int bits, List<Uint8List> parts, int len) {
    final d = SHAKEDigest(bits);
    for (final p in parts) {
      d.update(p, 0, p.length);
    }
    final out = Uint8List(len);
    d.doFinalRange(out, 0, len);
    return out;
  }

  static Uint8List _h(Uint8List s) => _sha3(256, [s]);
  static (Uint8List, Uint8List) _g(List<Uint8List> parts) {
    final o = _sha3(512, parts);
    return (Uint8List.sublistView(o, 0, 32), Uint8List.sublistView(o, 32));
  }

  static Uint8List _j(Uint8List z, Uint8List c) => _shake(256, [z, c], 32);
  static Uint8List _prf(int eta, Uint8List s, int b) => _shake(256, [s, Uint8List.fromList([b])], 64 * eta);

  static int _brv7(int x) {
    var r = 0;
    for (var i = 0; i < 7; i++) {
      r |= ((x >> i) & 1) << (6 - i);
    }
    return r;
  }

  static int _pow(int b, int e) {
    var r = 1;
    b %= q;
    while (e > 0) {
      if (e & 1 == 1) r = r * b % q;
      b = b * b % q;
      e >>= 1;
    }
    return r;
  }

  static final List<int> _zetas = [for (var i = 0; i < 128; i++) _pow(17, _brv7(i))];
  static final List<int> _gammas = [for (var i = 0; i < 128; i++) _pow(17, 2 * _brv7(i) + 1)];

  // ───────────── Aritmética módulo q sin dividir ─────────────
  //
  // Con datos secretos no se divide: la división tarda distinto según los números en muchos procesadores, y por ahí se
  // puede sacar la clave midiendo tiempos (el fallo «KyberSlash» de 2024). En su lugar, reducción de Barrett y restas
  // sin ramas. Dart no puede garantizar tiempo constante (el compilador manda), así que esto es «lo mejor posible»; la
  // protección de verdad es el híbrido con X25519.

  /// En la web los enteros son números de JavaScript: los desplazamientos solo valen para 32 bits, así que allí se divide
  /// entre una potencia de dos (exacto y sin depender del valor). Se decide al compilar.
  static const _web = identical(0, 0.0);
  static const _barrett = 20642678; // ⌊2^36 / q⌋
  static const _two36 = 68719476736;

  static int _shr36(int x) => _web ? x ~/ _two36 : x >> 36;

  /// x − q si x ≥ q, sin ramas (para 0 ≤ x < 2q).
  static int _csub(int x) {
    final y = x - q;
    return y + ((y >> 31) & q);
  }

  /// x mod q para 0 ≤ x < 2^26 (Barrett: el cociente aproximado se queda corto como mucho en 1).
  static int _red(int x) => _csub(x - _shr36(x * _barrett) * q);

  /// a − b mod q para a, b en [0, q).
  static int _sub(int a, int b) => _csub(a - b + q);

  /// Solo para las pruebas: la reducción y Compress_d, para compararlas con la división de verdad en todos los valores.
  static int debugRed(int x) => _red(x);
  static int debugCompress(int x, int d) => _compress(x, d);

  /// ByteEncode_d (algoritmo 5): 256 enteros de [d] bits, del bit menos significativo al más.
  static Uint8List _encode(List<int> f, int d) {
    final out = Uint8List(32 * d);
    var acc = 0, bits = 0, pos = 0;
    for (final v in f) {
      acc |= v << bits;
      bits += d;
      while (bits >= 8) {
        out[pos++] = acc & 0xff;
        acc >>= 8;
        bits -= 8;
      }
    }
    return out;
  }

  /// ByteDecode_d (algoritmo 6); con d = 12, módulo q.
  static List<int> _decode(Uint8List b, int offset, int d) {
    final out = List<int>.filled(n, 0);
    var acc = 0, bits = 0, pos = offset;
    final mask = (1 << d) - 1;
    for (var i = 0; i < n; i++) {
      while (bits < d) {
        acc |= b[pos++] << bits;
        bits += 8;
      }
      out[i] = d == 12 ? _csub(acc & mask) : acc & mask;
      acc >>= d;
      bits -= d;
    }
    return out;
  }

  /// Compress_d (⌊(2^d·x + q/2) / q⌉ mod 2^d) sin dividir: cociente de Barrett y corrección de 1 sin ramas.
  static int _compress(int x, int d) {
    final num = (x << d) + (q >> 1);
    var t = _shr36(num * _barrett);
    t -= (q - 1 - (num - t * q)) >> 31; // si el resto aún es ≥ q, el cociente sube 1
    return t & ((1 << d) - 1);
  }

  static int _decompress(int y, int d) => (y * q + (1 << (d - 1))) >> d;

  /// SampleNTT (algoritmo 7): un polinomio ya en el dominio NTT, de XOF(ρ ‖ j ‖ i) con rechazo.
  static List<int> _sampleNtt(Uint8List rho, int j, int i) {
    final seed = Uint8List.fromList([...rho, j, i]);
    for (var len = 840;; len *= 2) {
      final b = _shake(128, [seed], len);
      final a = <int>[];
      for (var p = 0; p + 3 <= len && a.length < n; p += 3) {
        final d1 = b[p] | ((b[p + 1] & 0x0f) << 8);
        final d2 = (b[p + 1] >> 4) | (b[p + 2] << 4);
        if (d1 < q) a.add(d1);
        if (d2 < q && a.length < n) a.add(d2);
      }
      if (a.length == n) return a;
    }
  }

  /// SamplePolyCBD_η (algoritmo 8).
  static List<int> _cbd(Uint8List b, int eta) {
    int bit(int i) => (b[i >> 3] >> (i & 7)) & 1;
    return [
      for (var i = 0; i < n; i++)
        () {
          var x = 0, y = 0;
          for (var j = 0; j < eta; j++) {
            x += bit(2 * i * eta + j);
            y += bit(2 * i * eta + eta + j);
          }
          return _csub(x - y + q);
        }(),
    ];
  }

  /// NTT (algoritmo 9).
  static List<int> _ntt(List<int> f0) {
    final f = List<int>.of(f0);
    var kk = 1;
    for (var len = 128; len >= 2; len >>= 1) {
      for (var start = 0; start < n; start += 2 * len) {
        final z = _zetas[kk++];
        for (var j = start; j < start + len; j++) {
          final t = _red(z * f[j + len]);
          f[j + len] = _sub(f[j], t);
          f[j] = _csub(f[j] + t);
        }
      }
    }
    return f;
  }

  /// NTT inversa (algoritmo 10).
  static List<int> _invNtt(List<int> f0) {
    final f = List<int>.of(f0);
    var kk = 127;
    for (var len = 2; len <= 128; len <<= 1) {
      for (var start = 0; start < n; start += 2 * len) {
        final z = _zetas[kk--];
        for (var j = start; j < start + len; j++) {
          final t = f[j];
          f[j] = _csub(t + f[j + len]);
          f[j + len] = _red(z * _sub(f[j + len], t));
        }
      }
    }
    return [for (final x in f) _red(x * 3303)];
  }

  /// MultiplyNTTs (algoritmos 11 y 12).
  static List<int> _mul(List<int> a, List<int> b) {
    final h = List<int>.filled(n, 0);
    for (var i = 0; i < 128; i++) {
      final a0 = a[2 * i], a1 = a[2 * i + 1], b0 = b[2 * i], b1 = b[2 * i + 1];
      h[2 * i] = _red(a0 * b0 + _red(a1 * b1) * _gammas[i]);
      h[2 * i + 1] = _red(a0 * b1 + a1 * b0);
    }
    return h;
  }

  static List<int> _add(List<int> a, List<int> b) => [for (var i = 0; i < n; i++) _csub(a[i] + b[i])];

  // ───────────── K-PKE (sección 5) ─────────────

  static List<List<List<int>>> _matrix(Uint8List rho) => [
        for (var i = 0; i < k; i++) [for (var j = 0; j < k; j++) _sampleNtt(rho, j, i)],
      ];

  static (Uint8List ek, Uint8List dk) _pkeKeyGen(Uint8List d) {
    final (rho, sigma) = _g([d, Uint8List.fromList([k])]);
    final a = _matrix(rho);
    var nn = 0;
    final s = [for (var i = 0; i < k; i++) _cbd(_prf(eta1, sigma, nn++), eta1)];
    final e = [for (var i = 0; i < k; i++) _cbd(_prf(eta1, sigma, nn++), eta1)];
    final sHat = [for (final p in s) _ntt(p)];
    final eHat = [for (final p in e) _ntt(p)];
    final tHat = [
      for (var i = 0; i < k; i++)
        () {
          var acc = eHat[i];
          for (var j = 0; j < k; j++) {
            acc = _add(acc, _mul(a[i][j], sHat[j]));
          }
          return acc;
        }(),
    ];
    final ek = Uint8List.fromList([for (final p in tHat) ..._encode(p, 12), ...rho]);
    final dk = Uint8List.fromList([for (final p in sHat) ..._encode(p, 12)]);
    return (ek, dk);
  }

  static Uint8List _pkeEncrypt(Uint8List ek, Uint8List m, Uint8List r) {
    final tHat = [for (var i = 0; i < k; i++) _decode(ek, 384 * i, 12)];
    final rho = Uint8List.sublistView(ek, 384 * k, 384 * k + 32);
    final a = _matrix(rho);
    var nn = 0;
    final y = [for (var i = 0; i < k; i++) _cbd(_prf(eta1, r, nn++), eta1)];
    final e1 = [for (var i = 0; i < k; i++) _cbd(_prf(eta2, r, nn++), eta2)];
    final e2 = _cbd(_prf(eta2, r, nn), eta2);
    final yHat = [for (final p in y) _ntt(p)];
    final u = [
      for (var i = 0; i < k; i++)
        () {
          var acc = List<int>.filled(n, 0);
          for (var j = 0; j < k; j++) {
            acc = _add(acc, _mul(a[j][i], yHat[j]));
          }
          return _add(_invNtt(acc), e1[i]);
        }(),
    ];
    final mu = [for (final b in _decode(m, 0, 1)) _decompress(b, 1)];
    var acc = List<int>.filled(n, 0);
    for (var i = 0; i < k; i++) {
      acc = _add(acc, _mul(tHat[i], yHat[i]));
    }
    final v = _add(_add(_invNtt(acc), e2), mu);
    return Uint8List.fromList([
      for (final p in u) ..._encode([for (final x in p) _compress(x, du)], du),
      ..._encode([for (final x in v) _compress(x, dv)], dv),
    ]);
  }

  static Uint8List _pkeDecrypt(Uint8List dk, Uint8List c) {
    final u = [
      for (var i = 0; i < k; i++) [for (final x in _decode(c, 32 * du * i, du)) _decompress(x, du)],
    ];
    final v = [for (final x in _decode(c, 32 * du * k, dv)) _decompress(x, dv)];
    final sHat = [for (var i = 0; i < k; i++) _decode(dk, 384 * i, 12)];
    var acc = List<int>.filled(n, 0);
    for (var i = 0; i < k; i++) {
      acc = _add(acc, _mul(sHat[i], _ntt(u[i])));
    }
    final vw = _invNtt(acc);
    final w = [for (var i = 0; i < n; i++) _sub(v[i], vw[i])];
    return _encode([for (final x in w) _compress(x, 1)], 1);
  }

  // ───────────── ML-KEM (sección 6) ─────────────

  /// Claves a partir de dos semillas de 32 bytes (algoritmo 16): (clave de encapsular, clave de desencapsular).
  static (Uint8List ek, Uint8List dk) keyGen(Uint8List d, Uint8List z) {
    final (ek, dkPke) = _pkeKeyGen(d);
    return (ek, Uint8List.fromList([...dkPke, ...ek, ..._h(ek), ...z]));
  }

  /// Encapsular (algoritmo 17) con [m] (32 bytes al azar): (secreto compartido, texto cifrado).
  static (Uint8List shared, Uint8List ct) encaps(Uint8List ek, Uint8List m) {
    if (!checkEk(ek)) throw ArgumentError('Clave de ML-KEM-768 no válida');
    final (kk, r) = _g([m, _h(ek)]);
    return (Uint8List.fromList(kk), _pkeEncrypt(ek, m, r));
  }

  /// Desencapsular (algoritmo 18). Con un texto cifrado manipulado devuelve otro secreto (rechazo implícito), no un
  /// error.
  static Uint8List decaps(Uint8List dk, Uint8List c) {
    if (!checkDk(dk) || c.length != ctBytes) throw ArgumentError('Clave o texto cifrado de ML-KEM-768 no válidos');
    final dkPke = Uint8List.sublistView(dk, 0, 384 * k);
    final ekPke = Uint8List.sublistView(dk, 384 * k, 768 * k + 32);
    final h = Uint8List.sublistView(dk, 768 * k + 32, 768 * k + 64);
    final z = Uint8List.sublistView(dk, 768 * k + 64);
    final m2 = _pkeDecrypt(dkPke, c);
    final (k2, r2) = _g([m2, h]);
    final kBar = _j(z, c);
    final c2 = _pkeEncrypt(ekPke, m2, r2);
    var diff = 0;
    for (var i = 0; i < ctBytes; i++) {
      diff |= c[i] ^ c2[i];
    }
    // Elegir sin ramas: máscara 0xff si son iguales (diff = 0), 0 si no.
    final mask = ((diff - 1) >> 31) & 0xff;
    return Uint8List.fromList([for (var i = 0; i < 32; i++) kBar[i] ^ (mask & (k2[i] ^ kBar[i]))]);
  }

  /// Comprobación de la clave de encapsular (sección 7.2): largo y que cada coeficiente esté por debajo de q.
  static bool checkEk(Uint8List ek) {
    if (ek.length != ekBytes) return false;
    for (var i = 0; i < k; i++) {
      final p = _decode(ek, 384 * i, 12);
      final again = _encode(p, 12);
      for (var b = 0; b < 384; b++) {
        if (again[b] != ek[384 * i + b]) return false;
      }
    }
    return true;
  }

  /// Comprobación de la clave de desencapsular (sección 7.3): largo y que la huella guardada sea la de su clave pública.
  static bool checkDk(Uint8List dk) {
    if (dk.length != dkBytes) return false;
    final h = _h(Uint8List.sublistView(dk, 384 * k, 768 * k + 32));
    for (var i = 0; i < 32; i++) {
      if (h[i] != dk[768 * k + 32 + i]) return false;
    }
    return true;
  }
}
