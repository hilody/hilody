import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../database/state/database_providers.dart';
import '../../media/domain/track_id.dart';
import '../data/browse/throttled_query.dart';
import '../data/search/library_search_query.dart';
import '../domain/browse/browse_items.dart';
import '../domain/search/library_search.dart';
import 'browse/song_list_providers.dart';

// The key of every provider here is the trimmed query. Riverpod's retry is
// off: it would show a failed read as loading for half a minute.

/// The reads behind the search providers.
final librarySearchProvider = Provider<LibrarySearch>(
  (ref) => LibrarySearchQuery(ref.watch(appDatabaseProvider)),
);

/// Every matching song, in display order.
final librarySearchSongsProvider = StreamProvider.autoDispose
    .family<List<TrackId>, String>((ref, query) {
      final search = ref.watch(librarySearchProvider);
      final wanted = _wanted(ref);
      return _reloading(
        ref,
        () async => await search.songs(query, stillWanted: wanted) ?? const [],
        equals: listEquals,
      );
    }, retry: (_, _) => null);

/// Matching albums. The first read waits for the songs: they show first, and
/// the database runs one statement at a time.
final librarySearchAlbumsProvider = StreamProvider.autoDispose
    .family<LibraryKeyMatches, String>((ref, query) {
      final search = ref.watch(librarySearchProvider);
      final noSongs = _foundNoSongs(ref, query);
      final wanted = _wanted(ref);
      return _reloading(
        ref,
        () async =>
            await search.albums(query, stillWanted: wanted) ??
            LibraryKeyMatches.empty,
        emptyFirst: (noSongs, LibraryKeyMatches.empty),
      );
    }, retry: (_, _) => null);

/// Matching artists. The first read waits for the albums.
final librarySearchArtistsProvider = StreamProvider.autoDispose
    .family<LibraryKeyMatches, String>((ref, query) {
      final search = ref.watch(librarySearchProvider);
      final noSongs = _foundNoSongs(ref, query);
      final albums = librarySearchAlbumsProvider(query);
      ref.listen(albums, (_, _) {}, onError: (_, _) {});
      // A failed read of albums is theirs to report.
      final albumsRead = ref
          .read(albums.future)
          .then<void>((_) {}, onError: (Object _) {});
      final wanted = _wanted(ref);
      return _reloading(
        ref,
        () async =>
            await search.artists(query, stillWanted: wanted) ??
            LibraryKeyMatches.empty,
        emptyFirst: (albumsRead.then((_) => noSongs), LibraryKeyMatches.empty),
      );
    }, retry: (_, _) => null);

/// The first `limit` album cards of the query.
final librarySearchAlbumCardsProvider = StreamProvider.autoDispose
    .family<List<AlbumSummary>, ({String query, int limit})>((ref, key) {
      final search = ref.watch(librarySearchProvider);
      final found = ref.watch(librarySearchAlbumsProvider(key.query).future);
      return _reloading(
        ref,
        () async =>
            search.albumCards((await found).keys.take(key.limit).toList()),
        equals: listEquals,
      );
    }, retry: (_, _) => null);

/// The first `limit` artist cards of the query.
final librarySearchArtistCardsProvider = StreamProvider.autoDispose
    .family<List<ArtistSummary>, ({String query, int limit})>((ref, key) {
      final search = ref.watch(librarySearchProvider);
      final found = ref.watch(librarySearchArtistsProvider(key.query).future);
      return _reloading(
        ref,
        () async =>
            search.artistCards((await found).keys.take(key.limit).toList()),
        equals: listEquals,
      );
    }, retry: (_, _) => null);

/// False once the provider is dropped, so its read stops between statements.
bool Function() _wanted(Ref ref) {
  var wanted = true;
  ref.onDispose(() => wanted = false);
  return () => wanted;
}

/// Whether the first songs of [query] are none: every field of an album or an
/// artist is also a field of a song, so there is nothing else to read.
Future<bool> _foundNoSongs(Ref ref, String query) {
  final songs = librarySearchSongsProvider(query);
  ref.listen(songs, (_, _) {}, onError: (_, _) {});
  return ref
      .read(songs.future)
      .then((ids) => ids.isEmpty, onError: (Object _) => false);
}

/// [load] again after every library write. With [emptyFirst], the first load
/// waits for its future and gives its value without reading when true.
Stream<T> _reloading<T>(
  Ref ref,
  Future<T> Function() load, {
  bool Function(T, T)? equals,
  (Future<bool>, T)? emptyFirst,
}) {
  final db = ref.watch(appDatabaseProvider);
  var pending = emptyFirst;
  return throttledQuery(
    db,
    {db.tracks, db.trackArtists, db.trackAlbumArtists},
    () async {
      if (pending case (final skip, final empty)) {
        pending = null;
        if (await skip) return empty;
      }
      return load();
    },
    interval: ref.watch(browseRefreshIntervalProvider),
    equals: equals,
  );
}
