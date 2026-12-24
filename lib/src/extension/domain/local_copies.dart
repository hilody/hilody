/// Folder under the app's data directory that holds the local copies. The app
/// and the extension that keeps the copies both use this name.
const localCopiesDirName = 'offline';

/// Complete local copies of remote tracks, kept by an extension.
abstract interface class LocalCopies {
  /// Track id -> its complete copy. Read from memory: never waits, never
  /// throws. Empty while the keeper is not ready, has failed, or may not play
  /// its copies. Immutable: every change is a new map. Holds no track of a
  /// removed source.
  Map<int, LocalCopyFile> get ready;

  /// Emits after every change of [ready]. Must be a broadcast stream.
  Stream<void> get changes;

  /// The player could not open the copy of [trackId]. The keeper takes the
  /// track out of [ready] until it has a new copy.
  void reportBroken(int trackId);
}

/// One complete copy.
final class LocalCopyFile {
  const LocalCopyFile({required this.fileName, required this.format});

  /// File name directly inside `<dataDir>/offline`: `<trackId>.<extension>`.
  final String fileName;

  /// The format `TrackBytes` detected when the copy was made, returned as is.
  final String format;
}
