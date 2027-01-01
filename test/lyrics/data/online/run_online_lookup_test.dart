import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/domain/scan/artist_split.dart';
import 'package:hilody/src/lyrics/data/online/lyrics_run_client.dart';
import 'package:hilody/src/lyrics/data/online/run_online_lookup.dart';
import 'package:hilody/src/lyrics/domain/lyrics_content_hash.dart';
import 'package:hilody/src/lyrics/domain/online/lookup_target.dart';
import 'package:hilody/src/lyrics/domain/online/lyrics_candidate.dart';
import 'package:hilody/src/lyrics/domain/online/online_cache_pick.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/lyrics/domain/online/online_text.dart';
import 'package:hilody/src/plugins/data/run/run_cancel.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import '../../support/fake_plugin_runner.dart';
import '../../support/online_lookup_rig.dart';

const _id = 'p1';

void main() {
  late FakePluginRunner runner;
  late LyricsRunClient client;
  setUp(() {
    runner = FakePluginRunner();
    client = LyricsRunClient(runner);
  });

  Future<SourceLookup> lookup({
    RejectedResults rejected = const RejectedResults(),
    RunCancel? cancel,
  }) => runOnlineLookup(
    client: client,
    installId: _id,
    target: songTarget(),
    rejected: rejected,
    cancel: cancel,
  );

  test('the user artist rules reach the match gate', () async {
    final target = LookupTarget(
      trackId: const TrackId(1),
      query: const LyricsQuery(
        title: 'Song',
        artist: 'A+B',
        duration: Duration(seconds: 200),
      ),
    );
    runner.answer(
      _id,
      'lyrics.search',
      searchAnswer([searchItem(artist: 'B', lyrics: inlineLyrics)]),
    );
    Future<SourceLookup> run(ArtistSplitRules? rules) => runOnlineLookup(
      client: client,
      installId: _id,
      target: target,
      rejected: const RejectedResults(),
      artistRules: rules,
    );
    expect(await run(null), isA<LookupMiss>());
    final plus = ArtistSplitRules(separators: const ['+'], keepWhole: const []);
    expect(await run(plus), isA<LookupFound>());
  });

  test('a good match with inline lyrics wins with no lyrics call', () async {
    runner.answer(
      _id,
      'lyrics.search',
      searchAnswer([searchItem(lyrics: inlineLyrics)]),
    );
    final found = await lookup() as LookupFound;
    expect(found.chosen.body!.syncedLrc, inlineLyrics);
    expect(runner.callsOf(_id, 'lyrics.get'), 0);
  });

  test('a match without lyrics is fetched; instrumental counts', () async {
    runner.answer(_id, 'lyrics.search', searchAnswer([searchItem(id: '9')]));
    runner.answer(_id, 'lyrics.get', lyricsAnswer(instrumental: true));
    final found = await lookup() as LookupFound;
    expect(found.chosen.remoteId, '9');
    expect(found.chosen.body!.instrumental, isTrue);
    expect(runner.calls.last.input, {'id': '9'});
  });

  test('at most three lyrics calls, then a miss', () async {
    runner.answer(
      _id,
      'lyrics.search',
      searchAnswer([for (var i = 1; i <= 5; i++) searchItem(id: '$i')]),
    );
    runner.answer(_id, 'lyrics.get', const RunOk('null'));
    expect(await lookup(), isA<LookupMiss>());
    expect(runner.callsOf(_id, 'lyrics.get'), 3);
  });

  test('a candidate whose duration is off is not a match', () async {
    runner.answer(
      _id,
      'lyrics.search',
      searchAnswer([searchItem(durationMs: 260000, lyrics: inlineLyrics)]),
    );
    expect(await lookup(), isA<LookupMiss>());
    expect(runner.callsOf(_id, 'lyrics.get'), 0);
  });

  test('a rejected id or text never wins, the next candidate does', () async {
    runner.answer(
      _id,
      'lyrics.search',
      searchAnswer([
        searchItem(id: '1', lyrics: inlineLyrics),
        searchItem(id: '2', durationMs: 201000, lyrics: '[00:02.00] other'),
      ]),
    );
    final byId = await lookup(
      rejected: const RejectedResults(refs: {(providerId: _id, remoteId: '1')}),
    ) as LookupFound;
    expect(byId.chosen.remoteId, '2');
    final hash = lyricsContentHash(
      parseOnlineText(synced: inlineLyrics)!.lines,
    );
    final byText =
        await lookup(rejected: RejectedResults(hashes: {hash})) as LookupFound;
    expect(byText.chosen.remoteId, '2');
  });

  test('fetched text that was refused is skipped', () async {
    runner.answer(_id, 'lyrics.search', searchAnswer([searchItem(id: '1')]));
    runner.answer(_id, 'lyrics.get', lyricsAnswer(synced: inlineLyrics));
    final hash = lyricsContentHash(
      parseOnlineText(synced: inlineLyrics)!.lines,
    );
    expect(
      await lookup(rejected: RejectedResults(hashes: {hash})),
      isA<LookupMiss>(),
    );
  });

  test('failures are returned, never turned into a miss', () async {
    runner.answer(_id, 'lyrics.search', const RunFailed(RunFailReason.timeout));
    expect(await lookup(), isA<LookupSourceFailed>());
    runner.answer(
      _id,
      'lyrics.search',
      const RunOk(
        '[]',
        fetchFailure: FetchFailureInfo(kind: FetchFailureKind.network),
      ),
    );
    expect(await lookup(), isA<LookupSourceFailed>());
    runner.answer(_id, 'lyrics.search', searchAnswer([searchItem()]));
    runner.answer(
      _id,
      'lyrics.get',
      const RunScriptError(RunErrorKind.server, 'x'),
    );
    expect(await lookup(), isA<LookupSourceFailed>());
  });

  test('an honest empty answer is a miss', () async {
    runner.answer(_id, 'lyrics.search', searchAnswer([]));
    expect(await lookup(), isA<LookupMiss>());
  });

  test('skips and a cancel pass through', () async {
    runner.answer(_id, 'lyrics.search', const RunBusy());
    expect((await lookup() as LookupSourceSkipped).reason, isNotNull);
    runner.blockUntilCancelled(_id, 'lyrics.search');
    final cancel = RunCancel();
    final pending = lookup(cancel: cancel);
    await pumpEventQueue();
    cancel.cancel();
    expect(await pending, isA<LookupAbandoned>());
  });

  test('the search sends only the tags of the song', () async {
    runner.answer(_id, 'lyrics.search', searchAnswer([]));
    await lookup();
    expect((runner.calls.single.input! as Map).keys, {
      'title',
      'artist',
      'artists',
      'album',
      'durationMs',
    });
    expect((runner.calls.single.input! as Map)['album'], isNull);
  });

  test(
    'a video-style title is searched cleaned and ranks as a good match',
    () async {
      runner.answer(
        _id,
        'lyrics.search',
        searchAnswer([searchItem(title: 'Song', lyrics: inlineLyrics)]),
      );
      final target = LookupTarget(
        trackId: const TrackId(1),
        query: const LyricsQuery(
          title: 'Artist - Song (Official Video)',
          artist: 'Artist',
          duration: Duration(milliseconds: 200000),
        ),
        artists: const ['Artist'],
      );
      final found = await runOnlineLookup(
        client: client,
        installId: _id,
        target: target,
        rejected: const RejectedResults(),
      ) as LookupFound;
      expect(found.chosen.title, 'Song');
      expect((runner.calls.first.input! as Map)['title'], 'Song');
    },
  );

  group('video title fallback', () {
    LookupTarget video({
      String title =
          'Jah Cure ft. Phyllisia Ross - Risk It All | Official Audio',
      String artist = 'VP Records',
    }) => LookupTarget(
      trackId: const TrackId(1),
      query: LyricsQuery(
        title: title,
        artist: artist,
        duration: const Duration(milliseconds: 200000),
      ),
      artists: [artist],
      videoTitle: true,
    );

    Future<SourceLookup> run(LookupTarget t) => runOnlineLookup(
      client: client,
      installId: _id,
      target: t,
      rejected: const RejectedResults(),
    );

    test('a miss runs one more search with the split query', () async {
      runner.answerInOrder(_id, 'lyrics.search', [
        searchAnswer([]),
        searchAnswer([
          searchItem(
            title: 'Risk It All',
            artist: 'Jah Cure',
            lyrics: inlineLyrics,
          ),
        ]),
      ]);
      final found = await run(video()) as LookupFound;
      expect(found.chosen.title, 'Risk It All');
      final inputs = [for (final c in runner.calls) c.input! as Map];
      expect(inputs.map((m) => m['title']), [
        'Jah Cure ft. Phyllisia Ross - Risk It All',
        'Risk It All',
      ]);
      expect(inputs.last['artist'], 'Jah Cure');
    });

    test('a hit on the normal query never runs the fallback', () async {
      runner.answer(
        _id,
        'lyrics.search',
        searchAnswer([
          searchItem(
            title: 'Jah Cure ft. Phyllisia Ross - Risk It All',
            artist: 'VP Records',
            lyrics: inlineLyrics,
          ),
        ]),
      );
      expect(await run(video()), isA<LookupFound>());
      expect(runner.callsOf(_id, 'lyrics.search'), 1);
    });

    test('a failure is returned, the fallback does not run', () async {
      runner.answer(
        _id,
        'lyrics.search',
        const RunFailed(RunFailReason.timeout),
      );
      expect(await run(video()), isA<LookupSourceFailed>());
      expect(runner.callsOf(_id, 'lyrics.search'), 1);
    });

    test('a title that does not split has no second search', () async {
      runner.answer(_id, 'lyrics.search', searchAnswer([]));
      expect(
        await run(
          video(
            title: 'Ed Sheeran - Shape of You - Acoustic',
            artist: 'Ed Sheeran',
          ),
        ),
        isA<LookupMiss>(),
      );
      expect(runner.callsOf(_id, 'lyrics.search'), 1);
    });

    test('a local track never runs the fallback', () async {
      runner.answer(_id, 'lyrics.search', searchAnswer([]));
      final local = LookupTarget(
        trackId: const TrackId(1),
        query: const LyricsQuery(
          title: 'Jah Cure - Risk It All',
          artist: 'VP Records',
        ),
        artists: const ['VP Records'],
      );
      expect(await run(local), isA<LookupMiss>());
      expect(runner.callsOf(_id, 'lyrics.search'), 1);
    });
  });

  test('accept picks a later candidate and spends no lyrics call on one it '
      'refuses before the fetch', () async {
    runner.answer(
      _id,
      'lyrics.search',
      searchAnswer([
        searchItem(id: '1', durationMs: 201500),
        searchItem(id: '2', durationMs: 200000),
        searchItem(id: '3', durationMs: 200000),
      ]),
    );
    runner.on(
      _id,
      'lyrics.get',
      (request, _) => lyricsAnswer(
        synced: (request.input! as Map)['id'] == '2'
            ? '[00:01.00] no'
            : '[00:01.00] yes',
      ),
    );
    final asked = <String>[];
    final found = await runOnlineLookup(
      client: client,
      installId: _id,
      target: songTarget(),
      rejected: const RejectedResults(),
      accept: (c) {
        asked.add('${c.remoteId}:${c.hasBody}');
        if (c.duration != const Duration(seconds: 200)) return false;
        return !c.hasBody || c.body!.syncedLrc!.endsWith('yes');
      },
    );
    expect((found as LookupFound).chosen.remoteId, '3');
    expect(runner.calls.map((c) => c.input).skip(1), [
      {'id': '2'},
      {'id': '3'},
    ]);
    expect(asked, ['2:false', '2:true', '3:false', '3:true']);
  });

  test(
    'a partial search stays partial when the fallback search is clean',
    () async {
      runner.answerInOrder(_id, 'lyrics.search', [
        RunOk(
          searchAnswer([searchItem(title: 'Nothing')]).outputJson,
          fetchFailure: const FetchFailureInfo(kind: FetchFailureKind.network),
        ),
        searchAnswer([]),
      ]);
      final target = LookupTarget(
        trackId: const TrackId(1),
        query: const LyricsQuery(
          title: 'Other - Song',
          artist: 'Channel',
          duration: Duration(seconds: 200),
        ),
        videoTitle: true,
      );
      Future<SourceLookup> run() => runOnlineLookup(
        client: client,
        installId: _id,
        target: target,
        rejected: const RejectedResults(),
      );
      expect(((await run()) as LookupMiss).partial, isTrue);
      expect(runner.callsOf(_id, 'lyrics.search'), 2);
      expect(((await run()) as LookupMiss).partial, isFalse);
    },
  );

  test('a partial lyrics call makes the miss partial', () async {
    runner.answer(_id, 'lyrics.search', searchAnswer([searchItem()]));
    runner.answer(
      _id,
      'lyrics.get',
      RunOk(
        lyricsAnswer(synced: inlineLyrics).outputJson,
        fetchFailure: const FetchFailureInfo(kind: FetchFailureKind.network),
      ),
    );
    final miss = await runOnlineLookup(
      client: client,
      installId: _id,
      target: songTarget(),
      rejected: const RejectedResults(),
      accept: (c) => !c.hasBody,
    );
    expect((miss as LookupMiss).partial, isTrue);
  });
}
