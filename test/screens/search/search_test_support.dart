import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/domain/browse/browse_items.dart';
import 'package:hilody/src/library/domain/search/library_search.dart';
import 'package:hilody/src/library/state/browse/song_list_providers.dart';
import 'package:hilody/src/library/state/library_search_provider.dart';
import 'package:hilody/src/library/state/scan/library_counts_provider.dart';
import 'package:hilody/src/library/state/search_history/search_history_provider.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/domain/settings_store.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:material_ui/material_ui.dart';

import '../../database/support/test_db.dart';
import '../../support/app_harness.dart';
import '../../support/fake_playback_commands.dart';

/// A search whose answers the test sets; a held query answers when completed.
class FakeSearch implements LibrarySearch {
  final calls = <String>[];
  List<TrackId> ids = [];
  final heldSongs = <String, Completer<List<TrackId>>>{};
  Completer<LibraryKeyMatches>? heldAlbums;
  bool failSongs = false;
  bool failAlbums = false;
  bool failFullCards = false;
  int albumCount = 1;
  int artistCount = 0;

  int songReads(String query) => calls.where((c) => c == query).length;

  @override
  Future<List<TrackId>?> songs(String query, {bool Function()? stillWanted}) {
    calls.add(query);
    if (failSongs) return Future.error(StateError('songs'));
    if (query.startsWith('none')) return Future.value(const []);
    return heldSongs[query]?.future ?? Future.value(ids);
  }

  @override
  Future<LibraryKeyMatches?> albums(
    String query, {
    bool Function()? stillWanted,
  }) async {
    if (failAlbums) throw StateError('albums');
    return heldAlbums?.future ??
        LibraryKeyMatches([
          for (var i = 0; i < min(albumCount, librarySearchCardLimit); i++)
            AlbumKey('a', i == 0 ? query : '$query $i').encode(),
        ], albumCount);
  }

  @override
  Future<LibraryKeyMatches?> artists(
    String query, {
    bool Function()? stillWanted,
  }) async => LibraryKeyMatches([
    for (var i = 0; i < min(artistCount, librarySearchCardLimit); i++)
      ArtistKey('$query $i').encode(),
  ], artistCount);

  @override
  Future<List<AlbumSummary>> albumCards(List<String> keys) async => [
    if (failFullCards && keys.length > librarySearchShelfLimit)
      throw StateError('cards'),
    for (final key in keys)
      AlbumSummary(
        key: key,
        title: 'Album ${AlbumKey.decode(key)!.titleKey}',
        trackCount: 1,
        durationMs: 1000,
        addedAt: 0,
        artist: 'A',
        coverKey: null,
        year: null,
      ),
  ];

  @override
  Future<List<ArtistSummary>> artistCards(List<String> keys) async => [
    for (final key in keys)
      ArtistSummary(
        key: key,
        name: 'Artist ${ArtistKey.decode(key)!.key}',
        trackCount: 1,
        albumCount: 1,
        durationMs: 1000,
        coverKey: null,
      ),
  ];
}

class SearchHost {
  SearchHost(this.tester, this.container, this.search, this.playback);
  final WidgetTester tester;
  final ProviderContainer container;
  final FakeSearch search;
  final FakePlaybackCommands playback;

  List<String> get history => container.read(searchHistoryProvider).entries;

  String get location =>
      container.read(routerProvider).routeInformationProvider.value.uri.path;

  Finder get field => find.byType(TextField);

  FocusNode get fieldFocus => tester.widget<TextField>(field).focusNode!;

  /// Takes the tree and the container down before the test ends: the list
  /// refreshes and the snack bar keep timers.
  Future<void> end() async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(seconds: 10));
  }

  /// Types and waits past the debounce.
  Future<void> type(String text) async {
    await tester.enterText(field, text);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
  }
}

/// The app at `/search` with [songs] tracks in the library.
Future<SearchHost> pumpSearch(
  WidgetTester tester, {
  double width = 1280,
  int songs = 3,
  String location = '/search',
  List<Override> overrides = const [],
  SettingsStore? settings,
}) async {
  tester.platformDispatcher.localesTestValue = const [Locale('vi')];
  addTearDown(tester.platformDispatcher.clearLocalesTestValue);
  final search = FakeSearch();
  final playback = FakePlaybackCommands();
  final container = await pumpHilodyApp(
    tester,
    width: width,
    playback: playback,
    settings: settings,
    overrides: [
      librarySearchProvider.overrideWithValue(search),
      browseRefreshIntervalProvider.overrideWithValue(Duration.zero),
      libraryOverviewProvider.overrideWith(
        (ref) async => (tracks: songs, albums: 1, artists: 1),
      ),
      ...overrides,
    ],
  );
  final db = container.read(appDatabaseProvider);
  final source = await addSource(db);
  for (var i = 1; i <= songs; i++) {
    search.ids.add(
      TrackId(await addTrack(db, source, locator: 's$i', title: 'Song $i')),
    );
  }
  container.read(routerProvider).go(location);
  await tester.pumpAndSettle();
  return SearchHost(tester, container, search, playback);
}
