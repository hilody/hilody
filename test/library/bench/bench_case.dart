import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/library/domain/browse/song_scope.dart';
import 'package:hilody/src/media/domain/library_keys.dart';

import 'library_scale_fixture.dart';

/// A production function to drive: [run] calls it and returns how many rows
/// (or 1 / 0 for a single value) it produced, so a case that finds nothing is
/// reported instead of timing an empty read.
class BenchCase {
  const BenchCase(
    this.id,
    this.run, {
    this.expectRows = true,
    this.timeCall = false,
  });

  /// Stable id; a case that sends several statements gets `#1`, `#2`.
  final String id;
  final Future<int> Function() run;

  /// False for a read that may legitimately return nothing.
  final bool expectRows;

  /// Also prints how long the whole call takes (`BENCH call=`): its statements
  /// and the Dart work around them.
  final bool timeCall;
}

/// Targets found in the seeded data, so the same cases run at any size: a
/// large and a small value where the scope decides the cost.
class CasePicks {
  const CasePicks({
    required this.localSourceId,
    required this.pluginSourceIds,
    required this.bigArtist,
    required this.smallArtist,
    required this.bigOwner,
    required this.smallOwner,
    required this.bigAlbum,
    required this.smallAlbum,
    required this.composer,
    required this.albumKeys,
    required this.artistKeys,
    required this.searchAlbumKeys,
    required this.searchArtistKeys,
    required this.localTrackId,
    required this.remoteTrackId,
    required this.lookupIds,
    required this.rareToken,
  });

  final int localSourceId;
  final List<int> pluginSourceIds;
  final ArtistKey bigArtist;
  final ArtistKey smallArtist;
  final ArtistKey bigOwner;
  final ArtistKey smallOwner;
  final AlbumKey bigAlbum;
  final AlbumKey smallAlbum;
  final ArtistKey composer;

  /// Encoded keys of 50 albums and 50 artists (the `...For` reads).
  final List<String> albumKeys;
  final List<String> artistKeys;

  /// Up to 200 of each, for the search cards.
  final List<String> searchAlbumKeys;
  final List<String> searchArtistKeys;
  final int localTrackId;
  final int remoteTrackId;

  /// 700 local and 300 remote ids, mixed (the lookup reads in two chunks).
  final List<int> lookupIds;

  /// A search word that only a few songs contain.
  final String rareToken;

  /// Every song scope the bench lists, by name.
  Map<String, SongScope> get scopes => {
    'all': const SongScope.all(),
    'album.big': SongScope.album(bigAlbum),
    'album.small': SongScope.album(smallAlbum),
    'artist.big': SongScope.artist(bigArtist),
    'artist.small': SongScope.artist(smallArtist),
    'albumArtist.big': SongScope.albumArtist(bigOwner),
    'albumArtist.small': SongScope.albumArtist(smallOwner),
    'genre': const SongScope.genre('genre 3'),
    'composer': SongScope.composer(composer),
    'language.en': const SongScope.language('en'),
    'language.none': const SongScope.language(null),
    'folder.direct': SongScope.folder(localSourceId, 'g1', direct: true),
    'folder.deep': SongScope.folder(localSourceId, 'g1'),
    'folder.sub': SongScope.folder(localSourceId, 'g1/s1'),
  };
}

/// Finds the [CasePicks] in a seeded database, with plain SQL (no production
/// read, so nothing is captured by accident).
Future<CasePicks> pickTargets(
  AppDatabase db,
  SeededLibrary seeded,
  LibraryShape shape,
) async {
  Future<String> one(String sql) async {
    final row = await db.customSelect(sql).getSingle();
    return row.data.values.first as String;
  }

  const local =
      "t.uid LIKE 'l-%' AND t.status = 'present' AND t.dup_hidden = 0";
  Future<String> group(String table, String col, String order) => one(
    'SELECT x.$col FROM $table x JOIN tracks t ON t.id = x.track_id '
    'WHERE $local GROUP BY x.$col ORDER BY $order, x.$col LIMIT 1',
  );
  Future<AlbumKey> album(String order) async {
    final row = await db
        .customSelect(
          'SELECT t.album_artist_key AS a, t.album_title_key AS b FROM tracks '
          't WHERE $local AND t.album_title_key IS NOT NULL '
          'GROUP BY a, b ORDER BY $order, a, b LIMIT 1',
        )
        .getSingle();
    return AlbumKey(row.read<String>('a'), row.read<String>('b'));
  }

  final albumRows = await db
      .customSelect(
        'SELECT DISTINCT t.album_artist_key AS a, t.album_title_key AS b '
        'FROM tracks t WHERE $local AND t.album_title_key IS NOT NULL '
        'ORDER BY b, a LIMIT 200',
      )
      .get();
  final artistRows = await db
      .customSelect(
        'SELECT DISTINCT x.artist_key AS k FROM track_artists x JOIN tracks t '
        'ON t.id = x.track_id WHERE $local ORDER BY k LIMIT 200',
      )
      .get();
  final big = await group('track_artists', 'artist_key', 'count(*) DESC');
  // The first local row of the shape whose number ends in 4 has an album and
  // is neither missing nor hidden.
  var g = shape.local ~/ 2;
  while (g % 10 != 4) {
    g++;
  }
  Future<List<int>> ids(String where, int n) async => [
    for (final r
        in await db
            .customSelect(
              'SELECT id FROM tracks t WHERE $where ORDER BY id LIMIT $n',
            )
            .get())
      r.read<int>('id'),
  ];
  final remoteId = await db
      .customSelect("SELECT id FROM tracks WHERE uid = 'ra-5'")
      .getSingle();
  final localId = await db
      .customSelect("SELECT id FROM tracks WHERE uid = 'l-$g'")
      .getSingle();
  final allAlbumKeys = [
    for (final r in albumRows)
      AlbumKey(r.read<String>('a'), r.read<String>('b')).encode(),
  ];
  final allArtistKeys = [
    for (final r in artistRows) ArtistKey(r.read<String>('k')).encode(),
  ];
  return CasePicks(
    localSourceId: seeded.localSourceId,
    pluginSourceIds: seeded.pluginSourceIds,
    bigArtist: ArtistKey(big),
    smallArtist: ArtistKey(
      await group('track_artists', 'artist_key', 'abs(count(*) - 5)'),
    ),
    bigOwner: ArtistKey(
      await group('track_album_artists', 'artist_key', 'count(*) DESC'),
    ),
    smallOwner: ArtistKey(
      await group('track_album_artists', 'artist_key', 'abs(count(*) - 12)'),
    ),
    bigAlbum: await album('count(*) DESC'),
    smallAlbum: await album('abs(count(*) - 3)'),
    composer: ArtistKey(
      await group('track_composers', 'composer_key', 'count(*) DESC'),
    ),
    albumKeys: allAlbumKeys.take(50).toList(),
    artistKeys: [ArtistKey(big).encode(), ...allArtistKeys.take(49)],
    searchAlbumKeys: allAlbumKeys,
    searchArtistKeys: allArtistKeys,
    localTrackId: localId.read<int>('id'),
    remoteTrackId: remoteId.read<int>('id'),
    lookupIds: _interleave(
      await ids("t.uid LIKE 'l-%'", 700),
      await ids("t.uid LIKE 'ra-%'", 300),
    ),
    rareToken: 't$g',
  );
}

/// Local and remote ids mixed (three remote in ten), so both chunks of a
/// lookup hold both kinds.
List<int> _interleave(List<int> local, List<int> remote) {
  final out = <int>[];
  var l = 0, r = 0;
  while (l < local.length || r < remote.length) {
    final takeRemote =
        r < remote.length && (out.length % 10 >= 7 || l >= local.length);
    out.add(takeRemote ? remote[r++] : local[l++]);
  }
  return out;
}
