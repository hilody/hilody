
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/lyrics/data/lyrics_choice_store.dart';
import 'package:kanaru/src/lyrics/data/online/online_cache_store.dart';
import 'package:kanaru/src/lyrics/data/online/pin_store.dart';
import 'package:kanaru/src/lyrics/data/online/playing_source_fetch.dart';
import 'package:kanaru/src/lyrics/domain/online/playing_run.dart';
import 'package:kanaru/src/lyrics/domain/online/playing_source_info.dart';
import 'package:kanaru/src/lyrics/domain/online/playing_source_row.dart';
import 'package:kanaru/src/lyrics/domain/online/source_item.dart';
import 'package:kanaru/src/lyrics/state/lyrics_settings.dart';
import 'package:kanaru/src/lyrics/state/online/lyrics_sources_provider.dart';
import 'package:kanaru/src/lyrics/state/online/online_lookup_providers.dart';
import 'package:kanaru/src/lyrics/state/online/playing_source_fetch_provider.dart';
import 'package:kanaru/src/lyrics/state/online/playing_source_info_provider.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/plugins/domain/run/run_outcome.dart';

import '../support/fake_plugin_runner.dart';
import '../support/lyrics_harness.dart';

const _text = '[00:01.00] from the source';

void main() {
  late LyricsHarness h;
  late String lrclib;
  late String src;
  late TrackId track;
  late SourceItem item;
  late PinStore pins;
  late OnlineCacheStore cache;

  setUp(() async {
    h = LyricsHarness();
    lrclib = await h.installLyrics('lrclib');
    src = await h.installStreamingSource('Tube');
    track = await h.addRemoteSong(src, 'vid1');
    item = SourceItem(installId: src, account: null, itemId: 'vid1');
    pins = PinStore(h.db);
    cache = OnlineCacheStore(h.db);
    h.runner.answer(lrclib, 'search', searchAnswer([]));
    // No automatic lookup: a tap is the only run, and it ignores the setting.
    await h.container.read(lyricsAutoSearchProvider.notifier).set(false);
  });
  tearDown(() => h.dispose());

  Future<PlayingFetchResult> tap([TrackId? id]) =>
      h.container.read(playingSourceFetchProvider).fetch(id ?? track);

  /// Keeps the row alive, as the modal does, until the source is known.
  Future<ProviderSubscription<PlayingSourceInfo?>> open([TrackId? id]) async {
    final sub = h.container.listen(
      playingSourceInfoProvider(id ?? track),
      (_, _) {},
    );
    await h.until(() => sub.read() != null);
    return sub;
  }

  Future<String?> pinOf() async => (await pins.read(track))?.providerId;

  Future<List<Object>> rows() async => [
    ...await cache.readFresh(
      item.cacheKey,
      now: h.clock.millisecondsSinceEpoch,
    ),
  ];

  PlayingRun? run() => h.container.read(playingRunsProvider)[item.cacheKey];

  test('never asked: the lyrics are cached, kept and shown', () async {
    final info = await open();
    h.sourceLyrics.answerLyrics(src, _text);
    expect(await tap(), PlayingFetchResult.used);
    expect(await pinOf(), src);
    expect(await rows(), hasLength(1));
    await h.until(() => info.read()!.selected);
    expect(info.read()!.state, PlayingRowState.found);
    expect(run(), isNull);
  });

  test('the row off: the result is used all the same', () async {
    final info = await open();
    await h.container
        .read(lyricsSourceActionsProvider)
        .setEnabled(playingSourceId, false);
    await h.until(() => info.read()?.state == PlayingRowState.off);
    h.sourceLyrics.answerLyrics(src, _text);
    expect(await tap(), PlayingFetchResult.used);
    expect(await pinOf(), src);
  });

  test('lyrics off for the track: used and the choice dropped', () async {
    await open();
    await setLyricsOff(h.db, track, now: 1);
    h.sourceLyrics.answerLyrics(src, _text);
    expect(await tap(), PlayingFetchResult.used);
    expect(await pinOf(), src);
    expect(
      await h.db.customSelect('SELECT * FROM track_lyrics_choices').get(),
      isEmpty,
    );
  });

  test('after a failure the tap is a retry: cached only, the choice and the '
      'copy of another source stay', () async {
    await open();
    h.sourceLyrics.answer(src, const RunFailed(RunFailReason.timeout));
    expect(await tap(), PlayingFetchResult.failed);
    expect(run(), const PlayingRun(failure: PlayingRunFailure.network));
    expect(await rows(), isEmpty);
    await pins.put(
      track,
      providerId: lrclib,
      providerName: 'lrclib',
      remoteId: 'x',
      syncedText: '[00:01.00] other',
      now: 1,
    );
    await setLyricsOff(h.db, track, now: 2);
    h.sourceLyrics.answerLyrics(src, _text);
    expect(await tap(), PlayingFetchResult.cached);
    expect(await rows(), hasLength(1));
    expect(await pinOf(), lrclib);
    expect(
      await h.db.customSelect('SELECT * FROM track_lyrics_choices').get(),
      hasLength(1),
    );
    expect(run(), isNull);
  });

  test('a double tap runs once', () async {
    await open();
    final gate = h.sourceLyrics.block(src);
    final first = tap();
    expect(await tap(), PlayingFetchResult.ignored);
    expect(run(), const PlayingRun(running: true));
    await h.until(() => h.sourceLyrics.calls.isNotEmpty);
    gate.complete(_ok());
    expect(await first, PlayingFetchResult.used);
    expect(h.sourceLyrics.callsOf(src), 1);
  });

  test('a tap during the job\'s own run runs nothing', () async {
    await h.container.read(lyricsAutoSearchProvider.notifier).set(true);
    final gate = h.sourceLyrics.block(src);
    h.play(track);
    h.container.listen(playingSourceInfoProvider(track), (_, _) {});
    await h.until(() => h.sourceLyrics.calls.isNotEmpty);
    expect(await tap(), PlayingFetchResult.ignored);
    expect(h.sourceLyrics.callsOf(src), 1);
    gate.complete(_ok());
    await h.until(() => run() == null);
  });

  test('a busy source: failed, nothing cached', () async {
    await open();
    h.sourceLyrics.answer(src, const RunBusy());
    expect(await tap(), PlayingFetchResult.failed);
    expect(run(), const PlayingRun(failure: PlayingRunFailure.noAnswer));
    expect(await rows(), isEmpty);
  });

  test('needs configuration: failed with that reason', () async {
    await open();
    h.sourceLyrics.answer(src, const RunNeedsConfig([]));
    expect(await tap(), PlayingFetchResult.failed);
    expect(run(), const PlayingRun(failure: PlayingRunFailure.needsConfig));
  });

  test('no lyrics: a miss row, no pin', () async {
    final info = await open();
    h.sourceLyrics.answerNone(src);
    expect(await tap(), PlayingFetchResult.missed);
    expect(await rows(), hasLength(1));
    expect(await pinOf(), isNull);
    await h.until(() => info.read()!.state == PlayingRowState.missed);
  });

  test('no own source: ignored', () async {
    final local = await h.addSongRow('l.flac');
    expect(await tap(local), PlayingFetchResult.ignored);
    expect(h.sourceLyrics.calls, isEmpty);
  });

  test('a track that is not the playing one is still fetched', () async {
    final other = await h.addRemoteSong(src, 'vid2');
    h.play(other);
    await open();
    h.sourceLyrics.answerLyrics(src, _text);
    expect(await tap(), PlayingFetchResult.used);
  });

  group('the loaded track changes', () {
    test(
      'the run is dropped and writes nothing; coming back does not revive',
      () async {
        final other = await h.addRemoteSong(src, 'vid2');
        await open();
        h.play(track);
        await pumpEventQueue();
        final gate = h.sourceLyrics.block(src);
        final call = tap();
        await h.until(() => h.sourceLyrics.calls.isNotEmpty);
        h.play(other, entryId: 2);
        await pumpEventQueue();
        h.play(track, entryId: 3);
        await pumpEventQueue();
        gate.complete(_ok());
        expect(await call, PlayingFetchResult.ignored);
        expect(await rows(), isEmpty);
        expect(await pinOf(), isNull);
        expect(run(), isNull);
      },
    );

    test('a track that was not loaded at the start is finished', () async {
      final other = await h.addRemoteSong(src, 'vid2');
      await open();
      h.play(other);
      await pumpEventQueue();
      final gate = h.sourceLyrics.block(src);
      final call = tap();
      await h.until(() => h.sourceLyrics.calls.isNotEmpty);
      h.play(track, entryId: 2);
      await pumpEventQueue();
      gate.complete(_ok());
      expect(await call, PlayingFetchResult.used);
    });
  });

  group('the user chooses while it runs', () {
    test('"Không hiện lời": only the cache row is written', () async {
      await open();
      final gate = h.sourceLyrics.block(src);
      final call = tap();
      await h.until(() => h.sourceLyrics.calls.isNotEmpty);
      await setLyricsOff(h.db, track, now: 5);
      gate.complete(_ok());
      expect(await call, PlayingFetchResult.cached);
      expect(await rows(), hasLength(1));
      expect(await pinOf(), isNull);
      expect(
        await h.db.customSelect('SELECT * FROM track_lyrics_choices').get(),
        hasLength(1),
      );
    });

    test('another copy kept: it stays', () async {
      await open();
      final gate = h.sourceLyrics.block(src);
      final call = tap();
      await h.until(() => h.sourceLyrics.calls.isNotEmpty);
      await pins.put(
        track,
        providerId: lrclib,
        providerName: 'lrclib',
        remoteId: 'x',
        syncedText: '[00:01.00] other',
        now: 5,
      );
      gate.complete(_ok());
      expect(await call, PlayingFetchResult.cached);
      expect(await pinOf(), lrclib);
    });
  });

  test('the view closing does not cancel the run', () async {
    final info = await open();
    final gate = h.sourceLyrics.block(src);
    final call = tap();
    await h.until(() => h.sourceLyrics.calls.isNotEmpty);
    info.close();
    await pumpEventQueue();
    gate.complete(_ok());
    expect(await call, PlayingFetchResult.used);
    expect(await pinOf(), src);
  });

  test('the container disposed during the run: no write, no error', () async {
    await open();
    final gate = h.sourceLyrics.block(src);
    final call = tap();
    await h.until(() => h.sourceLyrics.calls.isNotEmpty);
    h.container.dispose();
    gate.complete(_ok());
    expect(await call, PlayingFetchResult.ignored);
    expect(await rows(), isEmpty);
    expect(await pinOf(), isNull);
  });
}

RunOutcome _ok() => lyricsAnswer(synced: _text);
