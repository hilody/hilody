import 'package:collection/collection.dart';

import '../../../media/domain/library_keys.dart';
import 'browse_items.dart';

/// An artist named on a track (or as album artist).
class ArtistRef {
  const ArtistRef(this.key, this.name);

  final ArtistKey key;
  final String name;

  @override
  bool operator ==(Object other) =>
      other is ArtistRef && other.key == key && other.name == name;

  @override
  int get hashCode => Object.hash(key, name);
}

/// A folder of a path-based source, for "show folder" links. [folderKey] is
/// the relative path (`''` = the music folder); [name] is its last segment,
/// or the source name for the music folder itself.
class FolderRef {
  const FolderRef({
    required this.sourceId,
    required this.sourceUid,
    required this.folderKey,
    required this.name,
    required this.songCount,
    this.wholeName = false,
  });

  final int sourceId;
  final String sourceUid;
  final String folderKey;
  final String name;

  /// [name] is the whole line of the folder: [folderKey] is an id.
  final bool wholeName;

  /// Files of the request that sit directly in this folder.
  final int songCount;

  @override
  bool operator ==(Object other) =>
      other is FolderRef &&
      other.sourceId == sourceId &&
      other.sourceUid == sourceUid &&
      other.folderKey == folderKey &&
      other.name == name &&
      other.wholeName == wholeName &&
      other.songCount == songCount;

  @override
  int get hashCode =>
      Object.hash(sourceId, sourceUid, folderKey, name, wholeName, songCount);
}

/// Where "Đi tới" of a track leads.
class TrackLinks {
  const TrackLinks({
    required this.albumKey,
    required this.albumTitle,
    required this.artists,
    required this.albumArtists,
    required this.folder,
    this.filePath,
    this.sourceName,
    this.sourceRemoved = false,
    this.inLibrary = true,
  });

  /// Null when the track has no album.
  final AlbumKey? albumKey;
  final String? albumTitle;

  /// Track artists in tag order.
  final List<ArtistRef> artists;

  /// Album artists that are not among [artists]; empty when all are.
  final List<ArtistRef> albumArtists;
  final FolderRef? folder;

  /// Absolute path of the file (no CUE `#n`); null for a source without a
  /// local root. "Show in file manager" on the song's own folder page.
  final String? filePath;

  /// `sources.name` of the track: the plugin's name for a remote row (kept
  /// when the plugin is removed), shown in the song menu head.
  final String? sourceName;

  /// Whether the track's `sources` row is soft-deleted (`deleted_at IS NOT NULL`).
  final bool sourceRemoved;

  /// Whether the track is listed in the Library (`tracks.lib`).
  final bool inLibrary;
}

/// A genre named on a track.
class GenreRef {
  const GenreRef(this.key, this.name);

  final String key;
  final String name;

  @override
  bool operator ==(Object other) =>
      other is GenreRef && other.key == key && other.name == name;

  @override
  int get hashCode => Object.hash(key, name);
}

/// An artist's albums split by shelf: own albums, own singles/EPs, and albums
/// the artist appears on (including Various Artists).
class ArtistAlbums {
  const ArtistAlbums({
    required this.own,
    this.singles = const [],
    required this.appears,
  });

  /// Own albums (not `single` or `ep`), newest first.
  final List<AlbumSummary> own;

  /// Own singles and EPs (`single` / `ep` release type), newest first.
  final List<AlbumSummary> singles;

  /// Albums of other album artists (and Various Artists) holding a track by
  /// the artist, newest first.
  final List<AlbumSummary> appears;

  /// Every release the artist owns (albums first, then singles & EPs).
  List<AlbumSummary> get allOwn => [...own, ...singles];

  bool get isEmpty => own.isEmpty && singles.isEmpty && appears.isEmpty;

  @override
  bool operator ==(Object other) =>
      other is ArtistAlbums &&
      const ListEquality<AlbumSummary>().equals(other.own, own) &&
      const ListEquality<AlbumSummary>().equals(other.singles, singles) &&
      const ListEquality<AlbumSummary>().equals(other.appears, appears);

  @override
  int get hashCode => Object.hash(
    Object.hashAll(own),
    Object.hashAll(singles),
    Object.hashAll(appears),
  );
}
