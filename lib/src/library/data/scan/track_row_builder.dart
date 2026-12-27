import 'package:drift/drift.dart' show Value;

import '../../../database/database.dart';
import '../../../media/domain/library_keys.dart';
import '../../../storage/domain/local_folder_listing.dart';
import '../../domain/scan/artist_split.dart';
import '../../domain/scan/lrc_match.dart';
import '../../domain/scan/native_failure.dart';
import '../../domain/scan/read_rules.dart';
import '../../domain/scan/release_type.dart';
import '../../domain/scan/scan_diff.dart';
import '../../domain/scan/scan_folder.dart';
import '../../domain/scan/scan_versions.dart';
import '../../domain/scan/tag_read.dart';
import '../../domain/tags/extra_tags.dart';
import '../../../foundation/path/posix_path.dart';
import '../../../foundation/text/text_fold.dart' show stripInvisible;

/// What to write to `track_details` for a track.
class DetailsPatch {
  const DetailsPatch({
    this.comment = const Value.absent(),
    this.extraTags = const Value.absent(),
    required this.lrcLocator,
    required this.lrcRevision,
    this.preserveLrc = false,
  });

  /// Absent leaves the stored comment alone (sidecar-only updates).
  final Value<String?> comment;

  /// Absent leaves `extra_tags` alone (sidecar-only updates). A tag read
  /// always sets it, null included, so a field removed from the file goes.
  final Value<String?> extraTags;
  final String? lrcLocator;
  final String? lrcRevision;

  /// When true, leaves stored `lrc_locator` and `lrc_revision` untouched
  /// (used when a write does not own sidecar metadata).
  final bool preserveLrc;
}

/// One track row ready for the writer.
class BuiltTrack {
  const BuiltTrack({required this.row, required this.names, this.details});

  final TracksCompanion row;

  /// Artists, composers and genres of the track, for the child tables.
  final TrackNames names;

  /// Null leaves `track_details` alone.
  final DetailsPatch? details;
}

String? _blank(String? s) {
  final t = s?.trim();
  // Invisible-only text (zero-width space etc.) counts as no value.
  return t == null || stripInvisible(t).trim().isEmpty ? null : t;
}

String? _joined(List<String> values) {
  final parts = [for (final v in values) ?_blank(v)];
  return parts.isEmpty ? null : parts.join('; ');
}

/// What a listing said about a song whose tags were not read; null when it
/// said nothing.
TagFields? listedFields({String? title, String? artist, int? durationMs}) {
  final name = _blank(title), by = _blank(artist);
  return name == null && by == null && durationMs == null
      ? null
      : TagFields(title: name, artists: [?by], durationMs: durationMs);
}

/// Builds the row for [file] from its tag [read], following the stored-column
/// rule of `docs/library.md` (every derived column comes
/// from the `media/domain/library_keys.dart` functions).
///
/// A [TagRead] with an error gives a filename-only row: a permanent error
/// records the current pass versions, a transient one leaves `tags_version`
/// at 0 and mtime, size and revision NULL so the next scan reads the file
/// again. An existing row with a transient error is never written (throws
/// [ArgumentError]: the caller skips it).
///
/// `cover_scan_version` is reset to 0 for a new row and when the revision
/// changed, and left alone otherwise (a keys-only re-read keeps covers).
BuiltTrack buildTrackRow({
  required ScanFolder folder,
  required ListedFile file,
  required TagRead read,
  required int now,
  LrcMatch? lrc,
  StoredTrackRow? stored,
  LibraryReadRules? readRules,
  TagFields? overrideFields,
}) {
  return buildSnapshotRow(
    sourceId: folder.sourceId,
    sourceUid: folder.sourceUid,
    locator: file.locator,
    relPath: file.locator,
    mtimeMs: file.mtimeMs,
    sizeBytes: file.sizeBytes,
    revision: revisionOf(file.mtimeMs, file.sizeBytes),
    read: read,
    now: now,
    lrc: lrc,
    stored: stored,
    readRules: readRules,
    tagsVersion: tagsPassVersion,
    overrideFields: overrideFields,
  );
}

BuiltTrack buildSnapshotRow({
  String? uid,
  required int sourceId,
  required String sourceUid,
  required String locator,
  required String relPath,
  required int? mtimeMs,
  required int? sizeBytes,
  required String? revision,
  required TagRead read,
  required int now,
  required int tagsVersion,
  LrcMatch? lrc,
  StoredTrackRow? stored,
  LibraryReadRules? readRules,
  TagFields? overrideFields,
  TagFields? standIn,
  bool preserveLrcOnDetails = false,
  bool forceWriteDetails = false,
  bool editedDescription = false,
}) {
  final rules = readRules ?? LibraryReadRules.defaults;
  final splitRules = rules.artistSplit;
  final error = read.error;
  if (error != null && error.transient && stored != null) {
    throw ArgumentError('a transient error on an existing row is not written');
  }
  final f = overrideFields ?? (error == null ? read.fields : null);
  final transientNew = error != null && error.transient;

  // [standIn] fills only what the read leaves blank, a failed read too.
  final title =
      _blank(f?.title) ?? _blank(standIn?.title) ?? fileStemOf(locator);
  var rawArtists = [for (final a in f?.artists ?? const <String>[]) ?_blank(a)];
  if (rawArtists.isEmpty) {
    rawArtists = [
      for (final a in standIn?.artists ?? const <String>[]) ?_blank(a),
    ];
  }
  final trackArtistNames = artistsForRow(rawArtists, rules: splitRules);
  final names = [for (final a in trackArtistNames) a.name];
  final rawAlbumArtists = [
    for (final a in f?.albumArtists ?? const <String>[]) ?_blank(a),
  ];
  final albumArtist = _joined(rawAlbumArtists);
  final taggedOwners = artistsForRow(rawAlbumArtists, rules: splitRules);
  final albumText = _blank(f?.album);
  final albumKey = albumText == null
      ? null
      : albumKeyFor(
          album: albumText,
          albumArtists: [for (final o in taggedOwners) o.name],
          artists: names,
          compilation: f?.compilation,
        );
  final album = albumKey == null ? null : albumText;
  // Owners of the album (membership only): the album-artist tag split with the
  // artist rules, else (also when the tag splits to nothing) the first track
  // artist. VA albums have no owner rows (D8). Only tracks that have an album
  // key.
  final albumOwners = albumKey == null || albumKey.isVa
      ? const <TrackName>[]
      : taggedOwners.isNotEmpty
      ? taggedOwners
      : trackArtistNames.take(1).toList();
  // Genres split with the genre rules; names without a key are dropped.
  final genreNames = artistsForRow([
    for (final g in f?.genres ?? const <String>[]) ?_blank(g),
  ], rules: rules.genreSplit);
  final genreText = genreNames.isEmpty
      ? null
      : genreNames.map((g) => g.name).join('; ');
  final genre = genreText;
  final rawComposers = [
    for (final c in f?.composers ?? const <String>[]) ?_blank(c),
  ];
  final composerNames = artistsForRow(rawComposers, rules: splitRules);
  final albumArtistForSearch =
      albumArtist ?? (names.isEmpty ? null : names.first);
  final tagLanguage = languageKey(f?.languageTag);
  final detectedLanguage = languageKey(f?.detectedLanguage);
  // `detectedOnly` is never applied: the reader detects a language only for
  // files without a language tag, so it would blank every tagged file. It
  // behaves as the default until the reader can detect on request.
  final tagOnly = rules.languageSource == LanguageSource.tagOnly;
  final language = tagOnly ? tagLanguage : tagLanguage ?? detectedLanguage;
  final languageFromTag = tagLanguage != null;

  final resetCovers = stored == null || stored.revision != revision;

  final row = TracksCompanion(
    uid: Value(uid ?? trackUid(sourceUid, locator)),
    sourceId: Value(sourceId),
    locator: Value(locator),
    relPath: Value(relPath),
    revision: Value(transientNew ? null : revision),
    mtimeMs: Value(transientNew ? null : mtimeMs),
    sizeBytes: Value(transientNew ? null : sizeBytes),
    songKey: Value(songKey(title: title, artists: names)),
    // Same-song key of duplicate hiding; rewritten on every read.
    nameKey: Value(groupKey(fileStemOf(locator))),
    title: Value(title),
    titleSort: Value(sortForm(_blank(f?.titleSort) ?? title)),
    titleSearch: Value(searchForm(title)),
    artist: Value(rawArtists.isEmpty ? null : rawArtists.join('; ')),
    album: Value(album),
    albumArtist: Value(albumArtist),
    genre: Value(genre),
    composer: Value(rawComposers.isEmpty ? null : rawComposers.join('; ')),
    language: Value(language),
    artistSort: Value(_sortOrNull(f?.artistSort)),
    albumSort: Value(_sortOrNull(f?.albumSort)),
    artistSearch: Value(names.isEmpty ? null : searchForm(names.join(' '))),
    albumSearch: Value(album == null ? null : searchForm(album)),
    albumArtistSearch: Value(
      albumArtistForSearch == null ? null : searchForm(albumArtistForSearch),
    ),
    genreSearch: Value(genre == null ? null : searchForm(genre)),
    composerSearch: Value(
      composerNames.isEmpty
          ? null
          : searchForm(composerNames.map((c) => c.name).join(' ')),
    ),
    languageDetected: Value(!languageFromTag && language != null ? 1 : 0),
    albumArtistKey: Value(albumKey?.artistKey),
    albumTitleKey: Value(albumKey?.titleKey),
    albumBaseArtistKey: Value(albumKey?.artistKey),
    albumBaseTitleKey: Value(albumKey?.titleKey),
    trackNo: Value(f?.trackNo),
    trackTotal: Value(f?.trackTotal),
    discNo: Value(f?.discNo),
    discTotal: Value(f?.discTotal),
    year: Value(f?.year),
    durationMs: Value(f?.durationMs ?? standIn?.durationMs),
    bitrate: Value(f?.bitrate),
    sampleRate: Value(f?.sampleRate),
    bitDepth: Value(f?.bitDepth),
    channels: Value(f?.channels),
    codec: Value(_blank(f?.codec)),
    compilation: Value(f?.compilation),
    releaseType: Value(f == null ? null : normalizeReleaseType(f.releaseTypes)),
    mbAlbumId: Value(_blank(f?.mbAlbumId)),
    tagsVersion: Value(transientNew ? 0 : tagsVersion),
    keysVersion: const Value(libraryKeysVersion),
    scanError: Value(error?.kind),
    coverScanVersion: resetCovers ? const Value(0) : const Value.absent(),
    coverError: resetCovers ? const Value(null) : const Value.absent(),
    addedAt: Value(now),
    updatedAt: Value(now),
  );

  final comment = _blank(f?.comment);
  final extraTags = encodeExtraTags(
    editedDescription: editedDescription,
    releaseDate: f?.releaseDate,
    description: f?.description,
    rgTrackGain: f?.rgTrackGain,
    rgTrackKind: f?.rgTrackKind,
    rgTrackPeak: f?.rgTrackPeak,
    rgAlbumGain: f?.rgAlbumGain,
    rgAlbumKind: f?.rgAlbumKind,
    rgAlbumPeak: f?.rgAlbumPeak,
  );
  final writeDetails =
      forceWriteDetails ||
      comment != null ||
      extraTags != null ||
      lrc != null ||
      (stored?.hasDetails ?? false);
  return BuiltTrack(
    row: row,
    names: TrackNames({
      TrackNameTable.artists: trackArtistNames,
      TrackNameTable.albumArtists: albumOwners,
      TrackNameTable.composers: composerNames,
      TrackNameTable.genres: genreNames,
    }),
    details: writeDetails
        ? DetailsPatch(
            comment: Value(comment),
            extraTags: Value(extraTags),
            lrcLocator: lrc?.locator,
            lrcRevision: lrc?.revision,
            preserveLrc: preserveLrcOnDetails,
          )
        : null,
  );
}

String? _sortOrNull(String? tag) {
  final t = _blank(tag);
  return t == null ? null : sortForm(t);
}

/// Whether [failure] makes the read a "not listed" case rather than a row.
bool isNotListed(NativeFailure? failure) => failure?.isNotFound ?? false;
