import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/domain/search/track_hit.dart';
import 'package:hilody/src/library/domain/search/track_search.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/data/match/play_matcher.dart';
import 'package:hilody/src/online/data/run/streaming_run_client.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/domain/match/play_candidate.dart';
import 'package:hilody/src/online/domain/match/play_result.dart';
import 'package:hilody/src/online/state/match/list_feeder.dart';
import 'package:hilody/src/online/state/match/match_all.dart';
import 'package:hilody/src/online/state/match/match_states.dart';
import 'package:hilody/src/online/state/source/playing_sources_provider.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';
import 'package:hilody/src/plugins/state/remote_sources_provider.dart';

import '../../lyrics/support/fake_plugin_runner.dart';
import 'match_fakes.dart';
import 'song_matcher.dart';
import 'view_only_env.dart';

class _NoHits implements TrackSearch {
  @override
  Future<({List<TrackHit> rows, int total})> searchTracks(
    String query, {
    int offset = 0,
    int limit = trackSearchMaxLimit,
  }) async => (rows: <TrackHit>[], total: 0);
}

List<MatchSong> _songs(int count) => [
  for (var i = 0; i < count; i++)
    (key: (installId: 'view', itemId: '$i'), wanted: wantedSong),
];

List<TrackId> _tracks(Iterable<int> songs) => [
  for (final i in songs) SongMatcher.trackOf('$i'),
];

/// Nothing found while `yt` rests until [until].
PlayMatchResult _resting(DateTime until) => NotFound(
  failed: {'yt': OnlineFailure(OnlineFailureKind.rateLimited, until: until)},
);

void main() {
  late SongMatcher matcher;
  late ProviderContainer container;

  setUp(() {
    matcher = SongMatcher();
    container = ProviderContainer(
      overrides: [
        playMatcherProvider.overrideWithValue(matcher),
        playingSourcesProvider.overrideWithValue(AsyncData([playingRow('yt')])),
        remoteSourcesProvider.overrideWithValue(RemoteSources.unknown),
      ],
    );
    addTearDown(container.dispose);
  });

  test('songs with no version are left out, the rest keep their order; each '
      'is a background lookup', () async {
    matcher.answer = (id) => switch (id) {
      '3' => Unsure([version('yt', 'Hello', ms: 260000)]),
      '7' || '49' => const NotFound(),
      _ => Matched(SongMatcher.trackOf(id)),
    };
    final match = MatchAll(container, _songs(50));
    await match.start();

    final done = match.state.value as MatchAllDone;
    expect(
      done.ids,
      _tracks([
        for (var i = 0; i < 50; i++)
          if (i != 3 && i != 7 && i != 49) i,
      ]),
    );
    expect(done.skipped, 3);
    expect(match.capped, isFalse);
    // Background: a 429 here never pauses the source of the song playing.
    expect(matcher.songs.every((s) => s.background && s.keep), isTrue);
  });

  test('two songs with one version give one entry each', () async {
    matcher.answer = (_) => const Matched(TrackId(5));
    final match = MatchAll(container, _songs(2));
    await match.start();
    expect((match.state.value as MatchAllDone).ids, [
      const TrackId(5),
      const TrackId(5),
    ]);
  });

  test('only the first 200 songs are looked up', () async {
    final match = MatchAll(container, _songs(300));
    await match.start();
    expect(matcher.songs, hasLength(200));
    expect(match.capped, isTrue);
    expect((match.state.value as MatchAllDone).ids, hasLength(200));
  });

  test('cancel stops the lookup in flight and asks nothing more', () async {
    matcher.hold = (id) => id == '18';
    final match = MatchAll(container, _songs(50));
    final run = match.start();
    await pumpEventQueue();
    expect(matcher.songs, hasLength(19));

    match.cancel();
    expect(matcher.lookups.single.cancelled, isTrue);
    matcher.lookups.single.answer(const Matched(TrackId(1)));
    await run;

    expect(matcher.songs, hasLength(19));
    expect(match.state.value, isA<MatchAllRunning>());
  });

  /// Nothing found and `yt` did not answer.
  const unanswered = NotFound(
    failed: {'yt': OnlineFailure(OnlineFailureKind.timeout)},
  );

  test('a song no source answered for, or whose lookup threw, is not one '
      'without a version', () async {
    matcher.answer = (id) => switch (id) {
      '1' => unanswered,
      '2' => throw StateError('write failed'),
      '3' => const NotFound(),
      _ => Matched(SongMatcher.trackOf(id)),
    };
    final match = MatchAll(container, _songs(5));
    await match.start();

    final done = match.state.value as MatchAllDone;
    expect((done.skipped, done.unreached), (1, 2));
    expect(done.ids, _tracks([0, 4]));
  });

  test('5 songs in a row nobody answered for stop the run; starting again '
      'goes on from the first of them', () async {
    var broken = true;
    matcher.answer = (id) => broken && int.parse(id) >= 2
        ? unanswered
        : Matched(SongMatcher.trackOf(id));
    final match = MatchAll(container, _songs(9));
    await match.start();

    final failed = match.state.value as MatchAllFailed;
    expect((failed.done, failed.reason), (2, MatchAllStop.broken));
    expect(matcher.ids, ['0', '1', '2', '3', '4', '5', '6']);

    broken = false;
    matcher.songs.clear();
    await match.start();
    expect(matcher.ids, ['2', '3', '4', '5', '6', '7', '8']);
    final done = match.state.value as MatchAllDone;
    expect((done.ids.length, done.unreached), (9, 0));
  });

  test(
    'songs not searched right before the network went are asked for again',
    () async {
      var down = true;
      matcher.answer = (id) => switch (id) {
        '1' || '2' when down => unanswered,
        '3' when down => const Offline(),
        _ => Matched(SongMatcher.trackOf(id)),
      };
      final match = MatchAll(container, _songs(4));
      await match.start();
      final failed = match.state.value as MatchAllFailed;
      expect((failed.done, failed.reason), (1, MatchAllStop.offline));

      down = false;
      await match.start();
      final done = match.state.value as MatchAllDone;
      expect(done.ids, _tracks([0, 1, 2, 3]));
      expect(done.unreached, 0);
    },
  );

  test('a version found starts the count of failures over', () async {
    matcher.answer = (id) => const {'1', '2', '3', '4', '6'}.contains(id)
        ? unanswered
        : Matched(SongMatcher.trackOf(id));
    final match = MatchAll(container, _songs(8));
    await match.start();
    final done = match.state.value as MatchAllDone;
    expect(done.ids, _tracks([0, 5, 7]));
    expect(done.unreached, 5);
  });

  test('one source down among two never stops the run', () async {
    final two = ProviderContainer(
      overrides: [
        playMatcherProvider.overrideWithValue(matcher),
        playingSourcesProvider.overrideWithValue(
          AsyncData([playingRow('yt'), playingRow('sc')]),
        ),
        remoteSourcesProvider.overrideWithValue(RemoteSources.unknown),
      ],
    );
    addTearDown(two.dispose);
    matcher.answer = (_) => unanswered;
    final match = MatchAll(two, _songs(8));
    await match.start();
    expect((match.state.value as MatchAllDone).unreached, 8);
  });

  test('a source list that cannot be read stops the run as that', () async {
    final unread = ProviderContainer(
      overrides: [
        playMatcherProvider.overrideWithValue(matcher),
        playingSourcesProvider.overrideWithValue(
          AsyncError(StateError('no rows'), StackTrace.empty),
        ),
        remoteSourcesProvider.overrideWithValue(RemoteSources.unknown),
      ],
    );
    addTearDown(unread.dispose);
    final match = MatchAll(unread, _songs(2));
    await match.start();
    expect((match.state.value as MatchAllFailed).reason, MatchAllStop.unread);
    expect(matcher.songs, isEmpty);
  });

  for (final (name, failure, reason) in [
    ('no network', const Offline(), MatchAllStop.offline),
    ('every source resting', RateLimited(DateTime(2100)), MatchAllStop.limited),
  ]) {
    test(
      '$name stops the run; starting again goes on from that song',
      () async {
        var broken = true;
        matcher.answer = (id) =>
            broken && id == '2' ? failure : Matched(SongMatcher.trackOf(id));
        final match = MatchAll(container, _songs(4));
        await match.start();

        final failed = match.state.value as MatchAllFailed;
        expect((failed.done, failed.reason), (2, reason));
        expect(matcher.ids, ['0', '1', '2']);

        broken = false;
        await match.start();
        expect(matcher.ids, ['0', '1', '2', '2', '3']);
        expect((match.state.value as MatchAllDone).ids, _tracks([0, 1, 2, 3]));
      },
    );
  }

  testWidgets('a short rest is sat out once, and the song asked again', (
    tester,
  ) async {
    var rested = false;
    matcher.answer = (id) {
      if (id != '0' || rested) return Matched(SongMatcher.trackOf(id));
      rested = true;
      return _resting(DateTime.now().add(const Duration(seconds: 60)));
    };
    final match = MatchAll(container, _songs(2));
    unawaited(match.start());
    await tester.pump();
    expect(matcher.ids, ['0']);
    await tester.pump(const Duration(seconds: 61));

    expect(matcher.ids, ['0', '0', '1']);
    expect((match.state.value as MatchAllDone).skipped, 0);
  });

  testWidgets('a rest that does not help is never waited for again', (
    tester,
  ) async {
    matcher.answer = (_) =>
        _resting(DateTime.now().add(const Duration(seconds: 60)));
    final match = MatchAll(container, _songs(3));
    unawaited(match.start());
    await tester.pump();
    await tester.pump(const Duration(seconds: 61));

    expect(matcher.ids, ['0', '0', '1', '2']);
    expect((match.state.value as MatchAllDone).unreached, 3);
  });

  testWidgets('a source gone for the day is not waited for', (tester) async {
    matcher.answer = (_) =>
        _resting(DateTime.now().add(const Duration(days: 1)));
    final match = MatchAll(container, _songs(2));
    unawaited(match.start());
    await tester.pump(const Duration(seconds: 1));
    expect(matcher.ids, ['0', '1']);
    expect((match.state.value as MatchAllDone).unreached, 2);
  });

  testWidgets('cancel ends a wait at once', (tester) async {
    matcher.answer = (_) =>
        _resting(DateTime.now().add(const Duration(seconds: 60)));
    final match = MatchAll(container, _songs(2));
    var ended = false;
    unawaited(match.start().then((_) => ended = true));
    await tester.pump();
    match.cancel();
    await tester.pump();
    expect(ended, isTrue);
    expect(matcher.ids, ['0']);
  });

  test('a run started again after a cancel asks the sources only for the '
      'songs not matched yet', () async {
    final env = await ViewOnlyEnv.open();
    addTearDown(env.db.close);
    final queries = <String>[];
    final runner = FakePluginRunner()
      ..on(env.yt, 'music.search', (request, _) {
        final query = '${(request.input! as Map)['query']}';
        queries.add(query);
        final n = RegExp('[0-9]+').firstMatch(query)![0]!;
        return RunOk(
          jsonEncode({
            'items': [
              {
                'id': 'v$n',
                'title': 'Song $n',
                'artist': 'Adele',
                'durationMs': 200000,
              },
            ],
            'filters': <Object>[],
          }),
        );
      });
    final real = ProviderContainer(
      overrides: [
        ...env.overridesWith(
          PlayMatcher(
            store: env.store,
            search: _NoHits(),
            loadRows: (_) async => const [],
            remoteSources: () => RemoteSources.unknown,
            client: StreamingRunClient(runner, refreshAlbums: (_, _) async {}),
          ),
        ),
      ],
    );
    addTearDown(real.dispose);
    final songs = <MatchSong>[
      for (var i = 0; i < 4; i++)
        (
          key: env.key('$i'),
          wanted: WantedSong(
            title: 'Song $i',
            artist: 'Adele',
            durationMs: 200000,
          ),
        ),
    ];

    final first = MatchAll(real, songs);
    first.state.addListener(() {
      if (first.state.value.done == 2) first.cancel();
    });
    await first.start();
    expect(queries, hasLength(2));
    expect(env.commands.calls, isEmpty);

    final again = MatchAll(real, songs);
    await again.start();
    expect(queries, hasLength(4));
    expect((again.state.value as MatchAllDone).ids, hasLength(4));
  });
}
