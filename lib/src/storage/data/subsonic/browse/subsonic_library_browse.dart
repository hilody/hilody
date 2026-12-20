import 'dart:convert';
import 'dart:typed_data';

import '../../../../foundation/async/cancel_token.dart';
import '../../../../foundation/result.dart';
import '../../../domain/cloud/browse/browse_page.dart';
import '../../../domain/cloud/browse/cloud_cards.dart';
import '../../../domain/cloud/browse/library_cloud_browse.dart';
import '../../../domain/cloud/source_error.dart';
import '../../../domain/net/source_priority.dart';
import '../subsonic_client.dart';
import '../subsonic_mapping.dart';
import '../subsonic_provider.dart';

const _albumPageSize = 50;
const _firstSearchSongCount = 5;
const _moreSearchSongCount = 50;
const _searchShelfCount = 20;
const _topSongsCount = 50;

Future<Result<T, SourceError>> _result<T>(Future<T> Function() run) async {
  try {
    return Ok(await run());
  } on SourceError catch (e) {
    return Err(e);
  }
}

String? _id(Object? value) => switch (value) {
  String s when s.trim().isNotEmpty => s,
  int n => '$n',
  _ => null,
};

String? _text(Object? value) =>
    value is String && value.trim().isNotEmpty ? value : null;

int? _number(Object? value) =>
    value is num && value.isFinite ? value.toInt() : null;

String _encodeOffset(int offset) =>
    base64Url.encode(utf8.encode('o:$offset')).replaceAll('=', '');

int _decodeOffset(String? token) {
  if (token == null) return 0;
  try {
    final padded = base64Url.normalize(token);
    final raw = utf8.decode(base64Url.decode(padded));
    if (!raw.startsWith('o:')) {
      throw const SourceError(SourceErrorKind.protocol);
    }
    final offset = int.parse(raw.substring(2));
    if (offset < 0) {
      throw const SourceError(SourceErrorKind.protocol);
    }
    return offset;
  } on FormatException {
    throw const SourceError(SourceErrorKind.protocol);
  }
}

/// Subsonic implementation of [LibraryCloudBrowse].
final class SubsonicLibraryBrowse implements LibraryCloudBrowse {
  const SubsonicLibraryBrowse(this._provider, {this.accountUid = ''});

  final SubsonicProvider _provider;
  final String accountUid;

  SubsonicClient get _client => _provider.client;

  @override
  Future<Result<BrowsePage<CloudAlbumCard>, SourceError>> newest({
    String? pageToken,
    required CancelToken cancel,
  }) => _albumList('newest', pageToken: pageToken, cancel: cancel);

  @override
  Future<Result<BrowsePage<CloudAlbumCard>, SourceError>> albums({
    String? pageToken,
    required CancelToken cancel,
  }) => _albumList('alphabeticalByName', pageToken: pageToken, cancel: cancel);

  Future<Result<BrowsePage<CloudAlbumCard>, SourceError>> _albumList(
    String type, {
    required String? pageToken,
    required CancelToken cancel,
  }) => _result(() async {
    final offset = _decodeOffset(pageToken);
    final response = await _client.api(
      'getAlbumList2',
      args: {'type': type, 'size': '$_albumPageSize', 'offset': '$offset'},
      priority: SourcePriority.interactive,
      deadline: cloudBrowseRequestDeadline,
      cancel: cancel,
    );
    final list = response['albumList2'] is SubsonicJson
        ? (response['albumList2'] as SubsonicJson)['album']
        : null;
    final items = _albums(list);
    return BrowsePage(
      items: items,
      nextPageToken: items.length >= _albumPageSize
          ? _encodeOffset(offset + items.length)
          : null,
    );
  });

  @override
  Future<Result<BrowsePage<CloudArtistCard>, SourceError>> artists({
    String? pageToken,
    required CancelToken cancel,
  }) => _result(() async {
    final response = await _client.api(
      'getArtists',
      priority: SourcePriority.interactive,
      deadline: cloudBrowseRequestDeadline,
      cancel: cancel,
    );
    final items = <CloudArtistCard>[];
    if (response['artists'] case {'index': List groups}) {
      for (final group in groups.whereType<SubsonicJson>()) {
        if (group['artist'] case List entries) {
          for (final entry in entries.whereType<SubsonicJson>()) {
            items.add(_artistCard(entry));
          }
        }
      }
    }
    return BrowsePage(items: items);
  });

  @override
  Future<Result<BrowsePage<CloudPlaylistCard>, SourceError>> playlists({
    String? pageToken,
    required CancelToken cancel,
  }) => _result(() async {
    final response = await _client.api(
      'getPlaylists',
      priority: SourcePriority.interactive,
      deadline: cloudBrowseRequestDeadline,
      cancel: cancel,
    );
    final items = <CloudPlaylistCard>[];
    if (response['playlists'] case {'playlist': List entries}) {
      for (final entry in entries.whereType<SubsonicJson>()) {
        items.add(_playlistCard(entry));
      }
    }
    return BrowsePage(items: items);
  });

  @override
  Future<Result<CloudAlbumDetail, SourceError>> album(
    String id, {
    required CancelToken cancel,
  }) => _result(() async {
    final response = await _client.api(
      'getAlbum',
      args: {'id': id},
      priority: SourcePriority.interactive,
      deadline: cloudBrowseRequestDeadline,
      cancel: cancel,
    );
    if (response['album'] case SubsonicJson raw) {
      return CloudAlbumDetail(
        album: _albumCard(raw),
        songs: _songs(raw['song']),
      );
    }
    throw const SourceError(SourceErrorKind.protocol);
  });

  @override
  Future<Result<CloudArtistDetail, SourceError>> artist(
    String id, {
    required CancelToken cancel,
  }) => _result(() async {
    final response = await _client.api(
      'getArtist',
      args: {'id': id},
      priority: SourcePriority.interactive,
      deadline: cloudBrowseRequestDeadline,
      cancel: cancel,
    );
    if (response['artist'] case SubsonicJson raw) {
      final card = _artistCard(raw);
      final albums = _albums(raw['album']);
      final topSongs = await _topSongs(card.name, cancel: cancel);
      return CloudArtistDetail(
        artist: card,
        albums: albums,
        topSongs: topSongs,
      );
    }
    throw const SourceError(SourceErrorKind.protocol);
  });

  Future<List<CloudSongItem>> _topSongs(
    String artistName, {
    required CancelToken cancel,
  }) async {
    try {
      final response = await _client.api(
        'getTopSongs',
        args: {'artist': artistName, 'count': '$_topSongsCount'},
        priority: SourcePriority.interactive,
        deadline: cloudBrowseRequestDeadline,
        cancel: cancel,
      );
      if (response['topSongs'] case SubsonicJson body) {
        return _songs(body['song']);
      }
      return const [];
    } on SourceError catch (e) {
      if (e.kind == SourceErrorKind.cancelled ||
          e.kind == SourceErrorKind.authFailed) {
        rethrow;
      }
      return const [];
    }
  }

  @override
  Future<Result<CloudPlaylistDetail, SourceError>> playlist(
    String id, {
    required CancelToken cancel,
  }) => _result(() async {
    final response = await _client.api(
      'getPlaylist',
      args: {'id': id},
      priority: SourcePriority.interactive,
      deadline: cloudBrowseRequestDeadline,
      cancel: cancel,
    );
    if (response['playlist'] case SubsonicJson raw) {
      return CloudPlaylistDetail(
        playlist: _playlistCard(raw),
        songs: _songs(raw['entry']),
      );
    }
    throw const SourceError(SourceErrorKind.protocol);
  });

  @override
  Future<Result<CloudLibrarySearchResult, SourceError>> search(
    String query, {
    String? pageToken,
    required CancelToken cancel,
  }) => _result(() async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return const CloudLibrarySearchResult(
        songs: BrowsePage(items: []),
        albums: BrowsePage(items: []),
        artists: BrowsePage(items: []),
      );
    }
    final offset = _decodeOffset(pageToken);
    final songCount = offset == 0
        ? _firstSearchSongCount
        : _moreSearchSongCount;
    final shelfCount = offset == 0 ? _searchShelfCount : 0;
    final response = await _client.api(
      'search3',
      args: {
        'query': trimmed,
        'songCount': '$songCount',
        'songOffset': '$offset',
        'albumCount': '$shelfCount',
        'artistCount': '$shelfCount',
      },
      priority: SourcePriority.interactive,
      deadline: cloudBrowseRequestDeadline,
      cancel: cancel,
    );
    final body = response['searchResult3'];
    if (body is! SubsonicJson) {
      return const CloudLibrarySearchResult(
        songs: BrowsePage(items: []),
        albums: BrowsePage(items: []),
        artists: BrowsePage(items: []),
      );
    }
    final songs = _songs(body['song']);
    final albums = _albums(body['album']);
    final artists = <CloudArtistCard>[
      if (body['artist'] case List entries)
        for (final entry in entries.whereType<SubsonicJson>())
          _artistCard(entry),
    ];
    return CloudLibrarySearchResult(
      songs: BrowsePage(
        items: songs,
        nextPageToken: songs.length >= songCount
            ? _encodeOffset(offset + songs.length)
            : null,
      ),
      albums: BrowsePage(items: albums),
      artists: BrowsePage(items: artists),
    );
  });

  @override
  Future<Result<Uint8List?, SourceError>> cover(
    String coverRef, {
    int? size,
    required CancelToken cancel,
  }) {
    if (coverRef.isEmpty) {
      return Future.value(const Ok(null));
    }
    return _result(
      () => _client.cover(
        coverRef,
        cancel,
        size: size,
        priority: SourcePriority.interactive,
      ),
    );
  }

  List<CloudAlbumCard> _albums(Object? raw) => [
    if (raw is List)
      for (final entry in raw.whereType<SubsonicJson>()) _albumCard(entry),
  ];

  List<CloudSongItem> _songs(Object? raw) => [
    if (raw is List)
      for (final entry in raw.whereType<SubsonicJson>()) _songItem(entry),
  ];

  String? _firstArtistId(SubsonicJson raw) {
    final direct = _id(raw['artistId']);
    if (direct != null) return direct;
    if (raw['artists'] case List entries) {
      for (final entry in entries.whereType<SubsonicJson>()) {
        final id = _id(entry['id']);
        if (id != null) return id;
      }
    }
    return null;
  }

  CloudAlbumCard _albumCard(SubsonicJson raw) {
    final id = _id(raw['id']);
    final title =
        _text(raw['name']) ?? _text(raw['title']) ?? _text(raw['album']);
    if (id == null || title == null) {
      throw const SourceError(SourceErrorKind.protocol);
    }
    return CloudAlbumCard(
      accountUid: accountUid,
      id: id,
      title: title,
      artist: _text(raw['displayArtist']) ?? _text(raw['artist']),
      artistId: _firstArtistId(raw),
      year: _number(raw['year']),
      coverRef: _text(raw['coverArt']),
      songCount: _number(raw['songCount']),
    );
  }

  CloudArtistCard _artistCard(SubsonicJson raw) {
    final id = _id(raw['id']);
    final name = _text(raw['name']);
    if (id == null || name == null) {
      throw const SourceError(SourceErrorKind.protocol);
    }
    return CloudArtistCard(
      accountUid: accountUid,
      id: id,
      name: name,
      coverRef: _text(raw['coverArt']),
      albumCount: _number(raw['albumCount']),
    );
  }

  CloudPlaylistCard _playlistCard(SubsonicJson raw) {
    final id = _id(raw['id']);
    final name = _text(raw['name']);
    if (id == null || name == null) {
      throw const SourceError(SourceErrorKind.protocol);
    }
    return CloudPlaylistCard(
      accountUid: accountUid,
      id: id,
      name: name,
      coverRef: _text(raw['coverArt']),
      songCount: _number(raw['songCount']),
    );
  }

  CloudSongItem _songItem(SubsonicJson raw) {
    final song = SubsonicSong.fromJson(raw);
    return CloudSongItem(
      accountUid: accountUid,
      locator: song.locator,
      relPath: '',
      revision: song.revision,
      sizeBytes: song.size,
      serverTags: CloudSongTags(
        title: song.title,
        coverRef: song.coverRef,
        album: song.album,
        albumId: _id(raw['albumId']),
        artistId: _firstArtistId(raw),
        artists: song.artists,
        albumArtists: song.albumArtists,
        genres: song.genres,
        composers: song.composers,
        trackNo: song.trackNo,
        discNo: song.discNo,
        year: song.year,
        durationMs: song.durationMs,
        bitrate: song.bitrate,
        codec: song.codec,
        rgTrackGain: song.rgTrackGain,
        rgTrackPeak: song.rgTrackPeak,
        rgAlbumGain: song.rgAlbumGain,
        rgAlbumPeak: song.rgAlbumPeak,
      ),
    );
  }
}
