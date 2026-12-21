import 'browse_page.dart';

/// Server-supplied metadata carried on a browsed song item.
/// The library layer converts this to TagFields when persisting a track.
final class CloudSongTags {
  const CloudSongTags({
    required this.title,
    this.coverRef,
    this.album,
    this.albumId,
    this.artistId,
    this.artists = const [],
    this.albumArtists = const [],
    this.genres = const [],
    this.composers = const [],
    this.trackNo,
    this.discNo,
    this.year,
    this.durationMs,
    this.bitrate,
    this.codec,
    this.rgTrackGain,
    this.rgTrackPeak,
    this.rgAlbumGain,
    this.rgAlbumPeak,
  });

  final String title;
  final String? coverRef;
  final String? album;
  final String? albumId;
  final String? artistId;
  final List<String> artists;
  final List<String> albumArtists;
  final List<String> genres;
  final List<String> composers;
  final int? trackNo;
  final int? discNo;
  final int? year;
  final int? durationMs;
  final int? bitrate;
  final String? codec;
  final double? rgTrackGain;
  final double? rgTrackPeak;
  final double? rgAlbumGain;
  final double? rgAlbumPeak;

  /// Returns a snapshot whose list fields are unmodifiable copies.
  CloudSongTags frozen() => CloudSongTags(
    title: title,
    coverRef: coverRef,
    album: album,
    albumId: albumId,
    artistId: artistId,
    artists: List<String>.unmodifiable(artists),
    albumArtists: List<String>.unmodifiable(albumArtists),
    genres: List<String>.unmodifiable(genres),
    composers: List<String>.unmodifiable(composers),
    trackNo: trackNo,
    discNo: discNo,
    year: year,
    durationMs: durationMs,
    bitrate: bitrate,
    codec: codec,
    rgTrackGain: rgTrackGain,
    rgTrackPeak: rgTrackPeak,
    rgAlbumGain: rgAlbumGain,
    rgAlbumPeak: rgAlbumPeak,
  );
}

/// One browsed song from a cloud account, before persisting to the library DB.
final class CloudSongItem {
  const CloudSongItem({
    required this.accountUid,
    required this.locator,
    required this.relPath,
    this.revision,
    this.serverTags,
    this.sizeBytes,
    this.lrcLocator,
    this.lrcRevision,
    this.coverLocator,
    this.coverRevision,
    this.sidecarsListed = false,
  });

  final String accountUid;
  final String locator;
  final String relPath;
  final String? revision;
  final CloudSongTags? serverTags;
  final int? sizeBytes;
  final String? lrcLocator;
  final String? lrcRevision;
  final String? coverLocator;
  final String? coverRevision;

  /// True when a folder listing already checked sibling sidecars for this item,
  /// so null [lrcLocator] / [coverLocator] means the sidecar is absent.
  final bool sidecarsListed;

  /// Returns a snapshot whose nested tag lists cannot be mutated by the caller.
  CloudSongItem frozen() {
    final tags = serverTags;
    if (tags == null) return this;
    return CloudSongItem(
      accountUid: accountUid,
      locator: locator,
      relPath: relPath,
      revision: revision,
      sizeBytes: sizeBytes,
      lrcLocator: lrcLocator,
      lrcRevision: lrcRevision,
      coverLocator: coverLocator,
      coverRevision: coverRevision,
      sidecarsListed: sidecarsListed,
      serverTags: tags.frozen(),
    );
  }
}

/// Summary card for an album returned by a cloud library server.
final class CloudAlbumCard {
  const CloudAlbumCard({
    required this.accountUid,
    required this.id,
    required this.title,
    this.artist,
    this.artistId,
    this.year,
    this.coverRef,
    this.songCount,
  });

  final String accountUid;
  final String id;
  final String title;
  final String? artist;
  final String? artistId;
  final int? year;
  final String? coverRef;
  final int? songCount;
}

/// Summary card for an artist returned by a cloud library server.
final class CloudArtistCard {
  const CloudArtistCard({
    required this.accountUid,
    required this.id,
    required this.name,
    this.coverRef,
    this.albumCount,
  });

  final String accountUid;
  final String id;
  final String name;
  final String? coverRef;
  final int? albumCount;
}

/// Summary card for a playlist returned by a cloud library server.
final class CloudPlaylistCard {
  const CloudPlaylistCard({
    required this.accountUid,
    required this.id,
    required this.name,
    this.coverRef,
    this.songCount,
  });

  final String accountUid;
  final String id;
  final String name;
  final String? coverRef;
  final int? songCount;
}

/// Full album detail: header card and complete track list.
final class CloudAlbumDetail {
  const CloudAlbumDetail({required this.album, required this.songs});

  final CloudAlbumCard album;
  final List<CloudSongItem> songs;
}

/// Full artist detail: header card, optional top songs, and albums by that artist.
final class CloudArtistDetail {
  const CloudArtistDetail({
    required this.artist,
    required this.albums,
    this.topSongs = const [],
  });

  final CloudArtistCard artist;
  final List<CloudAlbumCard> albums;
  final List<CloudSongItem> topSongs;
}

/// Full playlist detail: header card and complete track list.
final class CloudPlaylistDetail {
  const CloudPlaylistDetail({required this.playlist, required this.songs});

  final CloudPlaylistCard playlist;
  final List<CloudSongItem> songs;
}

/// Grouped search results from a structured cloud music library.
final class CloudLibrarySearchResult {
  const CloudLibrarySearchResult({
    required this.songs,
    required this.albums,
    required this.artists,
  });

  final BrowsePage<CloudSongItem> songs;
  final BrowsePage<CloudAlbumCard> albums;
  final BrowsePage<CloudArtistCard> artists;
}
