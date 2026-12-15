import '../../../media/domain/remote_covers.dart';

/// One album of the Albums list. [key] is the encoded `AlbumKey`.
class AlbumSummary {
  const AlbumSummary({
    required this.key,
    required this.title,
    required this.artist,
    this.isVa = false,
    required this.year,
    required this.trackCount,
    required this.durationMs,
    required this.coverKey,
    this.remoteCover,
    required this.addedAt,
    this.maxTrackNo,
    this.releaseType,
  });

  final String key;
  final String title;
  final String? artist;

  /// Whether this is a Various Artists album (`AlbumKey.isVa`).
  final bool isVa;
  final int? year;
  final int trackCount;
  final int durationMs;
  final String? coverKey;
  final RemoteCoverRef? remoteCover;
  String? get coverUrl => remoteCover?.url;
  final int addedAt;

  /// The largest track number of the album's tracks (null when none has
  /// one): the width of the number column on its page.
  final int? maxTrackNo;

  /// Canonical release type (`album`, `single`, `ep`, ...), populated only by
  /// artist-page queries (null in general album lists).
  final String? releaseType;

  @override
  bool operator ==(Object other) =>
      other is AlbumSummary &&
      other.key == key &&
      other.title == title &&
      other.artist == artist &&
      other.isVa == isVa &&
      other.year == year &&
      other.trackCount == trackCount &&
      other.durationMs == durationMs &&
      other.remoteCover == remoteCover &&
      other.coverKey == coverKey &&
      other.addedAt == addedAt &&
      other.maxTrackNo == maxTrackNo &&
      other.releaseType == releaseType;

  @override
  int get hashCode => Object.hash(
    key,
    title,
    artist,
    isVa,
    year,
    trackCount,
    durationMs,
    coverKey,
    remoteCover,
    addedAt,
    maxTrackNo,
    releaseType,
  );
}

/// Which name list of a track an artist summary groups over.
enum ArtistRole { artist, composer, albumArtist }

/// One artist of the Artists list. [key] is the encoded `ArtistKey`.
class ArtistSummary {
  const ArtistSummary({
    required this.key,
    required this.name,
    required this.trackCount,
    required this.albumCount,
    required this.durationMs,
    required this.coverKey,
    this.remoteCover,
  });

  final String key;
  final String name;
  final int trackCount;
  final int albumCount;
  final int durationMs;
  final String? coverKey;
  final RemoteCoverRef? remoteCover;
  String? get coverUrl => remoteCover?.url;

  @override
  bool operator ==(Object other) =>
      other is ArtistSummary &&
      other.key == key &&
      other.name == name &&
      other.trackCount == trackCount &&
      other.albumCount == albumCount &&
      other.durationMs == durationMs &&
      other.remoteCover == remoteCover &&
      other.coverKey == coverKey;

  @override
  int get hashCode => Object.hash(
    key,
    name,
    trackCount,
    albumCount,
    durationMs,
    coverKey,
    remoteCover,
  );
}

/// One genre of the Genres list.
class GenreSummary {
  const GenreSummary({
    required this.key,
    required this.name,
    required this.trackCount,
  });

  final String key;
  final String name;
  final int trackCount;

  @override
  bool operator ==(Object other) =>
      other is GenreSummary &&
      other.key == key &&
      other.name == name &&
      other.trackCount == trackCount;

  @override
  int get hashCode => Object.hash(key, name, trackCount);
}

/// One language of the Languages list; [code] null groups tracks without one.
class LanguageSummary {
  const LanguageSummary({required this.code, required this.trackCount});

  final String? code;
  final int trackCount;

  @override
  bool operator ==(Object other) =>
      other is LanguageSummary &&
      other.code == code &&
      other.trackCount == trackCount;

  @override
  int get hashCode => Object.hash(code, trackCount);
}
