import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/domain/browse/browse_items.dart';
import 'package:hilody/src/library/domain/search/library_search.dart';
import 'package:hilody/src/library/state/browse/song_list_providers.dart';
import 'package:hilody/src/library/state/library_search_provider.dart';
import 'package:hilody/src/media/domain/track_id.dart';

import '../../database/support/test_db.dart';

class _Search implements LibrarySearch {
  final calls = <String>[];
  Future<List<TrackId>> Function(String query) onSongs = (_) async => [
    const TrackId(1),
  ];
  Future<LibraryKeyMatches> Function() onAlbums = () async =>
      LibraryKeyMatches([for (var i = 0; i < 30; i++) 'al$i'], 30);
  bool Function()? firstWanted;
  List<String>? cardKeys;

  @override
  Future<List<TrackId>?> songs(String query, {bool Function()? stillWanted}) {
    calls.add('songs $query');
    firstWanted ??= stillWanted;
    return onSongs(query);
  }

  @override
  Future<LibraryKeyMatches?> albums(
    String query, {
    bool Function()? stillWanted,
  }) {
    calls.add('albums $query');
    return onAlbums();
  }

  @override
  Future<LibraryKeyMatches?> artists(
    String query, {
    bool Function()? stillWanted,
  }) async {
    calls.add('artists $query');
    return const LibraryKeyMatches(['ar'], 1);
  }

  @override
  Future<List<AlbumSummary>> albumCards(List<String> keys) async {
    cardKeys = keys;
    return const [];
  }

  @override
  Future<List<ArtistSummary>> artistCards(List<String> keys) async => const [];
}

void main() {
  late AppDatabase db;
  late _Search fake;
  late ProviderContainer container;

  setUp(() {
    db = openTestDb();
    fake = _Search();
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        librarySearchProvider.overrideWithValue(fake),
        browseRefreshIntervalProvider.overrideWithValue(Duration.zero),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> settle() => pumpEventQueue(times: 50);

  ProviderSubscription<AsyncValue<T>> listen<T>(
    ProviderListenable<AsyncValue<T>> provider,
  ) => container.listen(provider, (_, _) {}, onError: (_, _) {});

  test('songs show first; albums and artists read one after another', () async {
    final songs = Completer<List<TrackId>>();
    final albums = Completer<LibraryKeyMatches>();
    fake.onSongs = (_) => songs.future;
    fake.onAlbums = () => albums.future;
    final artists = listen(librarySearchArtistsProvider('a'));
    listen(librarySearchAlbumsProvider('a'));
    final first = listen(librarySearchSongsProvider('a'));
    await settle();
    expect(fake.calls, ['songs a']);

    songs.complete([const TrackId(7)]);
    await settle();
    expect(first.read().value, [const TrackId(7)]);
    expect(fake.calls, ['songs a', 'albums a']);

    albums.complete(LibraryKeyMatches.empty);
    await settle();
    expect(fake.calls, ['songs a', 'albums a', 'artists a']);
    expect(artists.read().value?.keys, ['ar']);
  });

  test('no songs: albums and artists are not read', () async {
    fake.onSongs = (_) async => [];
    final albums = listen(librarySearchAlbumsProvider('a'));
    final artists = listen(librarySearchArtistsProvider('a'));
    await settle();
    expect(albums.read().value, LibraryKeyMatches.empty);
    expect(artists.read().value, LibraryKeyMatches.empty);
    expect(fake.calls, ['songs a']);
  });

  test('a failed read is an error at once and is not retried', () async {
    fake.onSongs = (_) async => throw Exception('boom');
    final songs = listen(librarySearchSongsProvider('a'));
    final albums = listen(librarySearchAlbumsProvider('a'));
    await settle();
    expect(songs.read(), isA<AsyncError<List<TrackId>>>());
    expect(songs.read().isLoading, isFalse);
    expect(albums.read().value?.total, 30);
    expect(fake.calls, ['songs a', 'albums a']);
  });

  test('failed albums do not stop the artists', () async {
    fake.onAlbums = () async => throw Exception('boom');
    final artists = listen(librarySearchArtistsProvider('a'));
    final cards = listen(
      librarySearchAlbumCardsProvider((query: 'a', limit: 20)),
    );
    await settle();
    expect(artists.read().value?.keys, ['ar']);
    expect(cards.read().hasError, isTrue);
  });

  test('a dropped query stops and gives no value', () async {
    final slow = Completer<List<TrackId>>();
    fake.onSongs = (_) => slow.future;
    final values = <Object>[];
    final old = container.listen(librarySearchSongsProvider('a'), (_, next) {
      if (next.hasValue) values.add(next);
    });
    await settle();
    expect(fake.firstWanted!(), isTrue);
    old.close();
    await settle();
    expect(fake.firstWanted!(), isFalse);
    slow.complete([const TrackId(1)]);
    await settle();
    expect(values, isEmpty);
  });

  test('a library write reads again', () async {
    final src = await addSource(db);
    var n = 1;
    fake.onSongs = (_) async => [TrackId(n++)];
    final songs = listen(librarySearchSongsProvider('a'));
    await settle();
    expect(songs.read().value, [const TrackId(1)]);
    await addTrack(db, src, locator: 'x');
    await settle();
    expect(songs.read().value, [const TrackId(2)]);
  });

  test('an unchanged result is not given again', () async {
    final src = await addSource(db);
    var given = 0;
    container.listen(librarySearchSongsProvider('a'), (_, _) => given++);
    await settle();
    expect(given, 1);
    await addTrack(db, src, locator: 'x');
    await settle();
    expect(fake.calls, ['songs a', 'songs a']);
    expect(given, 1);
  });

  for (final table in ['track_artists', 'track_album_artists']) {
    test('a write to $table alone reads again', () async {
      final id = await addTrack(db, await addSource(db), locator: 'x');
      listen(librarySearchSongsProvider('a'));
      await settle();
      await db.customInsert(
        'INSERT INTO $table (track_id, artist_key, artist_name, position) '
        "VALUES ($id, 'k', 'K', 0)",
        updates: {
          table == 'track_artists' ? db.trackArtists : db.trackAlbumArtists,
        },
      );
      await settle();
      expect(fake.calls, ['songs a', 'songs a']);
    });
  }

  test('cards read only as many keys as asked', () async {
    listen(librarySearchAlbumCardsProvider((query: 'a', limit: 20)));
    await settle();
    expect(fake.cardKeys, hasLength(20));
  });
}
