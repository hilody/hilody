import '../../platform/domain/local_audio_catalog.dart';

/// An audio file of a listing, addressed by its locator (the path relative to
/// the music folder, `/` separators, no leading `/`).
class ListedFile {
  const ListedFile({
    required this.locator,
    required this.sizeBytes,
    required this.mtimeMs,
    this.durationMs,
  });

  final String locator;
  final int sizeBytes;
  final int mtimeMs;

  /// Known only where the platform index has it (Android MediaStore).
  final int? durationMs;

  @override
  String toString() => 'ListedFile($locator)';
}

/// A `.lrc` sidecar of a listing.
class ListedLyrics {
  const ListedLyrics({
    required this.locator,
    required this.sizeBytes,
    required this.mtimeMs,
  });

  final String locator;
  final int sizeBytes;
  final int mtimeMs;
}

/// What one listing of a music folder found, with every path turned into a
/// locator and the platform's counts carried over for the scan report.
class SourceListing {
  const SourceListing({
    this.reachable = true,
    this.unreachableReason = UnreachableReason.missing,
    this.files = const [],
    this.lyrics = const {},
    this.uncertainPrefixes = const [],
    this.unreadableDirs = const [],
    this.unstattable = const {},
    this.excludedOut = 0,
    this.skippedOut = 0,
    this.shortOut = 0,
    this.ruleOut = 0,
    this.skippedLinks = 0,
    this.undecodableNames = 0,
    this.undecodableSampleDirs = const [],
    this.droppedOutsideRoot = 0,
  });

  /// A root that could not be read: nothing may be concluded about its rows.
  const SourceListing.unreachable([
    UnreachableReason reason = UnreachableReason.missing,
  ]) : this(reachable: false, unreachableReason: reason);

  final bool reachable;

  /// Meaningful only when [reachable] is false.
  final UnreachableReason unreachableReason;
  final List<ListedFile> files;

  /// `.lrc` sidecars by the folder key of their folder (`''` for the root).
  final Map<String, List<ListedLyrics>> lyrics;

  /// Locator prefixes whose content is unknown: unreadable and empty
  /// folders, each with a trailing `/` (`''` stands for the whole root).
  /// Stored rows under a prefix are never marked missing.
  final List<String> uncertainPrefixes;

  /// Absolute paths of the folders below the root that could not be listed.
  /// Their prefixes are in [uncertainPrefixes] too.
  final List<String> unreadableDirs;

  /// Locators the platform saw but could not stat (broken links).
  final Set<String> unstattable;

  final int excludedOut;
  final int skippedOut;
  final int shortOut;

  /// Items removed by the format, size and `.nomedia` scan rules. Kept apart
  /// from [filteredOut] on purpose: a listing emptied only by these rules
  /// must still trip the empty-root guard (rows are kept, not marked
  /// missing), because a bad rule value must never empty the library.
  final int ruleOut;
  final int skippedLinks;
  final int undecodableNames;
  final List<String> undecodableSampleDirs;

  /// Listed paths that were not under the root and were dropped.
  final int droppedOutsideRoot;

  /// A copy with [files] instead of the listed ones and [extraRuleOut] more
  /// items counted in [ruleOut]; everything else is carried over.
  SourceListing withFiles(List<ListedFile> files, {int extraRuleOut = 0}) =>
      SourceListing(
        reachable: reachable,
        unreachableReason: unreachableReason,
        files: files,
        lyrics: lyrics,
        uncertainPrefixes: uncertainPrefixes,
        unreadableDirs: unreadableDirs,
        unstattable: unstattable,
        excludedOut: excludedOut,
        skippedOut: skippedOut,
        shortOut: shortOut,
        ruleOut: ruleOut + extraRuleOut,
        skippedLinks: skippedLinks,
        undecodableNames: undecodableNames,
        undecodableSampleDirs: undecodableSampleDirs,
        droppedOutsideRoot: droppedOutsideRoot,
      );

  /// What the user's own settings removed (exclusions and the short-file
  /// filter). Only this may switch off the empty-root guard; [ruleOut] never
  /// does.
  int get filteredOut => excludedOut + shortOut;
}

/// The locator of [path] below [root], or null when [path] is not strictly
/// inside [root] or has an empty, `.` or `..` segment. Never throws.
String? toLocator(String root, String path) {
  final prefix = root.endsWith('/') ? root : '$root/';
  if (!path.startsWith(prefix) || path.length == prefix.length) return null;
  final locator = path.substring(prefix.length);
  for (final segment in locator.split('/')) {
    if (segment.isEmpty || segment == '.' || segment == '..') return null;
  }
  return locator;
}

/// Whether [locator] lies in the folder [key] (`''` is the whole root).
bool isUnderFolderKey(String locator, String key) =>
    key.isEmpty || locator.startsWith('$key/');

/// Whether a music folder is still there, asked after a pass saw files
/// vanish (see `LocalFolderSource.presenceCheck`).
class RootPresence {
  const RootPresence({
    required this.present,
    this.lostPrefixes = const [],
    this.mountsUnreadable = false,
  });

  /// The folder exists, has content and (on Linux) the mount it sat on is
  /// still mounted. False: nothing may be concluded about files under it.
  final bool present;

  /// Locator prefixes (with trailing `/`) of mounts nested inside the folder
  /// that disappeared; files under them are not known to be gone.
  final List<String> lostPrefixes;

  /// The mount table could not be read, so the mount checks did not run and
  /// only the "folder lists an entry" rule protected the rows.
  final bool mountsUnreadable;

  bool isLost(String locator) {
    for (final p in lostPrefixes) {
      if (locator.startsWith(p)) return true;
    }
    return false;
  }
}
