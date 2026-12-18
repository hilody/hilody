import 'dart:typed_data';

import '../../foundation/path/posix_path.dart';

/// Lower-case extensions the library scans.
const Set<String> audioExtensions = {
  'mp3', 'flac', 'm4a', 'aac', 'alac', 'ogg', 'oga', 'opus', //
  'wav', 'aif', 'aiff', 'ape', 'wv', 'dsf', 'dff',
};

/// Whether [path] ends in one of [audioExtensions] (any case).
bool isAudioPath(String path) =>
    audioExtensions.contains(fileExtensionOf(path));

/// Whether [path] is a `.lrc` lyrics sidecar (any case).
bool isLyricsSidecarPath(String path) => fileExtensionOf(path) == 'lrc';

const Set<String> _junkFolderNames = {
  'lost+found',
  '@eadir',
  '#recycle',
  '@recycle',
  '#snapshot',
  '__macosx',
  'system volume information',
  r'$recycle.bin',
};

/// Whether a scan never enters a folder with this [name] below a root: trash
/// bins, snapshot and old-version folders, NAS thumbnail and recycle folders,
/// and every dot-folder (which also covers the home trash under `.local`,
/// `.Trashes`, `.snapshot`, `.snapshots`, `.zfs`, `.stversions`, `.@__thumb`,
/// and `.AppleDouble`). A root that is itself a dot-folder is still scanned:
/// only names below it are tested.
bool isSkippedFolderName(String name) =>
    name.startsWith('.') || _junkFolderNames.contains(name.toLowerCase());

/// An audio file found by a listing.
class LocalAudioFile {
  const LocalAudioFile({
    required this.path,
    required this.sizeBytes,
    required this.mtimeMs,
    this.durationMs,
  });

  final String path;
  final int sizeBytes;
  final int mtimeMs;

  /// Known only where the platform index has it (Android MediaStore).
  final int? durationMs;
}

/// A `.lrc` sidecar found by a listing.
class LocalSidecarFile {
  const LocalSidecarFile({
    required this.path,
    required this.sizeBytes,
    required this.mtimeMs,
  });

  final String path;
  final int sizeBytes;
  final int mtimeMs;
}

/// Why a listing is [AudioListing.reachable] false.
enum UnreachableReason {
  /// The root is missing or cannot be listed.
  missing,

  /// The walk ran past its time limit and was killed.
  timedOut,

  /// An earlier walk of the same root has not exited yet.
  busy,

  /// The platform refused the read (missing media permission).
  permission,

  /// The platform query failed.
  failed,
}

/// Everything one listing of a root found, and what it could not see.
class AudioListing {
  const AudioListing({
    this.reachable = true,
    this.audio = const [],
    this.lyrics = const [],
    this.unreadableDirs = const [],
    this.emptyDirs = const [],
    this.unstattable = const [],
    this.excludedOut = 0,
    this.skippedOut = 0,
    this.shortOut = 0,
    this.nomediaOut = 0,
    this.unreachableReason = UnreachableReason.missing,
    this.skippedLinks = 0,
    this.undecodableNames = 0,
    this.undecodableSampleDirs = const [],
  });

  /// A listing of a root that could not be read: missing, unlistable, or a
  /// walk that timed out.
  const AudioListing.unreachable([
    UnreachableReason reason = UnreachableReason.missing,
  ]) : this(reachable: false, unreachableReason: reason);

  /// False: the root is missing, unlistable, or the walk timed out. Nothing
  /// may be concluded about stored rows under it.
  final bool reachable;
  final List<LocalAudioFile> audio;
  final List<LocalSidecarFile> lyrics;

  /// Absolute paths. Stored rows under these are kept: what lies below is
  /// unknown.
  final List<String> unreadableDirs, emptyDirs, unstattable;

  /// Items left out by the user's folder exclusions. An item is a file where
  /// the platform can count files (Android) and a whole folder where it
  /// cannot without entering it (Linux), so only `> 0` is meaningful across
  /// platforms; show it in the report without a unit.
  final int excludedOut;

  /// Hidden audio and `.lrc` files left out. Hidden and junk folders are not
  /// counted: they are everywhere (`.stfolder`, `lost+found`, `@eaDir`) and
  /// say nothing about what the user filtered.
  final int skippedOut;

  /// Files dropped by the `skipShorterThanMs` pre-filter (Android; Linux is
  /// always 0).
  final int shortOut;

  /// Folders left out because they hold a `.nomedia` file and the listing was
  /// asked to respect it (Linux). Not part of [filteredOut]: a root emptied
  /// only by it must still look suspect to the empty-root guard.
  final int nomediaOut;

  /// The scan's "filtered out" count is `excludedOut + shortOut`: what the
  /// user's own settings removed. Only that sum may switch off the empty-root
  /// guard; [skippedOut] is for the report.
  int get filteredOut => excludedOut + shortOut;

  /// Meaningful only when [reachable] is false.
  final UnreachableReason unreachableReason;

  /// Folder symlinks not followed (counted so the scan report can say so).
  final int skippedLinks;

  /// Entries whose name is not valid UTF-8 (not listed), with up to three
  /// folders holding them for the log.
  final int undecodableNames;
  final List<String> undecodableSampleDirs;
}

/// A folder holding audio, as the platform index reports it.
class AudioFolderSummary {
  const AudioFolderSummary({required this.path, required this.audioCount});

  final String path;

  /// After the short-file pre-filter when the platform knows durations.
  final int audioCount;
}

/// Why [LocalAudioCatalog.audioFolders] could not read the index.
enum AudioFoldersFailure {
  /// The platform refused the read (missing media permission).
  permission,

  /// The query ran past its time limit.
  timedOut,

  /// The query failed.
  failed,
}

/// Outcome of [LocalAudioCatalog.audioFolders]: the folders, or why there are
/// none to show. "The index holds no audio" ([AudioFoldersListed] with an empty
/// list) and "the read failed" ([AudioFoldersFailed]) are different answers.
sealed class AudioFoldersResult {
  const AudioFoldersResult();
}

/// The index was read; [folders] may be empty.
final class AudioFoldersListed extends AudioFoldersResult {
  const AudioFoldersListed(this.folders);

  final List<AudioFolderSummary> folders;
}

/// The index could not be read.
final class AudioFoldersFailed extends AudioFoldersResult {
  const AudioFoldersFailed(this.reason);

  final AudioFoldersFailure reason;
}

/// How [LocalAudioCatalog.refreshMediaIndex] ended.
enum MediaIndexRefresh {
  /// The system finished indexing the requested folders.
  done,

  /// The wait ran out; the system may still be indexing.
  timedOut,

  /// The system refused or the request failed.
  failed,

  /// This Android version cannot index a folder on request.
  unsupported,
}

/// How the user picks a music folder on this platform.
enum FolderChoice {
  /// Any folder, in the system folder dialog (Linux).
  systemDialog,

  /// The folders MediaStore found, in a sheet (Android).
  mediaStoreSheet,

  /// The Files folder picker (iOS).
  filesDialog,
}

/// Lists the audio of a folder and answers the platform questions around
/// choosing music folders. Linux and iOS walk the file system; Android asks
/// MediaStore.
abstract interface class LocalAudioCatalog {
  /// Lists [root]. [excludedKeys] are folder keys relative to [root] (the
  /// root's own empty key is never passed). [skipShorterThanMs] is the
  /// Android pre-filter (0 = off). [respectNomedia] makes the file walk skip
  /// a folder (and everything below it) that holds a file named `.nomedia`;
  /// Android ignores it because MediaStore already honours the file. Failures
  /// are reported in the result (`reachable` false with an
  /// [UnreachableReason]); this never throws for a platform failure.
  Future<AudioListing> listAudio({
    required String root,
    required Set<String> excludedKeys,
    int skipShorterThanMs = 0,
    bool respectNomedia = false,
  });

  /// Android: MediaStore folders that hold audio. Elsewhere: listed, empty.
  /// A listed empty result means the index holds no usable audio after the
  /// junk, app-data and short-file filters; files shorter than
  /// [minDurationMs] are not counted (0 = off). Failures come back as
  /// [AudioFoldersFailed]; this never throws for a platform failure.
  Future<AudioFoldersResult> audioFolders({int minDurationMs = 30000});

  /// Android: asks the system media index to scan the top-level folders of
  /// [volumeRoots] plus the chosen [folders], and waits for it. Never throws
  /// for a platform failure. Elsewhere: throws [UnsupportedError].
  Future<MediaIndexRefresh> refreshMediaIndex({
    required List<String> volumeRoots,
    required List<String> folders,
  });

  /// Linux: `XDG_MUSIC_DIR`, else `~/Music`. Android: `<internal>/Music` when
  /// it holds audio. iOS: the app's `Documents`. Null when there is no
  /// suggestion.
  Future<String?> suggestedMusicFolder();

  /// Resolves links, drops a trailing slash; falls back to the normalised
  /// path when resolving fails.
  Future<String> canonicalize(String path);

  FolderChoice get folderChoice;

  /// Picks an exclusion without retaining access. Unsupported on Android.
  Future<String?> pickFolder({String? initialDirectory});

  /// Keeps access while the caller validates and stores the picked path.
  Future<String?> pickMusicFolder({String? initialDirectory});
  Uint8List? takeBookmark(String path);
  Future<List<FolderAccess>> openAccess(
    List<({int id, Uint8List bookmark, String root})> folders,
  );
  Future<void> adoptAccess(int id, String path);
  Future<void> closeAccess(int id);
  Future<void> keepOffline(
    List<({String root, List<String> excluded})> folders,
  );
}

class FolderAccess {
  const FolderAccess({
    required this.id,
    required this.ok,
    this.path,
    this.bookmark,
  });
  final int id;
  final bool ok;
  final String? path;

  /// Replacement when a bookmark is stale or its folder moved.
  final Uint8List? bookmark;
}

/// Platforms whose folder picker needs no persistent grants.
mixin NoFolderAccess {
  Future<String?> pickFolder({String? initialDirectory});
  Future<String?> pickMusicFolder({String? initialDirectory}) =>
      pickFolder(initialDirectory: initialDirectory);
  Uint8List? takeBookmark(String path) => null;
  Future<List<FolderAccess>> openAccess(
    List<({int id, Uint8List bookmark, String root})> folders,
  ) async => const [];
  Future<void> adoptAccess(int id, String path) async {}
  Future<void> closeAccess(int id) async {}
  Future<void> keepOffline(
    List<({String root, List<String> excluded})> folders,
  ) async {}
}
