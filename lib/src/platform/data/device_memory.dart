import 'dart:io';

import 'package:logging/logging.dart';

final _total = RegExp(r'^MemTotal:\s+(\d+) kB', multiLine: true);

/// Total RAM in MiB from the text of `/proc/meminfo`; null when not listed.
int? parseTotalMemoryMb(String meminfo) {
  final kb = int.tryParse(_total.firstMatch(meminfo)?.group(1) ?? '');
  return kb == null ? null : kb ~/ 1024;
}

/// Total RAM of this device in MiB; null when `/proc/meminfo` cannot be read
/// (iOS has none).
int? readTotalMemoryMb() {
  try {
    return parseTotalMemoryMb(File('/proc/meminfo').readAsStringSync());
  } on FileSystemException catch (error) {
    Logger('platform.memory').fine('No readable /proc/meminfo: $error');
    return null;
  }
}
