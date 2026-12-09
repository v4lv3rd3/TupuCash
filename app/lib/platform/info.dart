import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;

/// Sistema en el que corre la app, también en el navegador (donde `dart:io` no tiene `Platform`).
bool get isAndroid => !kIsWeb && Platform.isAndroid;

/// `android`, `linux`… o `web`.
String get osName => kIsWeb ? 'web' : Platform.operatingSystem;

/// Versión del sistema (vacía en el navegador).
String get osVersion => kIsWeb ? '' : Platform.operatingSystemVersion;
