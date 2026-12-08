import 'dart:io';
import 'dart:typed_data';

import 'package:basic_utils/basic_utils.dart';
import 'package:pointycastle/export.dart' show SHA256Digest;

/// Cómo atiende el servidor: con su propio certificado (por defecto), con uno tuyo, o sin cifrar (solo detrás de un
/// proxy que ya ponga HTTPS).
enum TlsMode { selfSigned, files, off }

TlsMode parseTlsMode(String s) => switch (s.toLowerCase()) {
      'self-signed' || 'selfsigned' || 'self' || 'auto' => TlsMode.selfSigned,
      'files' || 'file' || 'custom' => TlsMode.files,
      'off' || 'none' || 'http' => TlsMode.off,
      _ => throw FormatException('TLS desconocido: $s (self-signed, files u off)'),
    };

/// Certificado y clave en PEM.
class TlsMaterial {
  final String certPem, keyPem;
  const TlsMaterial(this.certPem, this.keyPem);

  SecurityContext context() => SecurityContext()
    ..minimumTlsProtocolVersion = TlsProtocolVersion.tls1_2
    ..useCertificateChainBytes(certPem.codeUnits)
    ..usePrivateKeyBytes(keyPem.codeUnits);

  /// Huella SHA-256 del primer certificado (la que la app enseña y guarda la primera vez).
  String get fingerprint => certFingerprint(certPem);
}

/// SHA-256 del certificado en DER, en hexadecimal con «:» (como `openssl x509 -fingerprint -sha256`).
String certFingerprint(String pem) {
  final first = RegExp(r'-----BEGIN CERTIFICATE-----[\s\S]*?-----END CERTIFICATE-----').firstMatch(pem)?.group(0) ?? pem;
  return fingerprintOfDer(CryptoUtils.getBytesFromPEMString(first));
}

String fingerprintOfDer(List<int> der) => SHA256Digest()
    .process(Uint8List.fromList(der))
    .map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
    .join(':');

/// Genera un certificado propio (ECDSA P-256, 10 años) para [names] (nombres o IPs con los que se conectará la gente).
TlsMaterial generateSelfSigned({List<String> names = const ['localhost']}) {
  final pair = CryptoUtils.generateEcKeyPair();
  final priv = pair.privateKey as ECPrivateKey, pub = pair.publicKey as ECPublicKey;
  final csr = X509Utils.generateEccCsrPem({'CN': 'TupuCash'}, priv, pub, san: names);
  final serial = BigInt.parse(DateTime.now().microsecondsSinceEpoch.toString()).toString();
  final cert = X509Utils.generateSelfSignedCertificate(priv, csr, 3650, sans: names, serialNumber: serial);
  return TlsMaterial(cert, CryptoUtils.encodeEcPrivateKeyToPem(priv));
}

/// Carga el certificado propio de [dir] o lo crea la primera vez (`tls/cert.pem`, `tls/key.pem`).
TlsMaterial loadOrCreateSelfSigned(String dir, {List<String> names = const ['localhost']}) {
  final certF = File('$dir/tls/cert.pem'), keyF = File('$dir/tls/key.pem');
  if (certF.existsSync() && keyF.existsSync()) return TlsMaterial(certF.readAsStringSync(), keyF.readAsStringSync());
  final m = generateSelfSigned(names: names);
  certF.parent.createSync(recursive: true);
  restrictDir(certF.parent.path);
  // La clave se crea vacía y solo legible por el servidor antes de escribirla (sin un instante legible por otros).
  keyF.createSync();
  restrictFile(keyF.path);
  keyF.writeAsStringSync(m.keyPem);
  certF.writeAsStringSync(m.certPem);
  return m;
}

TlsMaterial loadFiles(String cert, String key) => TlsMaterial(File(cert).readAsStringSync(), File(key).readAsStringSync());

/// Carpeta solo para el usuario del servidor (700): datos, copias y certificados son privados.
void restrictDir(String path) {
  if (!Platform.isWindows) Process.runSync('chmod', ['700', path]);
}

/// Fichero solo para el usuario del servidor (600).
void restrictFile(String path) {
  if (!Platform.isWindows) Process.runSync('chmod', ['600', path]);
}
