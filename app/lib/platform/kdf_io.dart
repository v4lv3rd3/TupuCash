import 'dart:isolate';
import 'dart:typed_data';

import 'package:tupucash_core/tupucash_core.dart';

Future<Uint8List> masterKey(String password, Uint8List salt, int memoryKiB, int iterations, int lanes) =>
    Isolate.run(() => E2e.masterKey(password, salt, memoryKiB: memoryKiB, iterations: iterations, lanes: lanes));
