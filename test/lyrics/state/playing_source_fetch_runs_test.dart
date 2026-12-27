import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/data/online/online_cache_store.dart';
import 'package:hilody/src/lyrics/data/online/pin_store.dart';
import 'package:hilody/src/lyrics/data/online/playing_source_fetch.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/online/playing_source_info.dart';
import 'package:hilody/src/lyrics/domain/online/playing_source_row.dart';
import 'package:hilody/src/lyrics/domain/online/source_item.dart';
import 'package:hilody/src/lyrics/state/lyrics_settings.dart';
import 'package:hilody/src/lyrics/state/online/lyrics_sources_provider.dart';
import 'package:hilody/src/lyrics/state/online/online_commands_provider.dart';
import 'package:hilody/src/lyrics/state/online/online_lookup_providers.dart';
import 'package:hilody/src/lyrics/state/online/playing_source_fetch_provider.dart';
import 'package:hilody/src/lyrics/state/online/playing_source_info_provider.dart';
import 'package:hilody/src/lyrics/state/track_lyrics_providers.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';
import 'package:hilody/src/plugins/state/plugin_run_provider.dart';

import '../support/fake_plugin_runner.dart';
import '../support/lyrics_harness.dart';

const _text = '[00:01.00] from the source';

/// Many timed lines: over the size that is parsed off the UI isolate.
String _long(int seed) => [
  for (var i = 0; i < 900; i++)
    '[${(i ~/ 60).toString().padLeft(2, '0')}:'
        '${(i % 60).toString().padLeft(2, '0')}.00] words $seed line $i',
].join('\n');

void main() {
  late LyricsHarness h;
  late String lrclib;
  late String src;
  late TrackId track;
  late SourceItem item;
  late PinStore pins;

  Future<void> setUpWith(LyricsHarness harness) async {
    h = harness;
    lrclib = await h.installLyrics('lrclib');
    src = await h.installStreamingSource('Tube');
    track = await h.addRemoteSong(src, 'vid1');
    item = SourceItem(installId: src, account: null, itemId: 'vid1');
    pins = PinStore(h.db);
    h.runner.answer(lrclib, 'search', searchAnswer([]));
  }

  tearDown(() => h.dispose());

  Future<PlayingFetchResult> tap() =>
      h.container.read(playingSourceFetchProvider).fetch(track);

  Future<ProviderSubscription<PlayingSourceInfo?>> open() async {
    final sub = h.container.listen(playingSourceInfoProvider(track), (_, _) {});
    await h.until(() => sub.read() != null);
    return sub;
  }

  group('one run per item', () {
    test('a tap, then play: the job waits for the tapped run', () async {
      await setUpWith(LyricsHarness());
      final gates = <Completer<RunOutcome>>[];
      h.sourceLyrics.on(src, (_) {
        final c = Completer<RunOutcome>();
        gates.add(c);
        return c.future;
      });
      h.play(track, playing: false);
      await open();
      final call = tap();
      await h.until(() => gates.length == 1);
      h.play(track);
      await h.advance(const Duration(seconds: 3));
      expect(gates, hasLength(1));
      expect(h.sourceLyrics.maxInFlightPerItem, 1);
      gates.first.complete(lyricsAnswer(synced: _text));
      expect(await call, PlayingFetchResult.used);
      await h.advance(const Duration(seconds: 3));
      // The row closes the source: the job does not ask it afterwards.
      expect(gates, hasLength(1));
    });

    test('LRCLIB above the source: a tapped miss is not asked again', () async {
      await setUpWith(LyricsHarness());
      await open();
      // Two more above the source: it has no place among the three at once.
      final others = [await h.installLyrics('b'), await h.installLyrics('c')];
      for (final id in others) {
        h.runner.blockUntilCancelled(id, 'search');
      }
      await h.until(
        () => h.container.read(lyricsSourceListProvider).length == 4,
      );
      await h.container.read(lyricsSourceActionsProvider).reorder([
        lrclib,
        ...others,
        playingSourceId,
      ]);
      final g = Completer<RunOutcome>();
      h.runner.on(lrclib, 'search', (_, _) => g.future);
      h.sourceLyrics.answerNone(src);
      h.play(track);
      await h.advance(const Duration(seconds: 2));
      expect(await tap(), PlayingFetchResult.missed);
      g.complete(searchAnswer([]));
      await h.advance(const Duration(seconds: 3));
      expect(h.sourceLyrics.callsOf(src), 1);
    });

    test('a tapped run that failed: the job waits a retry time', () async {
      await setUpWith(LyricsHarness());
      final gate = Completer<RunOutcome>();
      var calls = 0;
      h.sourceLyrics.on(src, (_) {
        calls++;
        return calls == 1 ? gate.future : lyricsAnswer(synced: _text);
      });
      h.play(track, playing: false);
      await open();
      final call = tap();
      await h.until(() => calls == 1);
      h.play(track);
      await h.advance(const Duration(seconds: 3));
      gate.complete(const RunFailed(RunFailReason.timeout));
      expect(await call, PlayingFetchResult.failed);
      await h.advance(const Duration(seconds: 5));
      expect(calls, 1);
      await h.advance(const Duration(minutes: 2));
      expect(calls, 2);
    });

    test('the lookup released while it waits: the wait ends', () async {
      await setUpWith(LyricsHarness());
      h.sourceLyrics.block(src);
      h.play(track, playing: false);
      final info = await open();
      unawaited(tap());
      await h.until(() => h.sourceLyrics.calls.isNotEmpty);
      h.play(track);
      await h.advance(const Duration(seconds: 3));
      final lookups = h.container.read(onlineLookupsProvider);
      expect(lookups.runningJobs, 1);
      expect(lookups.waitingForTaps, 1);
      // Nobody watches the track any more; the tap still goes.
      info.close();
      await h.advance(const Duration(seconds: 3));
      expect(lookups.runningJobs, 0);
      expect(lookups.waitingForTaps, 0);
      expect(
        h.container.read(playingRunsProvider)[item.cacheKey]?.running,
        isTrue,
      );
    });
  });

  group('a failure belongs to the source it was seen on', () {
    test(
      'the row switched off later: plain off, the next tap is used',
      () async {
        await setUpWith(LyricsHarness());
        await h.container.read(lyricsAutoSearchProvider.notifier).set(false);
        final info = await open();
        h.sourceLyrics.answer(src, const RunFailed(RunFailReason.timeout));
        expect(await tap(), PlayingFetchResult.failed);
        await h.container
            .read(lyricsSourceActionsProvider)
            .setEnabled(playingSourceId, false);
        await h.advance(const Duration(seconds: 5));
        expect(info.read()!.state, PlayingRowState.off);
        h.sourceLyrics.answerLyrics(src, _text);
        expect(await tap(), PlayingFetchResult.used);
      },
    );

    test('a standing problem with the row on: cached only', () async {
      await setUpWith(
        LyricsHarness(
          extra: [
            pluginPauseProvider.overrideWith((ref, id) => DateTime.utc(2027)),
          ],
        ),
      );
      await h.container.read(lyricsAutoSearchProvider.notifier).set(false);
      final info = await open();
      expect(info.read()!.state, PlayingRowState.failed);
      h.sourceLyrics.answerLyrics(src, _text);
      expect(await tap(), PlayingFetchResult.cached);
      expect(await pins.read(track), isNull);
    });
  });

  group('a refusal made while the run goes', () {
    Future<PlayingFetchResult> refuseDuring(String text) async {
      h.runner.answer(
        lrclib,
        'search',
        searchAnswer([searchItem(id: 'x', lyrics: _text)]),
      );
      final gate = h.sourceLyrics.block(src);
      h.play(track, playing: false);
      await open();
      await h.until(
        () => h.container.read(trackLyricsProvider(track)) is LyricsShown,
      );
      final call = tap();
      await h.until(() => h.sourceLyrics.calls.isNotEmpty);
      await h.container.read(onlineLyricsCommandsProvider).reject(track);
      gate.complete(lyricsAnswer(synced: text));
      return call;
    }

    test('the same text: only the cache row is written', () async {
      await setUpWith(LyricsHarness());
      expect(await refuseDuring(_text), PlayingFetchResult.cached);
      expect(await pins.read(track), isNull);
    });

    test('another text: the tap still wins', () async {
      await setUpWith(LyricsHarness());
      expect(
        await refuseDuring('[00:01.00] something else'),
        PlayingFetchResult.used,
      );
      expect((await pins.read(track))!.providerId, src);
    });

    test('a refusal from before the tap does not block it', () async {
      await setUpWith(LyricsHarness());
      await open();
      // Refused before the tap, naming this item and this text.
      await h.container
          .read(rejectStoreProvider)
          .add(track, providerId: src, remoteId: 'vid1', now: 1);
      h.sourceLyrics.answerLyrics(src, _text);
      expect(await tap(), PlayingFetchResult.used);
      expect((await pins.read(track))!.providerId, src);
    });
  });

  test('the container disposed with the answer already there', () async {
    var fired = false;
    late void Function() dispose;
    await setUpWith(
      LyricsHarness(
        parseRunner: <R>(f) async {
          // The answer has arrived and is being read: the app goes away now.
          if (!fired) {
            fired = true;
            dispose();
          }
          return await f();
        },
      ),
    );
    dispose = () => h.container.dispose();
    await h.container.read(lyricsAutoSearchProvider.notifier).set(false);
    await open();
    h.sourceLyrics.answerLyrics(src, _long(3));
    expect(await tap(), PlayingFetchResult.ignored);
    expect(fired, isTrue);
    expect(
      await OnlineCacheStore(h.db).readFresh(item.cacheKey, now: 0),
      isEmpty,
    );
  });

  group('long lyrics, slow parse', () {
    var parses = 0;
    LyricsHarness slow({required bool everyOther}) {
      parses = 0;
      return LyricsHarness(
        parseRunner: <R>(f) async {
          final n = parses++;
          if (!everyOther || n.isEven) await pumpEventQueue(times: 6);
          return await f();
        },
      );
    }

    test('after a tap the row never goes back to "not asked"', () async {
      await setUpWith(slow(everyOther: false));
      await h.container.read(lyricsAutoSearchProvider.notifier).set(false);
      final states = <PlayingRowState>[];
      h.container.listen(playingSourceInfoProvider(track), (_, next) {
        if (next != null) states.add(next.state);
      }, fireImmediately: true);
      await h.until(() => states.isNotEmpty);
      h.sourceLyrics.answerLyrics(src, _long(1));
      expect(await tap(), PlayingFetchResult.used);
      await h.until(() => states.last == PlayingRowState.found);
      final firstRun = states.indexOf(PlayingRowState.running);
      expect(
        states.skip(firstRun).contains(PlayingRowState.notAsked),
        isFalse,
        reason: '$states',
      );
    });

    test(
      'the job answered after the cache showed it: no failure kept',
      () async {
        await setUpWith(slow(everyOther: true));
        var calls = 0;
        h.sourceLyrics.on(src, (_) {
          calls++;
          return calls == 1
              ? const RunFailed(RunFailReason.timeout)
              : lyricsAnswer(synced: _long(2));
        });
        h.container.listen(trackLyricsProvider(track), (_, _) {});
        h.play(track);
        await h.advance(const Duration(minutes: 3));
        expect(calls, greaterThanOrEqualTo(2));
        expect(h.container.read(playingRunsProvider)[item.cacheKey], isNull);
      },
    );
  });
}
