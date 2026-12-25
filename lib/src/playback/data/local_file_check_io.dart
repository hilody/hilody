import 'dart:io';

import 'package:logging/logging.dart';

import '../domain/local_file_check.dart';

final _log = Logger('LocalFileCheck');

/// Asks the disk. A check that fails or takes [limit] (a hung network mount)
/// counts as missing.
Future<LocalFileState> checkLocalFile(
  String path, {
  Duration limit = const Duration(seconds: 2),
  Future<bool> Function(String path)? exists,
}) async {
  try {
    final found = await (exists ?? (p) => File(p).exists())(path)
        .timeout(limit, onTimeout: () => false);
    return found ? LocalFileState.found : LocalFileState.missing;
  } on Object catch (e) {
    _log.warning('file check failed: ${e.runtimeType}');
    return LocalFileState.missing;
  }
}
