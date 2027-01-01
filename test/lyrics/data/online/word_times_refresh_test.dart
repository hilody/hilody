import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/library/domain/scan/artist_split.dart';
import 'package:hilody/src/lyrics/data/online/lyrics_run_client.dart';
import 'package:hilody/src/lyrics/data/online/online_backoff.dart';
import 'package:hilody/src/lyrics/data/online/online_cache_store.dart';
import 'package:hilody/src/lyrics/data/online/word_times_refresh.dart';
import 'package:hilody/src/lyrics/domain/lyrics_content_hash.dart';
import 'package:hilody/src/lyrics/domain/online/online_cache_pick.dart';
import 'package:hilody/src/lyrics/domain/online/online_text.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import '../../../database/support/test_db.dart';
import '../../support/fake_plugin_runner.dart';
import '../../support/online_lookup_rig.dart';

const _line = '[00:01.00]hello world';
const _worded = '[00:01.00]<00:01.00>hello <00:02.00>world<00:03.00>';

void main() {
  late AppDatabase db;
  late OnlineCacheStore cache;
  late OnlineBackoff backoff;
  late FakePluginRunner runner;
  late WordTimesRefresh refresh;
  late List<ManualTimer> timers;
  late void Function(int?) loadEntry;
  var entry = 1;
  var offline = false;
  final clock = DateTime.utc(2026, 11, 23, 12);
  final key = songTarget().cacheKey;

  Future<R> inline<R>(FutureOr<R> Function() f) async => await f();

  setUp(() {
    db = openTestDb();
    cache = OnlineCacheStore(db);
    backoff = OnlineBackoff(now: () => clock, random: () => 0);
    runner = FakePluginRunner();
    timers = [];
    entry = 1;
    offline = false;
    refresh = WordTimesRefresh(
      client: () => LyricsRunClient(runner, run: inline),
      cache: cache,
      backoff: backoff,
      plugins: () => ['a', 'b'],
      offline: () => offline,
      artistRules: () =>
          ArtistSplitRules(separators: const [';'], keepWhole: const []),
      timer: (after, run) {
        final t = ManualTimer(after, run);
        timers.add(t);
        return t;
      },
      now: () => clock,
      parse: inline,
      entryOf: () => entry,
      listenEntry: (onChange) {
        loadEntry = (id) {
          entry = id!;
          onChange(id);
        };
        return () {};
      },
    );
    runner.answer(
      'a',
      'lyrics.search',
      searchAnswer([searchItem(lyrics: _worded)]),
    );
    runner.answer('b', 'lyrics.search', searchAnswer([]));
  });
  tearDown(() async {
    refresh.dispose();
    await db.close();
  });

  Future<void> settle() async {
    for (var i = 0; i < 4; i++) {
      await pumpEventQueue();
    }
  }

  void want({bool needReading = false}) => refresh.want(
    songTarget(),
    fetchedAt: clock.subtract(const Duration(days: 1)),
    needReading: needReading,
    rejected: const RejectedResults(),
  );

  Future<void> pass({bool needReading = false}) async {
    want(needReading: needReading);
    timers.last.fire();
    await settle();
  }

  Future<Set<String>> saved() async => {
    for (final r in await cache.readFresh(
      key,
      now: clock.millisecondsSinceEpoch,
    ))
      if (r.status == 'found') r.providerId,
  };

  test(
    'the first plugin with word times ends the pass, with no mark',
    () async {
      want();
      expect(timers.single.after, const Duration(seconds: 10));
      timers.single.fire();
      await settle();
      expect(await saved(), {'a'});
      expect(runner.callsOf('b'), 0);
      expect(await cache.wordMarks(key), isEmpty);
      // A translation made for the line-timed text still matches this one.
      expect(
        lyricsContentHash(parseOnlineText(synced: _worded)!.lines),
        lyricsContentHash(parseOnlineText(synced: _line)!.lines),
      );
    },
  );

  test('a result more than a second off is not fetched and marks', () async {
    runner.answer(
      'a',
      'lyrics.search',
      searchAnswer([searchItem(durationMs: 201500)]),
    );
    runner.answer(
      'b',
      'lyrics.search',
      searchAnswer([searchItem(lyrics: _worded)]),
    );
    await pass();
    expect(runner.callsOf('a', 'lyrics.get'), 0);
    expect(await cache.wordMarks(key), {'a'});
    expect(await saved(), {'b'});
  });

  test('dropping a plugin\'s rows drops its mark, not another one', () async {
    await cache.markWordsAsked(key, 'a', now: 1);
    await cache.markWordsAsked(key, 'b', now: 1);
    await cache.deleteByProvider('a');
    expect(await cache.wordMarks(key), {'b'});
  });

  test('a match with line times only marks the plugin', () async {
    runner.answer(
      'a',
      'lyrics.search',
      searchAnswer([searchItem(lyrics: _line)]),
    );
    await pass();
    expect(await cache.wordMarks(key), {'a', 'b'});
    expect(await saved(), isEmpty);
  });

  final unanswered = <String, RunOutcome>{
    'failure': const RunFailed(RunFailReason.timeout),
    'busy run': const RunBusy(),
    'rate limit': const RunOk('[]', rateLimitSeen: Duration(seconds: 90)),
    'partial miss': RunOk(
      searchAnswer([searchItem(lyrics: _line)]).outputJson,
      fetchFailure: const FetchFailureInfo(kind: FetchFailureKind.network),
    ),
  };
  for (final MapEntry(key: name, value: outcome) in unanswered.entries) {
    test('a $name leaves no mark and no backoff; asked again at the next '
        'entry only', () async {
      runner.answer('a', 'lyrics.search', outcome);
      await pass();
      expect(await cache.wordMarks(key), {'b'});
      expect(backoff.of('a'), isNull);
      want();
      expect(timers, hasLength(1));
      loadEntry(2);
      await pass();
      expect(runner.callsOf('a', 'lyrics.search'), 2);
    });
  }

  test('a failure with no network ends the pass', () async {
    runner.on('a', 'lyrics.search', (_, _) {
      offline = true;
      return const RunFailed(RunFailReason.timeout);
    });
    await pass();
    expect(runner.callsOf('b'), 0);
  });

  test('with no network at the start nobody is asked', () async {
    offline = true;
    await pass();
    expect(runner.calls, isEmpty);
  });

  test('another entry before the delay: nothing is asked', () async {
    want();
    loadEntry(2);
    timers.single.fire();
    await settle();
    expect(runner.calls, isEmpty);
  });

  /// Starts a pass whose first run answers when the returned call is made.
  Future<void Function()> running() async {
    final answer = Completer<RunOutcome>();
    runner.ignoresCancel = true;
    runner.on('a', 'lyrics.search', (_, _) => answer.future);
    await pass();
    return () => answer.complete(searchAnswer([searchItem(lyrics: _worded)]));
  }

  test(
    'another entry while a plugin runs: the late answer is dropped',
    () async {
      final answer = await running();
      loadEntry(2);
      answer();
      await settle();
      expect(await saved(), isEmpty);
      expect(await cache.wordMarks(key), isEmpty);
      expect(runner.callsOf('b'), 0);
    },
  );

  test('disposed while a plugin runs: nothing written', () async {
    final answer = await running();
    refresh.dispose();
    answer();
    await settle();
    expect(await saved(), isEmpty);
    expect(await cache.wordMarks(key), isEmpty);
  });

  test('lyrics with a plugin reading only give way to one with it', () async {
    runner.answer(
      'b',
      'lyrics.search',
      searchAnswer([
        {
          ...searchItem(lyrics: _worded),
          'romanized': {'language': 'ja-Latn', 'data': '[00:01.00]konnichiwa'},
        },
      ]),
    );
    await pass(needReading: true);
    expect(await cache.wordMarks(key), {'a'});
    expect(await saved(), {'b'});
  });

  test('held while the lyrics are viewed; the last close writes', () async {
    final release = refresh.viewed(const TrackId(1));
    await pass();
    expect(await saved(), isEmpty);
    release();
    await settle();
    expect(await saved(), {'a'});
  });

  test('held while the lyrics are viewed; a new entry writes', () async {
    refresh.viewed(const TrackId(1));
    await pass();
    loadEntry(2);
    await settle();
    expect(await saved(), {'a'});
  });

  test('views released by a disposal write nothing', () async {
    final release = refresh.viewed(const TrackId(1));
    await pass();
    release();
    refresh.dispose();
    await settle();
    expect(await saved(), isEmpty);
  });
}
