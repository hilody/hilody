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
  });

  final int sourceId;
  final String sourceUid;
  final String folderKey;
  final String name;

  /// Files of the request that sit directly in this folder.
  final int songCount;

  @override
  bool operator ==(Object other) =>
      other is FolderRef &&
      other.sourceId == sourceId &&
      other.sourceUid == sourceUid &&
      other.folderKey == folderKey &&
      other.name == name &&
      other.songCount == songCount;

  @override
  int get hashCode =>
      Object.hash(sourceId, sourceUid, folderKey, name, songCount);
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
    this.pluginGone = false,
  });

  /// Null when the track has no album.
  final AlbumKey? albumKey;
  final String? albumTitle;

  /// Track artists in tag order.
  final List<ArtistRef> artists;

  /// Album artists that are not among [artists]; empty when all are.
  final List<ArtistRef> albumArtists;
  final FolderRef folder;

  /// Absolute path of the file (no CUE `#n`); null for a source without a
  /// local root. "Show in file manager" on the song's own folder page.
  final String? filePath;

  /// `sources.name` of the track: the plugin's name for a remote row (kept
  /// when the plugin is removed), shown in the song menu head.
  final String? sourceName;

  /// True for a plugin row whose install is removed (or replaced by a new
  /// file / link install). Its `sources` row stays, so this is read from the
  /// `plugins` table, not from `TrackInfo.remote`.
  final bool pluginGone;
}

/// An artist's albums split by who owns them.
class ArtistAlbums {
  const ArtistAlbums({required this.own, required this.appears});

  /// Albums whose album artist is the artist, newest first.
  final List<AlbumSummary> own;

  /// Albums of other album artists that hold a track by the artist.
  final List<AlbumSummary> appears;

  @override
  bool operator ==(Object other) =>
      other is ArtistAlbums &&
      const ListEquality<AlbumSummary>().equals(other.own, own) &&
      const ListEquality<AlbumSummary>().equals(other.appears, appears);

  @override
  int get hashCode => Object.hash(Object.hashAll(own), Object.hashAll(appears));
}
