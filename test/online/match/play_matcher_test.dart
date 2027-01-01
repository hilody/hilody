import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/domain/search/track_hit.dart';
import 'package:hilody/src/library/domain/search/track_search.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/online/data/match/play_match_store.dart';
import 'package:hilody/src/online/data/match/play_matcher.dart';
import 'package:hilody/src/online/data/run/streaming_run_client.dart';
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
    saved.add('$installId/${card.id}');
    return const TrackId(7);
  }

  @override
  Future<void> saveTrack(
    PlayKey key,
    TrackId track, {
    bool chosen = false,
    bool Function()? cancelled,
  }) async => savedTracks.add(track);
}

class _Search implements TrackSearch {
  var hits = <int>[];

  @override
  Future<({List<TrackHit> rows, int total})> searchTracks(
    String query, {
    int offset = 0,
    int limit = trackSearchMaxLimit,
  }) async => (
    rows: [for (final id in hits) TrackHit(id: TrackId(id), title: 'Hello')],
    total: hits.length,
  );
}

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

  setUp(() {
    runner = FakePluginRunner();
    store = _Store();
    search = _Search();
    refreshed = [];
    matcher = PlayMatcher(
      store: store,
      search: search,
      loadRows: (ids) async => [
        for (final id in ids)
          TrackInfo(
            id: id,
            title: 'Hello',
            artist: 'Adele',
            durationMs: 200000,
            status: TrackAvailability.present,
            relPath: 'a.mp3',
          ),
      ],
      remoteSources: () => RemoteSources.unknown,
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
    RunCancel? cancel,
    PlayKey key = _key,
  }) => matcher.match(
    key,
    _wanted,
    sources: sources,
    background: background,
    fresh: fresh,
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

  testWidgets('a script that only says "network" is not offline', (
    tester,
  ) async {
    answer('a', const RunScriptError(RunErrorKind.network, 'down'));
    final result = await after(tester, match(['a']), []);
    expect((result! as NotFound).failed['a']!.kind, OnlineFailureKind.server);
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

  testWidgets('one source fails, another is sure', (tester) async {
    answer('a', _networkDown);
    answer('b', _sure);
    final result = await after(tester, match(['a', 'b']), []);
    expect((result! as Matched).failed.keys, ['a']);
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
}
