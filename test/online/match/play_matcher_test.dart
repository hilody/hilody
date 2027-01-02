import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/domain/search/track_hit.dart';
import 'package:hilody/src/library/domain/search/track_search.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/media/domain/remote_track_info.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/online/data/match/play_match_store.dart';
import 'package:hilody/src/online/data/match/play_matcher.dart';
import 'package:hilody/src/online/data/run/streaming_run_client.dart';
import 'package:hilody/src/online/data/tracks/online_track_writer.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/domain/match/play_candidate.dart';
import 'package:hilody/src/online/domain/match/play_result.dart';
import 'package:hilody/src/plugins/data/run/run_cancel.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import '../../lyrics/support/fake_plugin_runner.dart';

const PlayKey _key = (installId: 'view-only', itemId: '1');
const _wanted = WantedSong(title: 'Hello', artist: 'Adele', durationMs: 200000);

class _Store implements PlayMatchStore {
  TrackId? remembered;

  /// `installId/itemId` of every version written.
  final saved = <String>[];
  final savedTracks = <TrackId>[];

  /// Of every write, whether the user picked it.
  final chosenWrites = <bool>[];
  final released = <PlayKey>[];

  @override
  Future<void> releasePick(PlayKey key, {required int before}) async =>
      released.add(key);

  /// The source changed: its card cannot be written.
  bool refuses = false;

  /// The reads the matcher never makes.
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Stream<Map<String, MatchedTrack>> watchMatched(String fromInstall) =>
      const Stream.empty();

  @override
  Future<TrackId?> reuse(PlayKey key, {bool Function()? cancelled}) async =>
      remembered;

  @override
  Future<TrackId> saveCard(
    PlayKey key,
    String installId,
    OnlineCard card, {
    bool chosen = false,
    bool Function()? cancelled,
  }) async {
    if (cancelled?.call() ?? false) throw const OnlineWriteCancelled();
    if (refuses) throw const OnlineWriteRefused('plugin changed');
    saved.add('$installId/${card.id}');
    chosenWrites.add(chosen);
    return const TrackId(7);
  }

  @override
  Future<void> saveTrack(
    PlayKey key,
    TrackId track, {
    bool chosen = false,
    bool Function()? cancelled,
  }) async {
    savedTracks.add(track);
    chosenWrites.add(chosen);
  }
}

class _Search implements TrackSearch {
  var hits = <int>[];
  final queries = <String>[];

  /// The hits of one query; [hits] for the others.
  final byQuery = <String, List<int>>{};

  @override
  Future<({List<TrackHit> rows, int total})> searchTracks(
    String query, {
    int offset = 0,
    int limit = trackSearchMaxLimit,
  }) async {
    queries.add(query);
    final found = byQuery[query] ?? hits;
    return (
      rows: [for (final id in found) TrackHit(id: TrackId(id), title: 'Hello')],
      total: found.length,
    );
  }
}

TrackInfo _song(
  TrackId id, {
  int ms = 200000,
  RemoteTrackInfo? remote,
  bool cloudGone = false,
}) => TrackInfo(
  id: id,
  title: 'Hello',
  artist: 'Adele',
  durationMs: ms,
  status: TrackAvailability.present,
  relPath: 'a.mp3',
  remote: remote,
  cloudGone: cloudGone,
);

Map<String, Object?> _item(String id, {int ms = 200000}) => {
  'id': id,
  'title': 'Hello',
  'artist': 'Adele',
  'durationMs': ms,
};

RunOk _page(
  List<Map<String, Object?>> items, {
  List<Map<String, Object?>> filters = const [],
}) => RunOk(jsonEncode({'items': items, 'filters': filters}));

final _sure = _page([_item('s')]);
final _unsure = _page([_item('u', ms: 260000)]);
final _nothing = _page(const []);

// The device is offline: the socket of the run's fetch failed. A script that
// only says "network" is a server fault to the app.
const _socketDown = FetchFailureInfo(kind: FetchFailureKind.network);
const _networkDown = RunScriptError(
  RunErrorKind.network,
  'down',
  fetchFailure: _socketDown,
);
const _tooMany = RunScriptError(RunErrorKind.rateLimited, '429');

void main() {
  late FakePluginRunner runner;
  late _Store store;
  late _Search search;
  late List<OnlineCard> refreshed;
  late PlayMatcher matcher;
  late TrackInfo Function(TrackId id) row;
  late RemoteSources sources;

  setUp(() {
    runner = FakePluginRunner();
    store = _Store();
    search = _Search();
    refreshed = [];
    row = _song;
    sources = RemoteSources.unknown;
    matcher = PlayMatcher(
      store: store,
      search: search,
      loadRows: (ids) async => [for (final id in ids) row(id)],
      remoteSources: () => sources,
      client: StreamingRunClient(
        runner,
        refreshAlbums: (_, cards) async => refreshed.addAll(cards),
      ),
      now: () => DateTime(2027),
    );
  });

  void answer(String source, RunOutcome outcome, {Duration? after}) =>
      runner.on(source, 'music.search', (_, _) async {
        // reuse-ok: test-real-sleep: simulated-latency: the fake clock of testWidgets moves it
        if (after != null) await Future<void>.delayed(after);
        return outcome;
      });

  Future<PlayMatchResult> match(
    List<String> sources, {
    bool background = false,
    bool fresh = false,
    bool keep = false,
    RunCancel? cancel,
    PlayKey key = _key,
  }) => matcher.match(
    key,
    _wanted,
    sources: sources,
    background: background,
    fresh: fresh,
    keep: keep,
    cancel: cancel,
  );

  /// The result once it is there, without moving the clock past [step]s.
  Future<PlayMatchResult?> after(
    WidgetTester tester,
    Future<PlayMatchResult> future,
    List<Duration> steps,
  ) async {
    PlayMatchResult? result;
    unawaited(future.then((r) => result = r));
    await tester.pump();
    for (final step in steps) {
      await tester.pump(step);
    }
    await tester.pump();
    return result;
  }

  testWidgets('a remembered version asks nobody', (tester) async {
    store.remembered = const TrackId(3);
    final result = await after(tester, match(['a']), []);
    expect((result! as Matched).track, const TrackId(3));
    expect(runner.calls, isEmpty);
  });

  testWidgets('only a version that is saved takes the place of a pick', (
    tester,
  ) async {
    answer('a', _sure);
    await after(tester, match(['a']), []);
    expect(store.released, isEmpty);

    await after(tester, match(['a'], keep: true), []);
    search.hits = [4];
    await after(tester, match(['a'], keep: true), []);
    expect(store.released, [_key, _key]);
  });

  testWidgets('a save is not given up by a later tap', (tester) async {
    answer('a', _sure, after: const Duration(seconds: 1));
    final save = match(['a'], keep: true);
    await tester.pump();
    final tap = match(['a'], key: (installId: 'view-only', itemId: '2'));
    final result = await after(tester, save, [const Duration(seconds: 1)]);
    expect(result, isA<Matched>());
    // The tap finishes too: its lookup leaves no timer behind.
    expect(
      await after(tester, tap, [const Duration(seconds: 1)]),
      isA<Matched>(),
    );
  });

  testWidgets('a Library song sends no request', (tester) async {
    search.hits = [4];
    final result = await after(tester, match(['a']), []);
    expect((result! as Matched).track, const TrackId(4));
    expect(store.savedTracks, [const TrackId(4)]);
    expect(runner.calls, isEmpty);
  });

  testWidgets('a sure first source in time: no other is asked', (tester) async {
    answer('a', _sure, after: const Duration(seconds: 4));
    final result = await after(tester, match(['a', 'b']), [
      const Duration(seconds: 4),
    ]);
    expect(result, isA<Matched>());
    expect(runner.callsOf('b'), 0);
    expect(store.saved, ['a/s']);
  });

  testWidgets('a hanging source holds the result for 5 s only', (tester) async {
    runner.blockUntilCancelled('a', 'music.search');
    answer('b', _sure);
    final future = match(['a', 'b']);
    expect(await after(tester, future, [const Duration(seconds: 4)]), isNull);
    expect(runner.callsOf('b'), 0);
    final result = await after(tester, future, [const Duration(seconds: 1)]);
    final failed = (result! as Matched).failed;
    expect(failed.keys, ['a']);
    expect(failed['a']!.kind, OnlineFailureKind.timeout);
    expect(store.saved, ['b/s']);
    expect(runner.cancelled.single.installId, 'a');
  });

  testWidgets('a hanging source and no sure version: done at 5 s', (
    tester,
  ) async {
    runner.blockUntilCancelled('a', 'music.search');
    answer('b', _unsure);
    final result = await after(tester, match(['a', 'b']), [
      const Duration(seconds: 5),
    ]);
    expect((result! as Unsure).failed.keys, ['a']);
  });

  testWidgets('the only answer is waited for past 5 s', (tester) async {
    answer('a', _sure, after: const Duration(seconds: 8));
    final result = await after(tester, match(['a']), [
      const Duration(seconds: 5),
      const Duration(seconds: 3),
    ]);
    expect(result, isA<Matched>());
  });

  testWidgets('two sure sources: the earlier one, not the faster one', (
    tester,
  ) async {
    answer('a', _nothing);
    answer('b', _sure, after: const Duration(seconds: 2));
    answer('c', _sure, after: const Duration(seconds: 1));
    final future = match(['a', 'b', 'c']);
    expect(await after(tester, future, [const Duration(seconds: 1)]), isNull);
    await after(tester, future, [const Duration(seconds: 1)]);
    expect(store.saved, ['b/s']);
  });

  testWidgets('no more than 3 of the other sources at once', (tester) async {
    answer('a', _nothing);
    for (final id in ['b', 'c', 'd', 'e']) {
      answer(id, _nothing, after: const Duration(seconds: 1));
    }
    final result = await after(tester, match(['a', 'b', 'c', 'd', 'e']), [
      Duration.zero,
    ]);
    expect(result, isNull);
    expect(runner.callsOf('d'), 1);
    expect(runner.callsOf('e'), 0);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(runner.callsOf('e'), 1);
  });

  testWidgets('all without network is offline, not "not found"', (
    tester,
  ) async {
    answer('a', _networkDown);
    answer('b', _networkDown);
    expect(await after(tester, match(['a', 'b']), []), isA<Offline>());
  });

  testWidgets('an empty page over a failed socket is offline too', (
    tester,
  ) async {
    answer('a', const RunOk('{"items": []}', fetchFailure: _socketDown));
    expect(await after(tester, match(['a']), []), isA<Offline>());
  });

  testWidgets('a script that only says "network" is not offline', (
    tester,
  ) async {
    answer('a', const RunScriptError(RunErrorKind.network, 'down'));
    final result = await after(tester, match(['a']), []);
    expect((result! as NotFound).failed['a']!.kind, OnlineFailureKind.server);
  });

  testWidgets('one source fails, another is sure', (tester) async {
    answer('a', _networkDown);
    answer('b', _sure);
    final result = await after(tester, match(['a', 'b']), []);
    expect((result! as Matched).failed.keys, ['a']);
  });

  testWidgets('without network and one not set up: offline, with why', (
    tester,
  ) async {
    answer('a', const RunNeedsConfig(['Key']));
    answer('b', _networkDown);
    final result = await after(tester, match(['a', 'b']), []);
    expect(
      {
        for (final e in (result! as Offline).failed.entries)
          e.key: e.value.kind,
      },
      {'a': OnlineFailureKind.needsConfig, 'b': OnlineFailureKind.network},
    );
  });

  testWidgets('nobody answered and one rests: rate limited', (tester) async {
    final until = DateTime(2027, 1, 2);
    answer('a', const RunNeedsConfig(['Key']));
    answer('b', RunPaused(until));
    final result = await after(tester, match(['a', 'b']), []);
    expect((result! as RateLimited).until, until);
  });

  testWidgets('one answered: not found, whatever the others say', (
    tester,
  ) async {
    answer('a', _networkDown);
    answer('b', _nothing);
    expect(await after(tester, match(['a', 'b']), []), isA<NotFound>());
  });

  testWidgets('a failure is not remembered for the session', (tester) async {
    answer('a', _networkDown);
    await after(tester, match(['a']), []);
    await after(tester, match(['a']), []);
    expect(runner.calls, hasLength(2));
  });

  testWidgets('a slow source is waited for when the others have nothing', (
    tester,
  ) async {
    answer('a', _sure, after: const Duration(seconds: 7));
    answer('b', _nothing);
    final future = match(['a', 'b']);
    expect(await after(tester, future, [const Duration(seconds: 5)]), isNull);
    expect(
      await after(tester, future, [const Duration(seconds: 2)]),
      isA<Matched>(),
    );
  });

  testWidgets('hanging sources give up their places at 5 s', (tester) async {
    answer('a', _nothing);
    for (final id in ['b', 'c', 'd']) {
      runner.blockUntilCancelled(id, 'music.search');
    }
    answer('e', _sure);
    final result = await after(tester, match(['a', 'b', 'c', 'd', 'e']), [
      const Duration(seconds: 5),
    ]);
    expect((result! as Matched).failed.keys, ['b', 'c', 'd']);
    expect(store.saved, ['e/s']);
  });

  testWidgets('not sure by title and artist: the title alone is searched', (
    tester,
  ) async {
    search.byQuery['Hello'] = [5];
    final result = await after(tester, match(const []), []);
    expect(search.queries, ['Hello Adele', 'Hello']);
    expect((result! as Matched).track, const TrackId(5));
  });

  testWidgets('a Library song that cannot play is left out', (tester) async {
    const remote = RemoteTrackInfo(sourceId: 1, installId: 'p', locator: 'x');
    search.hits = [4];
    for (final (live, locked, gone) in [
      (false, false, false),
      (true, true, false),
      (true, false, true),
    ]) {
      row = (id) => _song(id, remote: remote, cloudGone: gone);
      sources = RemoteSources({
        'p': RemoteSourceEntry(
          name: 'P',
          live: live,
          account: null,
          locked: locked,
        ),
      });
      expect(await after(tester, match(const []), []), isA<NoPlayer>());
    }
    expect(store.savedTracks, isEmpty);
  });

  testWidgets('unsure: the Library first, then 5 versions of a source', (
    tester,
  ) async {
    row = (id) => _song(id, ms: 260000);
    search.hits = [4];
    answer('a', _page([for (var i = 0; i < 7; i++) _item('u$i', ms: 260000)]));
    final result = await after(tester, match(['a']), []);
    final versions = (result! as Unsure).versions;
    expect(versions, hasLength(6));
    expect(versions.first.item, isA<LibraryVersion>());
  });

  testWidgets('a source that changed under the write is not found', (
    tester,
  ) async {
    store.refuses = true;
    answer('a', _sure);
    final result = await after(tester, match(['a']), []);
    expect(
      (result! as NotFound).failed['a']!.kind,
      OnlineFailureKind.pluginChanged,
    );
  });

  test('the pick of the user is written as chosen, unless cancelled', () async {
    const card = OnlineCard(
      kind: OnlineCardKind.track,
      id: 'c',
      title: 'Hello',
    );
    await matcher.choose(_key, const SourceVersion('a', card));
    await matcher.choose(_key, LibraryVersion(_song(const TrackId(4))));
    expect(store.saved, ['a/c']);
    expect(store.savedTracks, [const TrackId(4)]);
    expect(store.chosenWrites, [true, true]);

    final cancel = RunCancel()..cancel();
    final id = await matcher.choose(
      _key,
      const SourceVersion('a', card),
      cancel: cancel,
    );
    expect(id, isNull);
    expect(store.saved, hasLength(1));
  });

  testWidgets('no playing source and no Library song', (tester) async {
    expect(await after(tester, match(const []), []), isA<NoPlayer>());
  });

  testWidgets('no lookup signs in or refreshes albums', (tester) async {
    answer('a', _sure);
    await after(tester, match(['a']), []);
    await after(tester, match(['a'], background: true), []);
    expect(runner.calls.map((c) => c.webSession), [false, false]);
    expect(refreshed, isEmpty);
    await tester.pump(backgroundGap);
  });

  testWidgets('a background 429 rests the source only for lookups', (
    tester,
  ) async {
    answer('a', _tooMany);
    final first = await after(tester, match(['a'], background: true), []);
    expect((first! as RateLimited).until, DateTime(2027, 1, 1, 0, 1));
    final second = match(['a'], background: true);
    expect(await after(tester, second, [backgroundGap]), isA<RateLimited>());
    expect(runner.calls.single.pausesOnRateLimit, isFalse);
    await after(tester, match(['a']), []);
    expect(runner.calls.last.pausesOnRateLimit, isTrue);
  });

  testWidgets('background lookups of one source are a second apart', (
    tester,
  ) async {
    answer('a', _nothing);
    await after(tester, match(['a'], background: true), []);
    final second = match(
      ['a'],
      background: true,
      key: (installId: 'view-only', itemId: '2'),
    );
    expect(await after(tester, second, []), isNull);
    expect(runner.calls, hasLength(1));
    expect(await after(tester, second, [backgroundGap]), isA<NotFound>());
    expect(runner.calls, hasLength(2));
    await tester.pump(backgroundGap);
  });

  testWidgets('a cancelled lookup writes nothing', (tester) async {
    answer('a', _sure, after: const Duration(seconds: 1));
    final cancel = RunCancel();
    final future = match(['a'], cancel: cancel);
    await after(tester, future, []);
    cancel.cancel();
    expect(
      await after(tester, future, [const Duration(seconds: 1)]),
      isA<MatchAbandoned>(),
    );
    expect(store.saved, isEmpty);
  });

  testWidgets('a new tap gives up the one before', (tester) async {
    answer('a', _sure, after: const Duration(seconds: 1));
    final first = match(['a']);
    await tester.pump();
    final second = match(['a'], key: (installId: 'view-only', itemId: '2'));
    expect(await after(tester, first, []), isA<MatchAbandoned>());
    expect(
      await after(tester, second, [const Duration(seconds: 1)]),
      isA<Matched>(),
    );
    expect(store.saved, ['a/s']);
  });

  testWidgets('the songs filter of the last page is asked next', (
    tester,
  ) async {
    final inputs = <Object?>[];
    runner.on('a', 'music.search', (request, _) {
      inputs.add((request.input! as Map)['filter']);
      return _page(
        [_item('s')],
        filters: [
          {'title': 'Songs', 'input': 'songs', 'kind': 'track'},
        ],
      );
    });
    await after(tester, match(['a']), []);
    await after(tester, match(['a']), []);
    expect(inputs, [null, 'songs']);
  });

  testWidgets('a song with no sure version is not asked twice', (tester) async {
    answer('a', _unsure);
    await after(tester, match(['a']), []);
    expect(await after(tester, match(['a']), []), isA<Unsure>());
    expect(runner.calls, hasLength(1));
    await after(tester, match(['a'], fresh: true), []);
    expect(runner.calls, hasLength(2));
  });

  test('the words of the user are what is searched', () async {
    search.hits = [4];
    answer('a', _unsure);
    await matcher.libraryVersions(_wanted, query: 'typed words');
    final found = await matcher.versionsFrom(
      'a',
      _wanted,
      query: 'typed words',
    );
    expect(search.queries, ['typed words']);
    expect((runner.calls.single.input! as Map)['query'], 'typed words');
    expect(found.versions, hasLength(1));
    expect(found.failure, isNull);
    // Asking one source writes nothing.
    expect(store.saved, isEmpty);
  });

  testWidgets('a guest only the artist list names: sure from a source whose '
      'whole answer has no other lineup, never from the Library', (
    tester,
  ) async {
    final duet = {
      ..._item('duet'),
      'artists': [
        {'title': 'Adele'},
        {'title': 'X'},
      ],
    };
    row = (id) => TrackInfo(
      id: id,
      title: 'Hello',
      artist: 'Adele, X',
      artists: const ['Adele', 'X'],
      durationMs: 200000,
      status: TrackAvailability.present,
      relPath: 'a.mp3',
    );
    search.hits = [4];
    answer('a', _page([duet]));
    final alone = await after(tester, match(['a']), []);
    expect(alone, isA<Matched>());
    expect(store.saved, ['a/duet']);
    expect(store.savedTracks, isEmpty);

    // The song without the guest, behind more results than are offered.
    answer(
      'a',
      _page([
        duet,
        for (var i = 0; i < 6; i++) {..._item('c$i'), 'artist': 'Cover $i'},
        _item('solo', ms: 260000),
      ]),
    );
    expect(await after(tester, match(['a']), []), isA<Unsure>());
    expect(store.saved, ['a/duet']);
  });

  test('a source asked alone says why it failed', () async {
    answer('a', _networkDown);
    final found = await matcher.versionsFrom('a', _wanted);
    expect(found.versions, isEmpty);
    expect(found.failure?.kind, OnlineFailureKind.network);
  });

  test('a source asked alone can be cancelled', () async {
    runner.blockUntilCancelled('a', 'music.search');
    final cancel = RunCancel();
    final found = matcher.versionsFrom('a', _wanted, cancel: cancel);
    await pumpEventQueue();
    cancel.cancel();
    await found;
    expect(runner.cancelled, hasLength(1));
  });
}
