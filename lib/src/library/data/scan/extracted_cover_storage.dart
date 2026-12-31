import 'dart:io';

import '../../../foundation/domain/stored_data.dart';
import '../../../media/domain/cover_files.dart';
import '../cover_file_listing.dart';

/// The covers the scanner took out of the music, in `<cacheDir>/covers`.
///
/// The layout marker is what tells the next scan to make them again, so
/// [clear] drops it before deleting (the app may be closed halfway) and again
/// after (a scan that ran meanwhile has written it back).
class ExtractedCoverStorage implements StoredData {
  ExtractedCoverStorage(String cacheDir, {required this.onCleared, this.delete})
    : _dir = Directory(cacheDir);

  final Directory _dir;

  /// Runs after a clear, also one that left files behind.
  final void Function() onCleared;

  /// Deletes one file; a test steps in between two of them.
  final Future<void> Function(File)? delete;

  @override
  String get id => 'library.covers';

  @override
  Future<int> sizeBytes() async => totalFileBytes(await listCoverFiles(_dir));

  Future<void> _dropMarker() async {
    try {
      await File('${_dir.path}/covers/$coverLayoutMarker').delete();
    } on PathNotFoundException {
      // Already gone.
    }
  }

  @override
  Future<void> clear() async {
    await _dropMarker();
    try {
      await deleteAllFiles(await listCoverFiles(_dir), delete);
    } finally {
      try {
        await _dropMarker();
      } finally {
        onCleared();
      }
    }
  }
}
