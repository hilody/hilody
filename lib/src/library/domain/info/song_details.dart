import 'package:collection/collection.dart';

import '../../../media/domain/library_keys.dart';
import '../../../media/domain/remote_track_info.dart';
import '../../../media/domain/track_id.dart';
import '../browse/menu_targets.dart';
import '../tags/extra_tags.dart' show ReplayGainKind;
import '../tags/track_edits.dart' show TrackEditField;
import 'release_date.dart';

/// Whether the file was seen in the last complete scan; `remote` for a song of
/// a plugin source, which has no file at all.
enum SongFileStatus { present, missing, remote }

/// Everything the song info page shows about one track, except the favorite
/// mark (the UI reads that from the favorites provider). Compared by value,
/// artists included, so a stream of it drops identical emissions.
class SongDetails {
  const SongDetails({
    required this.id,
    required this.title,
    required this.status,
    required this.addedAt,
    required this.folder,
    this.coverKey,
    this.artists = const [],
    this.artistText,
    this.album,
    this.albumKey,
    this.albumArtist,
    this.albumArtistKey,
    this.albumArtistDisplay,
    this.albumArtists = const [],
    this.isVa = false,
    this.genre,
    this.genreKey,
    this.genres = const [],
    this.composer,
    this.composers = const [],
    this.year,
    this.releaseDate,
    this.trackNo,
    this.trackTotal,
    this.discNo,
    this.discTotal,
    this.language,
    this.languageDetected = false,
    this.comment,
    this.description,
    this.lrcLocator,
    this.durationMs,
    this.codec,
    this.format,
    this.bitrate,
    this.sampleRate,
    this.bitDepth,
    this.channels,
    this.rgTrackGain,
    this.rgTrackKind,
    this.rgTrackPeak,
    this.rgAlbumGain,
    this.rgAlbumKind,
    this.rgAlbumPeak,
    this.path,
    this.remote,
    this.sourceName,
    this.sourceRoot,
    this.cloudKind,
    this.cloudSongId,
    this.cloudTagsPending = false,
    this.sizeBytes,
    this.mtimeMs,
    this.missingSince,
    this.scanError,
    this.rating,
    this.playCount = 0,
    this.skipCount = 0,
    this.firstPlayedAt,
    this.lastPlayedAt,
    this.editedFields = const {},
    this.inLibrary = true,
  });

  final TrackId id;
  final String title;
  final String? coverKey;

  final List<ArtistRef> artists;

  /// `tracks.artist` for a plugin song (its links are cut from this text) and
  /// for a song without `track_artists` rows; null otherwise.
  final String? artistText;

  final String? album;
  final AlbumKey? albumKey;

  /// Album artist as tagged, kept even when it equals a track artist.
  final String? albumArtist;

  /// Null without an album artist tag, even if the album has a key.
  final ArtistKey? albumArtistKey;

  final String? albumArtistDisplay;

  /// Distinct album artists in tag order (`track_album_artists`); empty for VA.
  final List<ArtistRef> albumArtists;

  /// Whether the track's album is a Various Artists album (`AlbumKey.isVa`).
  final bool isVa;

  final String? genre;
  final String? genreKey;

  /// Genres in tag order (`track_genres`).
  final List<GenreRef> genres;

  final String? composer;

  /// Composers in tag order (`track_composers`).
  final List<ArtistRef> composers;
  final int? year;

  final ReleaseDate? releaseDate;
  final int? trackNo;
  final int? trackTotal;
  final int? discNo;
  final int? discTotal;
  final String? language;

  final bool languageDetected;
  final String? comment;
  final String? description;

  final String? lrcLocator;
  final int? durationMs;
  final String? codec;

  final String? format;
  final int? bitrate;
  final int? sampleRate;
  final int? bitDepth;
  final int? channels;
  final double? rgTrackGain;
  final ReplayGainKind? rgTrackKind;
  final double? rgTrackPeak;
  final double? rgAlbumGain;
  final ReplayGainKind? rgAlbumKind;
  final double? rgAlbumPeak;

  /// Absolute path without a CUE `#n` suffix; null when the source has no
  /// mounted local root.
  final String? path;

  /// Where an online song came from and the links the plugin gave (as
  /// stored); null for a local song and for a plugin row without a source.
  final RemoteTrackInfo? remote;

  /// For navigation only: `songCount` is not counted and stays 0.
  final FolderRef? folder;
  final String? sourceName;
  final String? sourceRoot;
  final String? cloudKind, cloudSongId;
  final bool cloudTagsPending;
  final int? sizeBytes;
  final int? mtimeMs;
  final int addedAt;
  final SongFileStatus status;
  final int? missingSince;
  final String? scanError;
  final int? rating;
  final int playCount;
  final int skipCount;
  final int? firstPlayedAt;
  final int? lastPlayedAt;

  /// Fields holding an edit saved in Hilody.
  final Set<TrackEditField> editedFields;

  /// Whether the track is listed in the Library (`tracks.lib`).
  final bool inLibrary;

  /// Cover placeholder seed; same rule as `TrackInfo.coverSeed`.
  String get coverSeed => albumKey?.encode() ?? title;

  List<Object?> get _props => [
    id,
    title,
    coverKey,
    artists,
    artistText,
    album,
    albumKey,
    albumArtist,
    albumArtistKey,
    albumArtistDisplay,
    albumArtists,
    isVa,
    genre,
    genreKey,
    genres,
    composer,
    composers,
    year,
    releaseDate,
    trackNo,
    trackTotal,
    discNo,
    discTotal,
    language,
    languageDetected,
    comment,
    description,
    lrcLocator,
    durationMs,
    codec,
    format,
    bitrate,
    sampleRate,
    bitDepth,
    channels,
    rgTrackGain,
    rgTrackKind,
    rgTrackPeak,
    rgAlbumGain,
    rgAlbumKind,
    rgAlbumPeak,
    path,
    remote,
    folder,
    sourceName,
    sourceRoot,
    cloudKind,
    cloudSongId,
    cloudTagsPending,
    sizeBytes,
    mtimeMs,
    addedAt,
    status,
    inLibrary,
    missingSince,
    scanError,
    rating,
    playCount,
    skipCount,
    firstPlayedAt,
    lastPlayedAt,
    // In one order: two equal sets are one value.
    [
      for (final f in TrackEditField.values)
        if (editedFields.contains(f)) f,
    ],
  ];

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! SongDetails) return false;
    final a = _props, b = other._props;
    for (var i = 0; i < a.length; i++) {
      final x = a[i], y = b[i];
      if (x is List && y is List) {
        if (!const ListEquality<Object?>().equals(x, y)) return false;
      } else if (x != y) {
        return false;
      }
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAll([
    for (final p in _props) p is List ? Object.hashAll(p) : p,
  ]);
}
