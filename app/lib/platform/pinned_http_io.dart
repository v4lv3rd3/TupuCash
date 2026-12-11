import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import '../sync/sync_api.dart' show certFingerprint;

http.Client pinnedHttpClient(String? pin) => IOClient(HttpClient()
  ..connectionTimeout = const Duration(seconds: 8)
  ..badCertificateCallback = (cert, host, port) => pin != null && certFingerprint(cert.der) == pin);
