import '../../../storage/domain/local_folder_listing.dart';
import 'lrc_match.dart';

/// A stored `tracks` row of one source, as far as the diff needs it.
class StoredTrackRow {
  const StoredTrackRow({
    required this.id,
    required this.locator,
    required this.status,
    this.mtimeMs,
    this.sizeBytes,
    this.revision,
    this.tagsVersion = 0,
    this.keysVersion = 0,
    this.lrcLocator,
    this.lrcRevision,
    this.hasDetails = false,
    this.durationMs,
    this.albumBaseTitleKey,
    this.hasError = false,
    this.excluded = false,
  });

  final int id;

  final String locator;

  /// `present` or `missing` (hidden and remote rows are not read).
  final String status;
  final int? mtimeMs;
  final int? sizeBytes;
  final String? revision;
  final int tagsVersion;
  final int keysVersion;
  final String? lrcLocator;
  final String? lrcRevision;

  /// Whether a `track_details` row exists.
  final bool hasDetails;

  /// Stored length in milliseconds; null or 0 when unknown.
  final int? durationMs;

  /// Stored `album_base_title_key`, so the tag pass can notify album passes
  /// when a track's album changes or the track goes missing.
  final String? albumBaseTitleKey;

  /// Whether the row records a tag or cover error.
  final bool hasError;

  /// Whether the user excluded the song.
  final bool excluded;

  bool get isPresent => status == 'present';
}

/// A listed file the tag pass has to read.
class ScanRead {
  const ScanRead({required this.file, this.stored, this.lrc});

  final ListedFile file;

  /// Null for a file with no stored row.
  final StoredTrackRow? stored;
  final LrcMatch? lrc;
}

/// An unchanged file whose `.lrc` sidecar was added, changed or removed.
class LrcUpdate {
  const LrcUpdate({required this.row, required this.lrc});

  final StoredTrackRow row;

  /// Null: the sidecar is gone, clear it.
  final LrcMatch? lrc;
}

/// What a scan has to do for one music folder.
class ScanDiff {
  const ScanDiff({
    this.toRead = const [],
    this.unchanged = 0,
    this.lrcUpdates = const [],
    this.missingCandidates = const [],
    this.shortDropped = const [],
    this.rootSuspect = false,
    this.uncertainKept = 0,
  });

  final List<ScanRead> toRead;
  final int unchanged;
  final List<LrcUpdate> lrcUpdates;

  /// Ids of stored `present` rows that are no longer listed.
  final List<int> missingCandidates;

  /// Ids of unchanged `present` rows whose stored length is below the
  /// minimum duration: they are dropped like a short file read by the tag
  /// pass (missing candidates, counted as filtered out).
  final List<int> shortDropped;

  /// The listing is reachable but empty although rows exist, and no filter of
  /// the user explains it: no row may be marked missing.
  final bool rootSuspect;

  /// Stored `present` rows that are not listed but kept: they lie under a
  /// folder that could not be listed or could not be stat'ed. They were not
  /// read this pass.
  final int uncertainKept;
}

bool _under(String locator, List<String> prefixes) {
  for (final p in prefixes) {
    if (locator.startsWith(p)) return true;
  }
  return false;
}

/// Compares [listing] with the stored rows of the source. Pure (the caller
/// runs it in an isolate for big sources).
///
/// A file is read when it is new, its size or mtime differ, its
/// `tags_version` or `keys_version` is below the given one, its row is
/// `missing` (listed again: revive), [full] is set, or [retryErrors] is set and
/// its row records an error (the cause may be gone with no change of mtime,
/// a permission given back for one). A `present` row that
/// is not listed becomes a missing candidate unless it lies under an
/// uncertain folder or could not be stat'ed. Nothing at all is concluded
/// from an unreachable listing, and a reachable but empty one with
/// `filteredOut == 0` and stored `present` rows is [ScanDiff.rootSuspect].
ScanDiff diffScan(
  SourceListing listing,
  List<StoredTrackRow> stored, {
  required int tagsVersion,
  required int keysVersion,
  bool full = false,
  bool retryErrors = false,
  int minDurationMs = 0,
}) {
  if (!listing.reachable) return const ScanDiff();
  final byLocator = {for (final r in stored) r.locator: r};
  final lyrics = LyricsIndex(listing.lyrics);
  final toRead = <ScanRead>[];
  final lrcUpdates = <LrcUpdate>[];
  final listed = <String>{};
  final shortDropped = <int>[];
  var unchanged = 0;
  for (final file in listing.files) {
    listed.add(file.locator);
    final row = byLocator[file.locator];
    final lrc = lyrics.match(file.locator);
    final mustRead =
        full ||
        row == null ||
        !row.isPresent ||
        (retryErrors && row.hasError) ||
        row.mtimeMs != file.mtimeMs ||
        row.sizeBytes != file.sizeBytes ||
        row.tagsVersion < tagsVersion ||
        row.keysVersion < keysVersion;
    if (mustRead) {
      toRead.add(ScanRead(file: file, stored: row, lrc: lrc));
      continue;
    }
    final stored = row.durationMs;
    if (minDurationMs > 0 &&
        stored != null &&
        stored > 0 &&
        stored < minDurationMs) {
      // Not re-read, so the tag pass would never see that the rule got
      // stricter: judge it by the length it stored.
      shortDropped.add(row.id);
      continue;
    }
    unchanged++;
    if (row.lrcLocator != lrc?.locator || row.lrcRevision != lrc?.revision) {
      lrcUpdates.add(LrcUpdate(row: row, lrc: lrc));
    }
  }
  final present = [
    for (final r in stored)
      if (r.isPresent) r,
  ];
  if (listing.files.isEmpty && listing.filteredOut == 0 && present.isNotEmpty) {
    return ScanDiff(
      toRead: toRead,
      unchanged: unchanged,
      lrcUpdates: lrcUpdates,
      shortDropped: shortDropped,
      rootSuspect: true,
    );
  }
  final candidates = <int>[];
  var uncertainKept = 0;
  for (final r in present) {
    if (listed.contains(r.locator)) continue;
    if (listing.unstattable.contains(r.locator) ||
        _under(r.locator, listing.uncertainPrefixes)) {
      uncertainKept++;
    } else {
      candidates.add(r.id);
    }
  }
  return ScanDiff(
    toRead: toRead,
    unchanged: unchanged,
    lrcUpdates: lrcUpdates,
    missingCandidates: candidates,
    shortDropped: shortDropped,
    uncertainKept: uncertainKept,
  );
}
