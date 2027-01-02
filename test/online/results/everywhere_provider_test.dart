import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/domain/browse/browse_items.dart';
import 'package:hilody/src/library/domain/cloud/browse/browse_result.dart';
import 'package:hilody/src/library/domain/cloud/library_folder_cover.dart';
import 'package:hilody/src/library/domain/search/library_search.dart';
import 'package:hilody/src/library/state/cloud/browse/folder_session_entries.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart'
    show CloudAccountView;
import 'package:hilody/src/library/state/library_search_provider.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/domain/results/result_kind.dart';
import 'package:hilody/src/online/domain/results/search_hit.dart';
import 'package:hilody/src/online/domain/results/search_place.dart';
import 'package:hilody/src/online/domain/source/source_list.dart';
import 'package:hilody/src/online/state/results/everywhere_provider.dart';
import 'package:hilody/src/online/state/search/online_search_controller.dart';
import 'package:hilody/src/online/state/search/online_search_state.dart';
import 'package:hilody/src/online/state/source/playing_sources_provider.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/testing.dart';

import '../../database/support/test_db.dart';
import '../../lyrics/support/fake_plugin_runner.dart';
import '../../support/cloud_account_search_support.dart';
import '../../support/cloud_kinds.dart';
import '../../support/cloud_lock.dart';
import '../search/search_test_support.dart' show containerOver;

/// A `search` answer: songs, a shelf of albums, the source's own filters.
RunOk page({
  List<String> songs = const [],
  List<String> albums = const [],
  List<String> filters = const [],
  String? next,
}) => RunOk(
  jsonEncode({
    'sections': [
      if (songs.isNotEmpty)
        {
          'layout': 'list',
          'items': [
            for (final id in songs) {'id': id, 'title': 'Song $id'},
          ],
        },
      if (albums.isNotEmpty)
        {
          'layout': 'shelf',
          'title': 'Albums',
          'items': [
            for (final id in albums)
              {'id': id, 'title': 'Album $id', 'kind': 'album'},
          ],
        },
    ],
    'filters': [
      for (final kind in filters) {'title': kind, 'input': kind, 'kind': kind},
    ],
    'next': ?next,
  }),
);

const failed = RunScriptError(RunErrorKind.server, 'm');

SourceRowData source(String id) => SourceRowData(
  installId: id,
  name: id,
  capabilities: null,
  locked: false,
  pinned: false,
  usedAt: null,
  isCurrent: false,
  broken: false,
);

AlbumSummary albumSummary(String key) => AlbumSummary(
  key: key,
  title: key,
  artist: null,
  year: null,
  trackCount: 1,
  durationMs: 0,
  coverKey: null,
  addedAt: 0,
);

/// The playing sources, changed by the test.
class _SourceList extends Notifier<AsyncValue<List<SourceRowData>>> {
  _SourceList(this.first);

  final AsyncValue<List<SourceRowData>> first;

  @override
  AsyncValue<List<SourceRowData>> build() => first;

  void show(AsyncValue<List<SourceRowData>> list) => state = list;
}

final _listProvider =
    NotifierProvider<_SourceList, AsyncValue<List<SourceRowData>>>(
      () => _SourceList(const AsyncData([])),
    );

/// The sources answer when the test says so. An ask is `id`, `id/filter` or
/// `id/filter/next`, after the query.
class World {
  World(
    this.tester,
    List<String> sources, {
    List<int> library = const [1],
    List<String> albums = const [],
    this.libraryFails = false,
    this.albumsFail = false,
    bool artistsFail = false,
    AsyncValue<List<SourceRowData>>? list,
    List<CloudAccountView> clouds = const [],
    bool locked = false,
    bool folders = false,
    this._neverLend = false,
    Object Function(String uid)? adapter,
    ValueNotifier<bool>? streaming,
    bool accountsLate = false,
  }) {
    final cloudOverrides = clouds.isEmpty
        ? null
        : [
            appDatabaseProvider.overrideWith((ref) {
              final db = openTestDb();
              ref.onDispose(db.close);
              return db;
            }),
            ...cloudSearchOverrides(
              accounts: () {
                accountReads++;
                final changes = _accounts = StreamController();
                if (!accountsLate) changes.add(clouds);
                return changes.stream;
              },
              adapter: adapter ?? _cloudBrowse,
              registry: folders ? thirdCloudRegistry(scans: true) : null,
            ),
            if (locked) cloudLockOverride(ValueNotifier(true)),
          ];
    for (final id in sources) {
      runner.on(id, 'music.search', (request, _) {
        final input = request.input as Map;
        final ask = [
          input['query'],
          id,
          if (input['filter'] != null || input['next'] != null)
            input['filter'] ?? '',
          if (input['next'] != null) input['next'],
        ].join('/');
        asked.add(ask);
        return (_gates[ask] ??= Completer<RunOutcome>()).future;
      });
    }
    container = containerOver(
      runner,
      overrides: [
        ...?cloudOverrides,
        // Also with no cloud: the pins count only past the Free limit.
        cloudSearchUnlockedOverride(streaming ?? ValueNotifier(true)),
        _listProvider.overrideWith(
          () => _SourceList(
            list ?? AsyncData([for (final id in sources) source(id)]),
          ),
        ),
        playingSourcesProvider.overrideWith((ref) => ref.watch(_listProvider)),
        librarySearchSongsProvider.overrideWith(
          (ref, query) => libraryFails
              ? Stream.error(StateError('songs'))
              : Stream.value([for (final id in library) TrackId(id)]),
        ),
        librarySearchAlbumCardsProvider.overrideWith(
          (ref, key) =>
              albumsFail || allAlbumsFail && key.limit > librarySearchShelfLimit
              ? Stream.error(StateError('albums'))
              : Stream.value([
                  for (final id in albums.take(key.limit)) albumSummary(id),
                ]),
        ),
        librarySearchArtistCardsProvider.overrideWith(
          (ref, key) => artistsFail
              ? Stream.error(StateError('artists'))
              : Stream.value(const []),
        ),
      ],
    );
  }

  final WidgetTester tester;
  final bool _neverLend;

  /// `uid` or `uid/token` of each search asked of a cloud account.
  final cloudAsked = <String>[];
  final _cloudGates =
      <String, Completer<Result<CloudLibrarySearchResult, SourceError>>>{};
  StreamController<List<CloudAccountView>>? _accounts;
  int accountReads = 0;

  /// The token of each search of [cloudAsked].
  final cloudTokens = <CancelToken>[];

  /// The searches of [cloudAsked] still wanted.
  List<String> get cloudRunning => [
    for (final (i, ask) in cloudAsked.indexed)
      if (!cloudTokens[i].isCancelled && _cloudGates.containsKey(ask)) ask,
  ];

  /// An adapter never lent keeps its account asked.
  Object _cloudBrowse(String uid) => _neverLend
      ? Completer<Object?>().future
      : FakeCloudBrowse(
          onLibrarySearch: (query, token, cancel) {
            final ask = token == null ? uid : '$uid/$token';
            cloudAsked.add(ask);
            cloudTokens.add(cancel);
            return (_cloudGates[ask] = Completer()).future;
          },
        );

  Future<void> answerCloud(
    String ask,
    Result<CloudLibrarySearchResult, SourceError> result,
  ) async {
    _cloudGates.remove(ask)!.complete(result);
    await wait();
  }

  Future<void> accounts(List<CloudAccountView> list) async {
    _accounts!.add(list);
    await wait();
  }

  PlaceStatus cloudStatus(String uid) =>
      view.places.firstWhere((p) => p.place == CloudPlace(uid));
  bool libraryFails;
  bool albumsFail;

  /// Only the read of every album fails, not the shelf's.
  bool allAlbumsFail = false;
  final runner = FakePluginRunner();
  final asked = <String>[];
  final _gates = <String, Completer<RunOutcome>>{};
  late final ProviderContainer container;
  String query = 'q';
  late ProviderSubscription<EverywhereView> sub;

  Future<void> open([String? text]) async {
    query = text ?? query;
    sub = container.listen(everywhereProvider(query), (_, _) {});
    await wait();
  }

  EverywhereView get view => sub.read();

  EverywhereSearch get search =>
      container.read(everywhereProvider(query).notifier);

  Future<void> wait([Duration time = Duration.zero]) async {
    await tester.pump(time);
    await tester.pump();
  }

  Future<void> answer(String ask, RunOutcome outcome) async {
    complete(ask, outcome);
    await wait();
  }

  /// [answer] without a frame: several of them land together.
  void complete(String ask, RunOutcome outcome) =>
      (_gates.remove('$query/$ask') ?? Completer<RunOutcome>()).complete(
        outcome,
      );

  List<String> rows([ResultKind kind = ResultKind.songs]) => [
    for (final hit in view.parts[kind] ?? const <SearchHit?>[])
      switch (hit) {
        null => '-',
        LibrarySongHit(:final id) => 'L${id.value}',
        LibraryAlbumHit(:final album) => 'A${album.key}',
        SourceCardHit(:final installId, :final card) => '$installId:${card.id}',
        CloudSongHit(:final accountUid, :final song) =>
          '$accountUid:${song.locator}',
        CloudAlbumHit(:final accountUid, :final album) =>
          '$accountUid:${album.id}',
        _ => '?',
      },
  ];

  Future<void> sources(AsyncValue<List<SourceRowData>> list) async {
    container.read(_listProvider.notifier).show(list);
    await wait();
  }

  PlaceStatus status(String id) =>
      view.places.firstWhere((p) => p.place == PluginPlace(id));

  Future<void> end() async {
    container.dispose();
    await tester.pump(const Duration(minutes: 10));
  }
}

void main() {
  testWidgets('"Đã ghim" asks the pinned source alone; each scope keeps its '
      'order and nothing is asked twice', (tester) async {
    final w = World(
      tester,
      ['a', 'b'],
      library: [1],
      clouds: [cloudAccount('c')],
    );
    final settings = w.container.read(settingsStoreProvider);
    await settings.write('online.sources', {
      'used': <String, int>{},
      'pins': ['b'],
    });
    await settings.write('search.scope', 'pinned');
    await w.open();
    expect(w.asked, ['q/b']);
    expect(w.cloudAsked, isEmpty);
    await w.answer('b', page(songs: ['1']));
    expect(w.rows(), ['L1', 'b:1']);
    expect(
      [for (final p in w.view.places) p.place],
      const [LibraryPlace(), PluginPlace('b')],
    );

    await settings.write('search.scope', 'all');
    await w.wait();
    expect(w.asked, ['q/b', 'q/a']);
    expect(w.cloudAsked, ['c']);
    await w.answer('a', page(songs: ['1']));
    await w.answerCloud('c', libraryAnswer('c', ['1']));
    expect(w.rows(), ['L1', 'a:1', 'b:1', 'c:1']);

    await settings.write('search.scope', 'pinned');
    await w.wait();
    expect(w.rows(), ['L1', 'b:1']);
    expect(w.asked, ['q/b', 'q/a']);
    expect(w.cloudAsked, ['c']);
    await w.end();
  });

  testWidgets('a pinned cloud kind is all of its accounts', (tester) async {
    final w = World(
      tester,
      ['a'],
      clouds: [
        cloudAccount('c'),
        cloudAccount('f', 'fake-cloud'),
        cloudAccount('d'),
      ],
      folders: true,
    );
    final settings = w.container.read(settingsStoreProvider);
    await settings.write('online.sources', {
      'used': <String, int>{},
      'pins': ['cloud:subsonic'],
    });
    await settings.write('search.scope', 'pinned');
    await w.open();
    expect(w.asked, isEmpty);
    expect(w.cloudAsked, ['c', 'd']);
    expect(
      [for (final p in w.view.places) p.place],
      const [LibraryPlace(), CloudPlace('c'), CloudPlace('d')],
    );
    await w.end();
  });

  testWidgets('an account chosen while others hang is asked at once', (
    tester,
  ) async {
    final w = World(
      tester,
      [],
      clouds: [for (var i = 0; i < 4; i++) cloudAccount('c$i')],
    );
    await w.open();
    expect(w.cloudAsked, ['c0', 'c1', 'c2']);
    await w.answerCloud('c0', libraryAnswer('c0', ['1']));
    expect(w.cloudAsked, ['c0', 'c1', 'c2', 'c3']);
    final settings = w.container.read(settingsStoreProvider);
    await settings.write('search.place', 'cloud:c3');
    await w.wait();
    expect(w.cloudRunning, ['c3']);
    // The answer that was there is kept.
    await settings.write('search.place', 'cloud:c0');
    await w.wait();
    expect(w.rows(), ['c0:1']);
    expect(w.cloudAsked, hasLength(4));
    await w.end();
  });

  testWidgets('a pinned source does not wait behind unpinned ones', (
    tester,
  ) async {
    final ids = [for (var i = 0; i <= everywhereMaxRuns; i++) 's$i'];
    final w = World(tester, ids);
    final settings = w.container.read(settingsStoreProvider);
    await settings.write('online.sources', {
      'used': <String, int>{},
      'pins': [ids.last],
    });
    await w.open();
    expect(w.asked, isNot(contains('q/${ids.last}')));
    await settings.write('search.scope', 'pinned');
    await w.wait();
    expect(w.asked.last, 'q/${ids.last}');
    expect(w.runner.cancelled, hasLength(everywhereMaxRuns));
    await w.end();
  });

  testWidgets('a chip opened under one scope asks nothing under another', (
    tester,
  ) async {
    final w = World(tester, ['a', 'b']);
    final settings = w.container.read(settingsStoreProvider);
    await settings.write('online.sources', {
      'used': <String, int>{},
      'pins': ['b'],
    });
    await w.open();
    for (final id in ['a', 'b']) {
      await w.answer(id, page(songs: ['1'], filters: ['album']));
    }
    await settings.write('search.scope', 'pinned');
    await w.wait();
    w.search.select(ResultKind.albums);
    await w.wait();
    w.search.select(null);
    await w.wait();
    await settings.write('search.scope', 'all');
    await w.wait();
    expect(w.asked, ['q/a', 'q/b', 'q/b/album']);
    await w.end();
  });

  testWidgets('while the pinned source is not listed yet, nothing unpinned is '
      'asked', (tester) async {
    final w = World(
      tester,
      ['b'],
      clouds: [cloudAccount('c')],
      list: const AsyncLoading(),
    );
    final settings = w.container.read(settingsStoreProvider);
    await settings.write('online.sources', {
      'used': <String, int>{},
      'pins': ['b'],
    });
    await settings.write('search.scope', 'pinned');
    await w.open();
    expect(w.cloudAsked, isEmpty);
    await w.sources(AsyncData([source('b')]));
    expect(w.asked, ['q/b']);
    expect(w.cloudAsked, isEmpty);
    await w.end();
  });

  testWidgets('sent again with nothing new, no row moves', (tester) async {
    final w = World(tester, ['a', 'b'], library: [1]);
    await w.open();
    await w.answer('a', failed);
    await w.answer('b', page(songs: ['1']));
    for (var i = 0; i < 2; i++) {
      w.search.resubmit();
      await w.wait();
      expect(w.rows(), ['L1', 'b:1']);
      expect(w.view.locked, isTrue);
      expect(w.status('a').retrying, isTrue);
      await w.answer('a', failed);
      expect(w.rows(), ['L1', 'b:1']);
      expect(w.status('a').state, PlaceState.failed);
    }
    expect(w.asked, ['q/a', 'q/b', 'q/a', 'q/a']);
    expect(w.view.sorts, 0);
    await w.end();
  });

  for (final (turn, move) in <(String, Future<void> Function(World))>[
    (
      'the chip was changed',
      (w) async {
        w.search.select(ResultKind.songs);
        await w.wait();
        w.search.select(null);
      },
    ),
    (
      'the scope was changed',
      (w) async {
        final settings = w.container.read(settingsStoreProvider);
        await settings.write('search.scope', 'pinned');
        await w.wait();
        await settings.write('search.scope', 'all');
      },
    ),
    (
      'the screen was left',
      (w) async {
        w.sub.close();
        await w.wait();
        await w.open();
      },
    ),
  ]) {
    testWidgets('sent again, no new order once $turn', (tester) async {
      final w = World(tester, ['a', 'b'], library: [1]);
      await w.container.read(settingsStoreProvider).write('online.sources', {
        'used': <String, int>{},
        'pins': ['a', 'b'],
      });
      await w.open();
      await w.answer('a', failed);
      await w.answer('b', page(songs: ['1']));
      w.search.resubmit();
      await w.wait();
      await move(w);
      await w.wait();
      await w.answer('a', page(songs: ['1']));
      expect(w.rows(), ['L1', 'b:1', 'a:1']);
      expect(w.view.sorts, 0);
      await w.end();
    });
  }

  testWidgets('one chosen account is the only place asked', (tester) async {
    final w = World(
      tester,
      ['a'],
      library: [1],
      clouds: [cloudAccount('c'), cloudAccount('d')],
    );
    await w.container
        .read(settingsStoreProvider)
        .write('search.place', 'cloud:d');
    await w.open();
    expect(w.asked, isEmpty);
    expect(w.cloudAsked, ['d']);
    await w.answerCloud('d', libraryAnswer('d', ['1']));
    expect(w.rows(), ['d:1']);
    // Removed while searched: nothing else is asked in its place.
    await w.accounts([cloudAccount('c')]);
    expect(w.rows(), isEmpty);
    expect(w.asked, isEmpty);
    expect(w.cloudAsked, ['d']);
    await w.end();
  });

  testWidgets('sent again, the lists get a new order from the answers there '
      'are', (tester) async {
    final w = World(tester, ['a', 'b'], library: [1]);
    await w.open();
    await w.answer('a', failed);
    await w.answer('b', page(songs: ['1', '2']));
    expect(w.rows(), ['L1', 'b:1', 'b:2']);
    // The retry of the line keeps what is shown where it is.
    w.search.retry(const PluginPlace('a'));
    await w.wait();
    await w.answer('a', page(songs: ['1']));
    expect(w.rows(), ['L1', 'b:1', 'b:2', 'a:1']);

    w.search.resubmit();
    await w.wait();
    expect(w.rows(), ['L1', 'a:1', 'b:1', 'b:2']);
    expect(w.asked, ['q/a', 'q/b', 'q/a']);
    await w.end();
  });

  testWidgets('sent again, a source that failed is asked again', (
    tester,
  ) async {
    final w = World(tester, ['a', 'b'], library: [1]);
    await w.open();
    await w.answer('a', failed);
    await w.answer('b', page(songs: ['1']));
    w.search.resubmit();
    await w.wait();
    expect(w.asked, ['q/a', 'q/b', 'q/a']);
    await w.answer('a', page(songs: ['1']));
    expect(w.rows(), ['L1', 'a:1', 'b:1']);
    expect(w.view.sorts, 1);
    await w.end();
  });

  testWidgets('cloud accounts follow the sources in the order of places', (
    tester,
  ) async {
    final w = World(
      tester,
      ['a'],
      library: [1, 2],
      clouds: [cloudAccount('c'), cloudAccount('d')],
    );
    await w.open();
    expect(w.cloudAsked, ['c', 'd']);
    await w.answerCloud('d', libraryAnswer('d', ['1', '2']));
    await w.answerCloud('c', libraryAnswer('c', ['1']));
    await w.answer('a', page(songs: ['1']));
    expect(w.rows(), ['L1', 'a:1', 'c:1', 'd:1', 'L2', 'd:2']);
    expect(
      [for (final p in w.view.places) p.place],
      const [
        LibraryPlace(),
        PluginPlace('a'),
        CloudPlace('c'),
        CloudPlace('d'),
      ],
    );
    expect(w.rows(ResultKind.albums), ['c:al', 'd:al']);
    await w.end();
  });

  testWidgets('a cloud account takes no turn of a source', (tester) async {
    final w = World(
      tester,
      [for (var i = 0; i < everywhereMaxRuns; i++) 's$i'],
      clouds: [cloudAccount('c')],
    );
    await w.open();
    expect(w.asked, hasLength(everywhereMaxRuns));
    expect(w.cloudAsked, ['c']);
    await w.end();
  });

  testWidgets('only a few cloud accounts ask their servers at once', (
    tester,
  ) async {
    final w = World(
      tester,
      [],
      clouds: [for (var i = 0; i < 5; i++) cloudAccount('c$i')],
    );
    await w.open();
    expect(w.cloudAsked, ['c0', 'c1', 'c2']);
    await w.answerCloud('c1', libraryAnswer('c1', ['1']));
    expect(w.cloudAsked, ['c0', 'c1', 'c2', 'c3']);
    await w.end();
  });

  for (final (error, kind) in [
    for (final status in [500, 502, 503, 504])
      (SourceError.fromStatus(status), OnlineFailureKind.server),
    (SourceError.fromStatus(429), OnlineFailureKind.rateLimited),
    (
      const SourceError(SourceErrorKind.notThisProtocol, statusCode: 200),
      OnlineFailureKind.invalidOutput,
    ),
  ]) {
    testWidgets('a cloud answer ${error.statusCode} is ${kind.name}', (
      tester,
    ) async {
      final w = World(tester, [], clouds: [cloudAccount('c')]);
      await w.open();
      await w.answerCloud('c', Err(error));
      expect(w.cloudStatus('c').failure?.kind, kind);
      await w.end();
    });
  }

  testWidgets('one failed account keeps the others, and its retry asks it '
      'alone', (tester) async {
    final w = World(tester, [], clouds: [cloudAccount('c'), cloudAccount('d')]);
    await w.open();
    await w.answerCloud(
      'c',
      const Err(SourceError(SourceErrorKind.unreachable)),
    );
    await w.answerCloud('d', libraryAnswer('d', ['1']));
    expect(w.cloudStatus('c').state, PlaceState.failed);
    expect(w.cloudStatus('c').failure?.kind, OnlineFailureKind.server);
    expect(w.rows(), ['L1', 'd:1']);
    w.search.retry(const CloudPlace('c'));
    await w.wait();
    expect(w.cloudAsked, ['c', 'd', 'c']);
    expect(w.cloudStatus('c').retrying, isTrue);
    await w.answerCloud('c', libraryAnswer('c', ['1']));
    expect(w.cloudStatus('c').retrying, isFalse);
    expect(w.rows(), ['L1', 'd:1', 'c:1']);
    await w.end();
  });

  testWidgets('a refused sign-in reads as one', (tester) async {
    final w = World(tester, [], clouds: [cloudAccount('c')]);
    await w.open();
    await w.answerCloud(
      'c',
      const Err(SourceError(SourceErrorKind.authFailed)),
    );
    expect(w.cloudStatus('c').failure?.kind, OnlineFailureKind.authFailed);
    await w.end();
  });

  testWidgets('with the source locked there is no cloud place, ask or read', (
    tester,
  ) async {
    final w = World(tester, ['a'], clouds: [cloudAccount('c')], locked: true);
    await w.open();
    await w.answer('a', page(songs: ['1']));
    expect(w.rows(), ['L1', 'a:1']);
    expect(w.view.places, hasLength(2));
    expect(w.cloudAsked, isEmpty);
    expect(w.accountReads, 0);
    await w.end();
  });

  testWidgets('with only the Free streaming limit there is no cloud place, '
      'ask or read', (tester) async {
    final w = World(
      tester,
      ['a'],
      clouds: [cloudAccount('c')],
      streaming: ValueNotifier(false),
    );
    await w.open();
    await w.answer('a', page(songs: ['1']));
    expect(w.rows(), ['L1', 'a:1']);
    expect(w.view.places, hasLength(2));
    expect(w.cloudAsked, isEmpty);
    expect(w.accountReads, 0);
    await w.end();
  });

  testWidgets('the limit lapsing while asked closes the cloud searches', (
    tester,
  ) async {
    final streaming = ValueNotifier(true);
    final w = World(
      tester,
      [],
      clouds: [cloudAccount('c')],
      streaming: streaming,
    );
    await w.open();
    expect(w.cloudRunning, ['c']);
    streaming.value = false;
    await w.wait();
    await w.wait();
    expect(w.cloudRunning, isEmpty);
    expect(w.view.places, hasLength(1));
    await w.end();
  });

  testWidgets('off screen the cloud runs are cancelled, and asked once more '
      'on return', (tester) async {
    final w = World(tester, [], clouds: [cloudAccount('c')]);
    await w.open();
    w.sub.close();
    await w.wait();
    expect(w.cloudTokens.single.isCancelled, isTrue);
    await w.open();
    await w.wait();
    expect(w.cloudAsked, ['c', 'c']);
    await w.answerCloud('c', libraryAnswer('c', ['1']));
    expect(w.rows(), ['L1', 'c:1']);
    await w.end();
  });

  testWidgets('a next page cut off off screen is asked again', (tester) async {
    final w = World(tester, [], clouds: [cloudAccount('c')]);
    await w.open();
    await w.answerCloud('c', libraryAnswer('c', ['1'], next: 'n'));
    w.search.select(ResultKind.songs);
    await w.wait();
    w.search.loadMore();
    await w.wait();
    w.sub.close();
    await w.wait();
    expect(w.cloudTokens.last.isCancelled, isTrue);
    await w.open();
    await w.wait();
    expect(w.cloudAsked, ['c', 'c/n', 'c/n']);
    await w.answerCloud('c/n', libraryAnswer('c', ['2']));
    expect(w.rows(), ['L1', 'c:1', 'c:2']);
    await w.end();
  });

  testWidgets('a new query leaves no cloud run of the old one', (tester) async {
    final w = World(
      tester,
      [],
      clouds: [for (var i = 0; i < 5; i++) cloudAccount('c$i')],
    );
    await w.open('old');
    w.sub.close();
    await w.open('new');
    expect(
      w.cloudTokens.where((t) => !t.isCancelled),
      hasLength(everywhereMaxCloudRuns),
    );
    await w.end();
  });

  testWidgets('accounts read after the sources answered still take their '
      'turns', (tester) async {
    final w = World(
      tester,
      ['a'],
      library: [1, 2],
      clouds: [cloudAccount('c')],
      accountsLate: true,
    );
    await w.open();
    await w.answer('a', page(songs: ['1']));
    expect(w.view.locked, isFalse);
    await w.accounts([cloudAccount('c')]);
    await w.answerCloud('c', libraryAnswer('c', ['1']));
    expect(w.rows(), ['L1', 'a:1', 'c:1', 'L2']);
    await w.end();
  });

  testWidgets('a failed next page is said, and its retry asks that page', (
    tester,
  ) async {
    final w = World(tester, [], clouds: [cloudAccount('c')]);
    await w.open();
    await w.answerCloud('c', libraryAnswer('c', ['1'], next: 'n'));
    w.search.select(ResultKind.songs);
    await w.wait();
    w.search.loadMore();
    await w.wait();
    await w.answerCloud('c/n', const Err(SourceError(SourceErrorKind.timeout)));
    expect(w.cloudStatus('c').pageFailure?.kind, OnlineFailureKind.timeout);
    expect(w.view.canLoadMore, isFalse);
    w.search.retry(const CloudPlace('c'));
    await w.wait();
    expect(w.cloudAsked, ['c', 'c/n', 'c/n']);
    await w.answerCloud('c/n', libraryAnswer('c', ['2']));
    expect(w.cloudStatus('c').pageFailure, isNull);
    expect(w.rows(), ['L1', 'c:1', 'c:2']);
    await w.end();
  });

  testWidgets('a cloud account that is offline reads as no network', (
    tester,
  ) async {
    final w = World(tester, [], clouds: [cloudAccount('c')]);
    await w.open();
    await w.answerCloud('c', const Err(SourceError(SourceErrorKind.offline)));
    expect(w.cloudStatus('c').failure?.kind, OnlineFailureKind.network);
    await w.end();
  });

  testWidgets('an account deleted while asked leaves the list', (tester) async {
    final w = World(tester, [], clouds: [cloudAccount('c'), cloudAccount('d')]);
    await w.open();
    await w.accounts([cloudAccount('d')]);
    await w.answerCloud('d', libraryAnswer('d', ['1']));
    expect(w.rows(), ['L1', 'd:1']);
    expect(w.view.places, hasLength(2));
    expect(tester.takeException(), isNull);
    await w.end();
  });

  testWidgets('the songs chip pages a cloud account', (tester) async {
    final w = World(tester, [], clouds: [cloudAccount('c')]);
    await w.open();
    await w.answerCloud('c', libraryAnswer('c', ['1'], next: 'n'));
    w.search.select(ResultKind.songs);
    await w.wait();
    expect(w.view.canLoadMore, isTrue);
    expect(w.view.byScroll, isFalse);
    w.search.loadMore();
    await w.wait();
    expect(w.cloudAsked, ['c', 'c/n']);
    // One song twice in a page is listed once.
    await w.answerCloud('c/n', libraryAnswer('c', ['2', '2']));
    expect(w.rows(), ['L1', 'c:1', 'c:2']);
    expect(w.view.canLoadMore, isFalse);
    await w.end();
  });

  testWidgets('a song found on the device asks no picture of the server', (
    tester,
  ) async {
    final w = World(
      tester,
      [],
      library: [],
      clouds: [cloudAccount('f', 'fake-cloud')],
      folders: true,
    );
    const file = CloudSongItem(
      accountUid: 'f',
      locator: 'Q.mp3',
      relPath: 'Q.mp3',
      listedCover: true,
    );
    w.container
        .read(folderSessionEntriesProvider)
        .appendPage(
          'f',
          null,
          const FolderBrowseLevel(
            folders: [],
            files: [BrowsedFile(item: file, title: 'Q')],
          ),
        );
    await w.open();
    await w.wait();
    expect(w.rows(), ['f:Q.mp3']);
    final hit = w.view.parts[ResultKind.songs]!.single! as CloudSongHit;
    expect(hit.song.listedCover, isFalse);
    expect(hit.file!.item.listedCover, isFalse);
    await w.end();
  });

  testWidgets('a server that does not answer is a failed place, though a '
      'folder is known by the name', (tester) async {
    final w = World(
      tester,
      [],
      library: [],
      clouds: [cloudAccount('f', 'fake-cloud')],
      folders: true,
      adapter: (_) => FakeCloudBrowse(
        supportsServerSearch: true,
        onFolderSearch: (_, _, _) async =>
            const Err(SourceError(SourceErrorKind.unreachable)),
      ),
    );
    w.container
        .read(folderSessionEntriesProvider)
        .appendPage(
          'f',
          null,
          FolderBrowseLevel(
            folders: [
              BrowsedFolder(
                folder: const CloudFolder(id: 'q', name: 'q'),
                cover: NoCover(),
              ),
            ],
            files: const [],
          ),
        );
    await w.open();
    await w.wait(const Duration(seconds: 1));
    expect(w.cloudStatus('f').state, PlaceState.failed);
    expect(w.cloudStatus('f').failure!.kind, OnlineFailureKind.server);
    await w.end();
  });

  testWidgets('a source of folders is waited for in songs only', (
    tester,
  ) async {
    final w = World(
      tester,
      [],
      library: [],
      clouds: [cloudAccount('f', 'fake-cloud')],
      folders: true,
      neverLend: true,
    );
    await w.open();
    expect(w.view.kinds, contains(ResultKind.songs));
    expect(w.view.kinds, isNot(contains(ResultKind.albums)));
    expect(w.view.kinds, isNot(contains(ResultKind.artists)));
    await w.end();
  });

  testWidgets('both sources are asked at once and the library shows first', (
    tester,
  ) async {
    final w = World(tester, ['a', 'b'], library: [1, 2]);
    await w.open();
    expect(w.asked, ['q/a', 'q/b']);
    expect(w.runner.maxInFlight, 2);
    expect(w.rows(), ['L1', '-', '-', 'L2', '-', '-']);
    expect(w.status('a').state, PlaceState.running);
    await w.end();
  });

  testWidgets('"Tất cả" shows 6 songs; a place still asked keeps its turns', (
    tester,
  ) async {
    final w = World(tester, ['a'], library: [1, 2, 3, 4, 5]);
    await w.open();
    expect(w.rows(), ['L1', '-', 'L2', '-', 'L3', '-']);
    await w.answer('a', page(songs: ['1', '2', '3', '4']));
    expect(w.rows(), ['L1', 'a:1', 'L2', 'a:2', 'L3', 'a:3']);
    await w.end();
  });

  testWidgets('a songs chip opened early starts with the rows seen only', (
    tester,
  ) async {
    final w = World(
      tester,
      ['a', 'b'],
      library: [for (var i = 1; i <= 30; i++) i],
    );
    await w.open();
    w.search.select(ResultKind.songs);
    await w.wait();
    await w.answer('a', page(songs: ['1', '2']));
    await w.answer('b', page(songs: ['1', '2']));
    expect(w.rows().take(8), [
      'L1',
      'L2',
      'L3',
      'a:1',
      'b:1',
      'L4',
      'a:2',
      'b:2',
    ]);
    await w.end();
  });

  testWidgets('a long library shelf does not push the sources to the end', (
    tester,
  ) async {
    final w = World(
      tester,
      ['a'],
      albums: [for (var i = 1; i <= 20; i++) '$i'],
    );
    await w.open();
    w.search.select(ResultKind.albums);
    await w.wait();
    await w.answer('a', page(albums: ['al']));
    expect(w.rows(ResultKind.albums).take(9), [
      'A1',
      'A2',
      'A3',
      'A4',
      'A5',
      'A6',
      'A7',
      'a:al',
      'A8',
    ]);
    await w.end();
  });

  testWidgets('every card seen of a source stays first in its chip', (
    tester,
  ) async {
    final w = World(tester, ['a', 'b']);
    await w.open();
    await w.answer('a', page(albums: ['1'], filters: ['album']));
    await w.answer('b', page(albums: [for (var i = 1; i <= 8; i++) '$i']));
    final seen = w.rows(ResultKind.albums);
    expect(seen, hasLength(9));
    w.search.select(ResultKind.albums);
    await w.wait();
    await w.answer('a/album', page(albums: ['1', '2', '3', '4']));
    expect(w.rows(ResultKind.albums), [...seen, 'a:2', 'a:3', 'a:4']);
    await w.end();
  });

  testWidgets('a source after 5 seconds joins the end and moves nothing', (
    tester,
  ) async {
    final w = World(tester, ['a', 'b'], library: [1, 2]);
    await w.open();
    await w.answer('b', page(songs: ['1']));
    await w.wait(const Duration(seconds: 4));
    expect(w.rows(), contains('-'));
    await w.wait(const Duration(seconds: 2));
    expect(w.rows(), ['L1', 'b:1', 'L2']);
    await w.answer('a', page(songs: ['1']));
    expect(w.rows(), ['L1', 'b:1', 'L2', 'a:1']);
    await w.end();
  });

  testWidgets('a chip asks each filter once, a late one goes to the end', (
    tester,
  ) async {
    final w = World(tester, ['a', 'b']);
    await w.open();
    await w.answer('a', page(songs: ['1'], albums: ['al'], filters: ['album']));
    await w.answer('b', page(albums: ['al']));
    w.search.select(ResultKind.albums);
    await w.wait();
    expect(w.asked, ['q/a', 'q/b', 'q/a/album']);
    expect(w.rows(ResultKind.albums).take(2), ['a:al', 'b:al']);
    await w.wait(const Duration(seconds: 7));
    await w.answer('a/album', page(albums: ['al', 'al9']));
    expect(w.rows(ResultKind.albums), ['a:al', 'b:al', 'a:al9']);
    w.search.select(null);
    await w.wait();
    w.search.select(ResultKind.albums);
    await w.wait();
    expect(w.asked, hasLength(3));
    await w.end();
  });

  testWidgets('a retry asks only the failed source; it joins the end', (
    tester,
  ) async {
    final w = World(tester, ['a', 'b']);
    await w.open();
    await w.answer('a', failed);
    await w.answer('b', page(songs: ['1', '2']));
    expect(w.status('a').state, PlaceState.failed);
    expect(w.status('a').failure, isNotNull);
    expect(w.status('b').state, PlaceState.done);
    expect(w.rows(), ['L1', 'b:1', 'b:2']);
    w.search.retry(const PluginPlace('a'));
    await w.wait();
    expect(w.asked, ['q/a', 'q/b', 'q/a']);
    expect(w.status('a').state, PlaceState.running);
    await w.answer('a', page(songs: ['1']));
    expect(w.rows(), ['L1', 'b:1', 'b:2', 'a:1']);
    await w.end();
  });

  testWidgets('a failed filter goes under the list, not to the places', (
    tester,
  ) async {
    final w = World(tester, ['a']);
    await w.open();
    // An answer with nothing in it has no filters to ask.
    await w.answer('a', page(songs: ['1'], filters: ['album']));
    w.search.select(ResultKind.albums);
    await w.wait();
    expect(w.asked, contains('q/a/album'));
    await w.answer('a/album', failed);
    expect(w.status('a').state, PlaceState.done);
    expect(w.status('a').pageFailure, isNotNull);
    w.search.retry(const PluginPlace('a'));
    await w.wait();
    expect(w.status('a').pageFailure, isNull);
    expect(w.asked.last, 'q/a/album');
    await w.answer('a/album', page(albums: ['1']));
    expect(w.rows(ResultKind.albums), ['a:1']);
    await w.end();
  });

  testWidgets('the answers are in when all came or the wait is over', (
    tester,
  ) async {
    final w = World(tester, ['a', 'b']);
    await w.open();
    await w.answer('a', failed);
    expect(w.view.locked, isFalse);
    await w.wait(const Duration(seconds: 6));
    expect(w.view.locked, isTrue);
    w.search.retry(const PluginPlace('a'));
    await w.wait();
    expect(w.view.locked, isTrue);
    expect(w.status('a').retrying, isTrue);
    expect(w.status('a').failure, isNotNull);
    await w.answer('a', failed);
    expect(w.status('a').retrying, isFalse);
    expect(w.status('a').state, PlaceState.failed);
    await w.end();
  });

  testWidgets('a failed library leaves the sources on screen', (tester) async {
    final w = World(tester, ['a'], libraryFails: true);
    await w.open();
    await w.answer('a', page(songs: ['1']));
    expect(w.view.places.first.state, PlaceState.failed);
    expect(w.rows(), ['a:1']);
    await w.end();
  });

  testWidgets('a failed read of albums is a failure, and a retry reads again', (
    tester,
  ) async {
    final w = World(tester, ['a'], albums: ['1'])..albumsFail = true;
    await w.open();
    await w.answer('a', page(songs: ['1']));
    expect(w.view.places.first.state, PlaceState.failed);
    w.search.select(ResultKind.songs);
    await w.wait();
    expect(w.view.places.first.state, PlaceState.done);
    w.search.select(ResultKind.albums);
    await w.wait();
    expect(w.view.places.first.state, PlaceState.failed);
    w.albumsFail = false;
    w.search.retry(const LibraryPlace());
    await w.wait();
    expect(w.view.places.first.state, PlaceState.done);
    expect(w.rows(ResultKind.albums), ['A1']);
    await w.end();
  });

  testWidgets('a source with a kept answer is asked its filter too', (
    tester,
  ) async {
    final ids = [for (var i = 0; i < 7; i++) 's$i'];
    final w = World(tester, ids);
    final kept = w.container.listen(
      onlineSourceSearchProvider((installId: 's6', query: 'q')),
      (_, _) {},
    );
    await w.wait();
    await w.answer('s6', page(songs: ['1'], filters: ['track']));
    expect(kept.read(), isA<SearchResults>());
    await w.open();
    w.search.select(ResultKind.songs);
    for (final id in ids.take(everywhereMaxRuns)) {
      w.complete(id, page(songs: ['1']));
    }
    await w.wait();
    expect(w.asked, contains('q/s6/track'));
    await w.end();
  });

  testWidgets('a chip that times out out of sight keeps late ones last', (
    tester,
  ) async {
    final w = World(tester, ['a', 'b'], library: []);
    await w.open();
    await w.answer('a', page(filters: ['track'], albums: ['al']));
    await w.answer('b', page(filters: ['track'], albums: ['al']));
    w.search.select(ResultKind.songs);
    await w.wait();
    await w.answer('b/track', page(songs: ['9']));
    w.search.select(null);
    await w.wait(const Duration(seconds: 6));
    await w.answer('a/track', page(songs: ['8']));
    w.search.select(ResultKind.songs);
    await w.wait();
    expect(w.rows(), ['b:9', 'a:8']);
    await w.end();
  });

  testWidgets('nothing locks before the sources are known', (tester) async {
    final w = World(tester, ['a'], list: const AsyncLoading());
    await w.open();
    await w.wait(const Duration(seconds: 6));
    await w.sources(AsyncData([source('a')]));
    expect(w.rows(), ['L1', '-', '-', '-', '-', '-']);
    await w.end();
  });

  testWidgets('sources that cannot be listed leave the library done', (
    tester,
  ) async {
    final w = World(
      tester,
      [],
      list: AsyncError(StateError('list'), StackTrace.empty),
    );
    await w.open();
    expect(w.view.places.single.state, PlaceState.done);
    await w.end();
  });

  testWidgets('a source removed while asked is dropped', (tester) async {
    final w = World(tester, ['a', 'b']);
    await w.open();
    await w.sources(AsyncData([source('b')]));
    expect(w.runner.cancelled, hasLength(1));
    await w.answer('b', page(songs: ['1']));
    expect(w.rows(), ['L1', 'b:1']);
    expect(w.view.places, hasLength(2));
    await w.end();
  });

  testWidgets('a page retry asks only the page this chip shows', (
    tester,
  ) async {
    final w = World(tester, ['a']);
    await w.open();
    await w.answer('a', page(songs: ['1'], filters: ['track'], next: 'g'));
    // A chip without a filter pages the general search.
    w.search.select(ResultKind.albums);
    await w.wait();
    w.search.loadMore(scrolled: true);
    await w.wait();
    await w.answer('a//g', failed);
    // "Tất cả" has no next pages: it neither shows nor retries that one.
    expect(w.status('a').pageFailure, isNotNull);
    w.search.select(null);
    await w.wait();
    expect(w.status('a').pageFailure, isNull);
    w.asked.clear();
    w.search.retry(const PluginPlace('a'));
    await w.wait();
    expect(w.asked, isEmpty);
    w.search.select(ResultKind.songs);
    await w.wait();
    await w.answer('a/track', page(songs: ['1'], next: 'n'));
    w.search.loadMore();
    await w.wait();
    await w.answer('a/track/n', failed);
    w.asked.clear();
    w.search.retry(const PluginPlace('a'));
    await w.wait();
    expect(w.asked, ['q/a/track/n']);
    await w.answer('a/track/n', page(songs: ['2']));
    expect(w.rows(), ['L1', 'a:1', 'a:2']);
    await w.end();
  });

  testWidgets('a rate limited place says how long to wait', (tester) async {
    final w = World(tester, ['a']);
    await w.open();
    await w.answer(
      'a',
      const RunScriptError(
        RunErrorKind.rateLimited,
        'm',
        retryAfter: Duration(seconds: 30),
      ),
    );
    expect(w.status('a').retryAt, isNotNull);
    expect(w.status('a').span, const Duration(seconds: 30));
    await w.end();
  });

  testWidgets('next pages are a round of their own, late ones last', (
    tester,
  ) async {
    final w = World(tester, ['a', 'b']);
    await w.open();
    for (final id in ['a', 'b']) {
      await w.answer(id, page(songs: ['1'], filters: ['track']));
    }
    w.search.select(ResultKind.songs);
    await w.wait();
    for (final id in ['a', 'b']) {
      await w.answer('$id/track', page(songs: ['1'], next: 'n'));
    }
    w.search.loadMore();
    await w.wait();
    await w.answer('b/track/n', page(songs: ['2'], next: 'm'));
    expect(w.rows(), ['L1', 'a:1', 'b:1', '-', 'b:2', '-']);
    // Not before this round has locked.
    w.asked.clear();
    w.search.loadMore(scrolled: true);
    await w.wait();
    expect(w.asked, isEmpty);
    await w.answer('a/track/n', page(songs: ['2'], next: 'm'));
    expect(w.rows(), ['L1', 'a:1', 'b:1', 'a:2', 'b:2']);

    w.search.loadMore();
    await w.wait();
    await w.answer('b/track/m', page(songs: ['3']));
    await w.wait(const Duration(seconds: 6));
    await w.answer('a/track/m', page(songs: ['3']));
    expect(w.rows().skip(5), ['b:3', 'a:3']);
    await w.end();
  });

  testWidgets('a chip keeps the order "Tất cả" locked', (tester) async {
    final w = World(tester, ['a', 'b'], library: [1, 2]);
    await w.open();
    await w.answer('b', page(songs: ['1']));
    await w.wait(const Duration(seconds: 6));
    await w.answer('a', page(songs: ['1']));
    w.search.select(ResultKind.songs);
    await w.wait();
    expect(w.rows(), ['L1', 'b:1', 'L2', 'a:1']);
    await w.end();
  });

  testWidgets('which source answers first does not change the list', (
    tester,
  ) async {
    final w = World(tester, ['a', 'b'], library: [1, 2]);
    final answers = {
      'a': page(songs: ['1', '2', '3']),
      'b': page(songs: ['1']),
    };
    for (final (query, order) in [
      ('first', ['a', 'b']),
      ('second', ['b', 'a']),
    ]) {
      await w.open(query);
      for (final id in order) {
        await w.answer(id, answers[id]!);
      }
      expect(w.rows(), ['L1', 'a:1', 'b:1', 'L2', 'a:2', 'a:3']);
      w.sub.close();
    }
    await w.end();
  });

  testWidgets('the mark follows the source when two use one id', (
    tester,
  ) async {
    final w = World(tester, ['a', 'b']);
    await w.open();
    await w.answer('a', page(songs: ['x']));
    await w.answer('b', page(songs: ['x']));
    final rows = w.view.parts[ResultKind.songs]!.nonNulls.toList();
    expect(
      [for (final hit in rows) w.view.trackOf(hit)],
      [const TrackId(1), null, null],
    );
    w.search.recordPlayed({
      rows[1].key: const TrackId(7),
      rows[2].key: const TrackId(8),
    });
    expect(
      [for (final hit in rows) w.view.trackOf(hit)],
      const [TrackId(1), TrackId(7), TrackId(8)],
    );
    await w.end();
  });

  testWidgets('of two failed sources a retry asks one', (tester) async {
    final w = World(tester, ['a', 'b']);
    await w.open();
    await w.answer('a', failed);
    await w.answer('b', failed);
    w.search.retry(const PluginPlace('a'));
    await w.wait();
    expect(w.asked, ['q/a', 'q/b', 'q/a']);
    expect(w.status('b').state, PlaceState.failed);
    await w.end();
  });

  testWidgets('a retried library joins the end', (tester) async {
    final w = World(tester, ['a'], libraryFails: true);
    await w.open();
    await w.answer('a', page(songs: ['1']));
    w.libraryFails = false;
    w.search.retry(const LibraryPlace());
    await w.wait();
    expect(w.view.places.first.state, PlaceState.done);
    expect(w.rows(), ['a:1', 'L1']);
    await w.end();
  });

  testWidgets('a shelf is not passed off as every album', (tester) async {
    final w = World(tester, [], albums: ['1'])..allAlbumsFail = true;
    await w.open();
    expect(w.view.places.single.state, PlaceState.done);
    w.search.select(ResultKind.albums);
    await w.wait();
    expect(w.view.places.single.state, PlaceState.failed);
    expect(w.rows(ResultKind.albums), ['A1']);
    await w.end();
  });

  testWidgets('a failed read of artists is a failure', (tester) async {
    final w = World(tester, [], artistsFail: true);
    await w.open();
    expect(w.view.places.single.state, PlaceState.failed);
    await w.end();
  });

  testWidgets('the kinds some place has or may have', (tester) async {
    final w = World(tester, ['a']);
    await w.open();
    expect(w.view.kinds, ResultKind.values.toSet());
    await w.answer('a', page(songs: ['1'], filters: ['artist']));
    expect(w.view.kinds, {ResultKind.songs, ResultKind.artists});
    await w.end();
  });

  testWidgets('a new query cancels the old runs and takes none of them', (
    tester,
  ) async {
    final w = World(tester, ['a', 'b']);
    await w.open('old');
    w.sub.close();
    await w.open('new');
    expect(
      [for (final r in w.runner.cancelled) (r.input as Map)['query']],
      ['old', 'old'],
    );
    w.query = 'old';
    await w.answer('a', page(songs: ['stale']));
    w.query = 'new';
    await w.answer('a', page(songs: ['1']));
    await w.answer('b', page(songs: ['1']));
    expect(w.rows(), ['L1', 'a:1', 'b:1']);
    await w.end();
  });

  testWidgets('never more than 6 runs: searches, filters and next pages', (
    tester,
  ) async {
    final ids = [for (var i = 0; i < 10; i++) 's$i'];
    final w = World(tester, ids);
    await w.open();
    expect(w.asked, hasLength(everywhereMaxRuns));
    for (final id in ids) {
      await w.answer(id, page(songs: ['1'], filters: ['track']));
    }
    expect(w.asked, hasLength(10));
    w.search.select(ResultKind.songs);
    await w.wait();
    expect(w.asked, hasLength(16));
    for (final id in ids) {
      await w.answer('$id/track', page(songs: ['1'], next: 'n'));
    }
    expect(w.asked, hasLength(20));
    w.search.loadMore();
    await w.wait();
    expect(w.asked, hasLength(26));
    for (final id in ids) {
      await w.answer('$id/track/n', page(songs: ['2']));
    }
    expect(w.asked, hasLength(30));
    expect(w.runner.maxInFlight, everywhereMaxRuns);
    await w.end();
  });

  testWidgets('time away does not count towards the 5 seconds', (tester) async {
    final w = World(tester, ['a']);
    await w.open();
    await w.wait(const Duration(seconds: 2));
    w.sub.pause();
    await w.wait(const Duration(minutes: 1));
    expect(w.runner.cancelled, hasLength(1));
    w.sub.resume();
    await w.wait();
    expect(w.asked, hasLength(2));
    await w.wait(const Duration(milliseconds: 2800));
    expect(w.rows(), contains('-'));
    await w.wait(const Duration(milliseconds: 400));
    expect(w.rows(), ['L1']);
    await w.end();
  });

  testWidgets('back within 5 minutes: same order, nothing asked again', (
    tester,
  ) async {
    final w = World(tester, ['a', 'b']);
    await w.open();
    await w.answer('b', page(songs: ['1']));
    await w.wait(const Duration(seconds: 6));
    await w.answer('a', page(songs: ['1']));
    expect(w.rows(), ['L1', 'b:1', 'a:1']);
    w.sub.close();
    await w.wait(const Duration(minutes: 4));
    await w.open();
    expect(w.rows(), ['L1', 'b:1', 'a:1']);
    expect(w.asked, hasLength(2));
    w.sub.close();
    await w.wait(const Duration(minutes: 6));
    await w.open();
    expect(w.asked, hasLength(4));
    await w.end();
  });

  testWidgets('the end of a chip pages every source that has more', (
    tester,
  ) async {
    final w = World(tester, ['a', 'b', 'c']);
    await w.open();
    for (final id in ['a', 'b', 'c']) {
      await w.answer(id, page(songs: ['1'], filters: ['track']));
    }
    w.search.select(ResultKind.songs);
    await w.wait();
    await w.answer('a/track', page(songs: ['1'], next: 'n'));
    await w.answer('b/track', page(songs: ['1'], next: 'n'));
    await w.answer('c/track', page(songs: ['1']));
    expect(w.view.canLoadMore, isTrue);
    expect(w.view.byScroll, isFalse);
    w.asked.clear();
    w.search.loadMore();
    await w.wait();
    expect(w.asked, ['q/a/track/n', 'q/b/track/n']);
    // One round at a time.
    w.search.loadMore(scrolled: true);
    await w.wait();
    expect(w.asked, hasLength(2));
    await w.answer('a/track/n', failed);
    await w.answer('b/track/n', page(songs: ['2']));
    expect(w.rows(), ['L1', 'a:1', 'b:1', 'c:1', 'b:2']);
    expect(w.status('a').pageFailure, isNotNull);
    expect(w.status('a').state, PlaceState.done);
    await w.end();
  });

  testWidgets('a source without the filter pages only on a scroll', (
    tester,
  ) async {
    final w = World(tester, ['a']);
    await w.open();
    await w.answer('a', page(songs: ['1'], next: 'n'));
    w.search.select(ResultKind.songs);
    await w.wait();
    expect(w.view.byScroll, isTrue);
    w.search.loadMore();
    await w.wait();
    expect(w.asked, ['q/a']);
    w.search.loadMore(scrolled: true);
    await w.wait();
    await w.answer('a//n', page(songs: ['2']));
    expect(w.rows(), ['L1', 'a:1', 'a:2']);
    await w.end();
  });
}
