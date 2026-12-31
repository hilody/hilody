import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';

final _log = Logger('platform.free_space');

/// Bytes free for the app on the volume of [dir], from `df -Pk` (coreutils on
/// Linux, toybox on Android). Null when the system cannot say; the caller then
/// relies on the write failing.
///
/// Once `df` has not answered in time, it is not asked again in this run: on a
/// hung network mount each try may leave a process the kernel cannot kill yet.
Future<int?> freeSpaceBytes(
  Directory dir, {
  @visibleForTesting String executable = 'df',
  @visibleForTesting Duration timeout = const Duration(seconds: 5),
}) async {
  if (_hung) return null;
  try {
    final process = await Process.start(executable, ['-Pk', dir.path]);
    process.stderr.drain<void>().ignore();
    final output = process.stdout.transform(systemEncoding.decoder).join();
    output.ignore();
    try {
      final (code, text) = await (
        process.exitCode,
        output,
      ).wait.timeout(timeout);
      return code == 0 ? parseDfAvailableBytes(text) : null;
    } on TimeoutException {
      process.kill(ProcessSignal.sigkill);
      _hung = true;
      return null;
    }
  } on Object catch (e) {
    // No `df`, or output that does not decode: the answer is "unknown".
    _log.fine('free space unknown: ${e.runtimeType}');
    return null;
  }
}

var _hung = false;

// Blocks, used, available, capacity, then the mount point. The device name and
// the mount point may both contain spaces, so columns are not split on them.
final _dfLine = RegExp(r'\s\d+\s+\d+\s+(-?\d+)\s+(?:\d+%|-)\s+/');

/// The "Available" column of one-volume `df -Pk` output, in bytes.
int? parseDfAvailableBytes(String output) {
  final blocks = int.tryParse(_dfLine.firstMatch(output)?.group(1) ?? '');
  if (blocks == null) return null;
  // Negative once only the blocks reserved for root are left.
  return blocks < 0 ? 0 : blocks * 1024;
}
