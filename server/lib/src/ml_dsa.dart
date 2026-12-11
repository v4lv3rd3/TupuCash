import 'dart:typed_data';

import 'package:pointycastle/digests/shake.dart';

/// Comprobación de firmas **ML-DSA-65** (FIPS 204, la firma postcuántica de NIST), solo verificar: con ella el
/// actualizador comprueba la segunda firma de cada versión (`SHA256SUMS.txt.mldsa65.sig`, hecha con OpenSSL 3.5).
///
/// Sigue el algoritmo de la norma paso a paso (ML-DSA.Verify, «pura», sin contexto), sin optimizaciones: comprobar una
/// firma tarda unos milisegundos y solo se hace al actualizar. Probado contra firmas de OpenSSL (y que cualquier cambio
/// en la firma, el mensaje o la clave la invalida).
abstract final class MlDsa65 {
  static const q = 8380417, d = 13, k = 6, l = 5, tau = 49, beta = 196, gamma1 = 1 << 19, gamma2 = (q - 1) ~/ 32;
  static const omega = 55, cTildeBytes = 48; // λ = 192: λ/4 bytes
  static const publicKeyBytes = 32 + k * 320, signatureBytes = cTildeBytes + l * 640 + omega + k;

  /// Cabecera DER (SubjectPublicKeyInfo) de una clave pública ML-DSA-65 (OID 2.16.840.1.101.3.4.3.18), como la da
  /// `openssl pkey -pubout`; detrás van los 1952 bytes de la clave.
  static final _spkiPrefix = Uint8List.fromList([
    0x30, 0x82, 0x07, 0xb2, 0x30, 0x0b, 0x06, 0x09, 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x03, 0x12, 0x03, 0x82, 0x07,
    0xa1, 0x00, //
  ]);

  /// La clave pública (1952 bytes) de un PEM `-----BEGIN PUBLIC KEY-----` de ML-DSA-65. Lanza si no lo es.
  static Uint8List publicKeyFromPem(String pem) {
    final b64 = pem.replaceAll(RegExp(r'-----[^-]+-----'), '').replaceAll(RegExp(r'\s'), '');
    final der = _b64(b64);
    if (der.length != _spkiPrefix.length + publicKeyBytes) throw const FormatException('No es una clave pública ML-DSA-65');
    for (var i = 0; i < _spkiPrefix.length; i++) {
      if (der[i] != _spkiPrefix[i]) throw const FormatException('No es una clave pública ML-DSA-65');
    }
    return Uint8List.sublistView(der, _spkiPrefix.length);
  }

  static Uint8List _b64(String s) {
    const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
    final out = BytesBuilder();
    var buf = 0, bits = 0;
    for (final ch in s.split('')) {
      if (ch == '=') break;
      final v = alphabet.indexOf(ch);
      if (v < 0) throw const FormatException('PEM mal formado');
      buf = (buf << 6) | v;
      bits += 6;
      if (bits >= 8) {
        bits -= 8;
        out.addByte((buf >> bits) & 0xff);
      }
    }
    return out.toBytes();
  }

  /// ¿Es [signature] una firma ML-DSA-65 de [message] con la clave pública [pk] (1952 bytes)? Nunca lanza.
  static bool verify(Uint8List pk, Uint8List message, Uint8List signature, {Uint8List? context}) {
    final ctx = context ?? Uint8List(0);
    if (ctx.length > 255) return false;
    // M′ = 0 ‖ |ctx| ‖ ctx ‖ M (ML-DSA «pura», algoritmo 3).
    return verifyInternal(pk, Uint8List.fromList([0, ctx.length, ...ctx, ...message]), signature);
  }

  /// ML-DSA.Verify_internal (algoritmo 8) sobre M′ ya formado (para los vectores de prueba de NIST).
  static bool verifyInternal(Uint8List pk, Uint8List mPrime, Uint8List signature) {
    try {
      return _verify(pk, mPrime, signature);
    } catch (_) {
      return false;
    }
  }

  static bool _verify(Uint8List pk, Uint8List mPrime, Uint8List sig) {
    if (pk.length != publicKeyBytes || sig.length != signatureBytes) return false;
    // pkDecode: ρ y t1 (10 bits por coeficiente).
    final rho = Uint8List.sublistView(pk, 0, 32);
    final t1 = [for (var i = 0; i < k; i++) _unpack(pk, 32 + i * 320, 10)];
    // sigDecode: c̃, z (20 bits, γ1 − valor) y las pistas h.
    final cTilde = Uint8List.sublistView(sig, 0, cTildeBytes);
    final z = [
      for (var i = 0; i < l; i++) [for (final v in _unpack(sig, cTildeBytes + i * 640, 20)) gamma1 - v],
    ];
    final h = _hintUnpack(Uint8List.sublistView(sig, cTildeBytes + l * 640));
    if (h == null) return false;
    // ‖z‖∞ < γ1 − β
    for (final p in z) {
      for (final c in p) {
        if (c.abs() >= gamma1 - beta) return false;
      }
    }
    // μ = H(tr ‖ M′), con tr = H(pk).
    final tr = _shake256(pk, 64);
    final mu = _shake256(Uint8List.fromList([...tr, ...mPrime]), 64);
    final c = _sampleInBall(cTilde);
    final cHat = _ntt(c);
    final zHat = [for (final p in z) _ntt([for (final x in p) _mod(x)])];
    final w1 = <List<int>>[];
    for (var r = 0; r < k; r++) {
      // Â[r] ∘ NTT(z) − NTT(c) ∘ NTT(t1 · 2^d)
      final acc = List<int>.filled(256, 0);
      for (var s = 0; s < l; s++) {
        final a = _rejNttPoly(rho, s, r);
        for (var j = 0; j < 256; j++) {
          acc[j] = (acc[j] + a[j] * zHat[s][j]) % q;
        }
      }
      final t1Hat = _ntt([for (final x in t1[r]) (x << d) % q]);
      for (var j = 0; j < 256; j++) {
        acc[j] = _mod(acc[j] - cHat[j] * t1Hat[j]);
      }
      final wApprox = _invNtt(acc);
      w1.add([for (var j = 0; j < 256; j++) _useHint(h[r][j], wApprox[j])]);
    }
    // w1Encode: 4 bits por coeficiente.
    final enc = BytesBuilder();
    for (final p in w1) {
      for (var j = 0; j < 256; j += 2) {
        enc.addByte(p[j] | (p[j + 1] << 4));
      }
    }
    final cTilde2 = _shake256(Uint8List.fromList([...mu, ...enc.toBytes()]), cTildeBytes);
    var diff = 0;
    for (var i = 0; i < cTildeBytes; i++) {
      diff |= cTilde[i] ^ cTilde2[i];
    }
    return diff == 0;
  }

  static int _mod(int x) {
    final r = x % q;
    return r < 0 ? r + q : r;
  }

  /// 256 coeficientes de [bits] bits cada uno, seguidos y del bit menos significativo al más.
  static List<int> _unpack(Uint8List b, int offset, int bits) {
    final out = List<int>.filled(256, 0);
    var acc = 0, n = 0, pos = offset;
    final mask = (1 << bits) - 1;
    for (var i = 0; i < 256; i++) {
      while (n < bits) {
        acc |= b[pos++] << n;
        n += 8;
      }
      out[i] = acc & mask;
      acc >>= bits;
      n -= bits;
    }
    return out;
  }

  /// HintBitUnpack (FIPS 204, algoritmo 21): null si está mal formado (también si no viene en orden o sobra algo).
  static List<List<int>>? _hintUnpack(Uint8List y) {
    final h = [for (var i = 0; i < k; i++) List<int>.filled(256, 0)];
    var index = 0;
    for (var i = 0; i < k; i++) {
      final end = y[omega + i];
      if (end < index || end > omega) return null;
      final first = index;
      while (index < end) {
        if (index > first && y[index - 1] >= y[index]) return null;
        h[i][y[index]] = 1;
        index++;
      }
    }
    for (var i = index; i < omega; i++) {
      if (y[i] != 0) return null;
    }
    return h;
  }

  static Uint8List _shake(int bits, Uint8List input, int outLen) {
    final s = SHAKEDigest(bits)..update(input, 0, input.length);
    final out = Uint8List(outLen);
    s.doFinalRange(out, 0, outLen);
    return out;
  }

  static Uint8List _shake256(Uint8List input, int outLen) => _shake(256, input, outLen);

  /// SampleInBall (algoritmo 29): el polinomio c con τ coeficientes ±1.
  static List<int> _sampleInBall(Uint8List seed) {
    // Lo que se necesita de SHAKE256 cabe de sobra en unos cientos de bytes (8 de signos y un byte por posición, con
    // rechazos); se pide de una vez lo suficiente y, si hiciera falta más, se pide más largo.
    for (var len = 272;; len *= 2) {
      final s = _shake256(seed, len);
      var pos = 8;
      final c = List<int>.filled(256, 0);
      var ok = true;
      for (var i = 256 - tau; i < 256 && ok; i++) {
        var j = 0;
        do {
          if (pos >= len) {
            ok = false;
            break;
          }
          j = s[pos++];
        } while (j > i);
        if (!ok) break;
        final bit = i + tau - 256;
        c[i] = c[j];
        c[j] = ((s[bit >> 3] >> (bit & 7)) & 1) == 1 ? q - 1 : 1;
      }
      if (ok) return c;
    }
  }

  /// RejNTTPoly (algoritmo 30) de ExpandA: el elemento Â[r][s], ya en el dominio NTT.
  static List<int> _rejNttPoly(Uint8List rho, int s, int r) {
    final seed = Uint8List.fromList([...rho, s, r]);
    for (var len = 840;; len *= 2) {
      final b = _shake(128, seed, len);
      final a = <int>[];
      for (var i = 0; i + 3 <= len && a.length < 256; i += 3) {
        final v = b[i] | (b[i + 1] << 8) | ((b[i + 2] & 0x7f) << 16);
        if (v < q) a.add(v);
      }
      if (a.length == 256) return a;
    }
  }

  static final List<int> _zetas = () {
    int brv8(int x) {
      var r = 0;
      for (var i = 0; i < 8; i++) {
        r |= ((x >> i) & 1) << (7 - i);
      }
      return r;
    }

    int pow(int b, int e) {
      var r = 1;
      b %= q;
      while (e > 0) {
        if (e & 1 == 1) r = r * b % q;
        b = b * b % q;
        e >>= 1;
      }
      return r;
    }

    return [for (var i = 0; i < 256; i++) pow(1753, brv8(i))];
  }();

  static List<int> _ntt(List<int> w0) {
    final w = List<int>.of(w0);
    var m = 0;
    for (var len = 128; len >= 1; len >>= 1) {
      for (var start = 0; start < 256; start += 2 * len) {
        final z = _zetas[++m];
        for (var j = start; j < start + len; j++) {
          final t = z * w[j + len] % q;
          w[j + len] = _mod(w[j] - t);
          w[j] = (w[j] + t) % q;
        }
      }
    }
    return w;
  }

  static List<int> _invNtt(List<int> w0) {
    final w = List<int>.of(w0);
    var m = 256;
    for (var len = 1; len < 256; len <<= 1) {
      for (var start = 0; start < 256; start += 2 * len) {
        final z = q - _zetas[--m];
        for (var j = start; j < start + len; j++) {
          final t = w[j];
          w[j] = (t + w[j + len]) % q;
          w[j + len] = z * _mod(t - w[j + len]) % q;
        }
      }
    }
    const f = 8347681; // 256⁻¹ mod q
    return [for (final x in w) x * f % q];
  }

  /// UseHint (algoritmo 40) con Decompose (algoritmo 36); m = (q − 1) / 2γ2 = 16.
  static int _useHint(int hint, int r) {
    final rp = _mod(r);
    var r0 = rp % (2 * gamma2);
    if (r0 > gamma2) r0 -= 2 * gamma2;
    int r1;
    if (rp - r0 == q - 1) {
      r1 = 0;
      r0 -= 1;
    } else {
      r1 = (rp - r0) ~/ (2 * gamma2);
    }
    if (hint == 0) return r1;
    return r0 > 0 ? (r1 + 1) % 16 : (r1 - 1) % 16;
  }
}
