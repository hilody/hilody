import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/data/online/online_cache_store.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/online/online_lyrics_ref.dart';
import 'package:hilody/src/lyrics/state/online/online_commands_provider.dart';
import 'package:hilody/src/lyrics/state/online/online_lookup_providers.dart';
import 'package:hilody/src/lyrics/state/online/streaming_lyrics_sources_provider.dart';
import 'package:hilody/src/lyrics/state/stored_track_lyrics_provider.dart';
import 'package:hilody/src/lyrics/state/track_lyrics_providers.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/domain/playable.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';
import 'package:hilody/src/plugins/state/plugin_run_info_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/lyrics/domain/online/source_item.dart';

import '../support/fake_plugin_runner.dart';
import '../support/lyrics_harness.dart';
import '../support/online_lookup_rig.dart' show ManualTimer, songTarget;

const _srcText = '[00:01.00] from the source';
const _lrclibText = '[00:01.00] from lrclib';

SourceItem _itemOf() =>
    SourceItem(installId: _src, account: null, itemId: 'vid1');

String _src = '';

void main() {
  late LyricsHarness h;
  late String lrclib;
  late String src;
  late TrackId track;

  setUp(() async {
    h = LyricsHarness();
    lrclib = await h.installLyrics('lrclib');
    src = await h.installStreamingSource('Tube');
    _src = src;
    track = await h.addRemoteSong(src, 'vid1');
    h.runner.answer(
      lrclib,
      'lyrics.search',
      // Of another length: the source is still asked for a better one.
      searchAnswer([
        searchItem(id: 'x', lyrics: _lrclibText, durationMs: 202000),
      ]),
    );
  });
  tearDown(() => h.dispose());

  ProviderSubscription<TrackLyrics> watch(
    TrackId id, {
    ProviderContainer? on,
  }) => (on ?? h.container).listen(trackLyricsProvider(id), (_, _) {});

  String? from(TrackLyrics s) => switch (s) {
    LyricsShown(:final lyrics) => lyrics.online?.providerId,
    _ => null,
  };

  ManualTimer? wake() {
    final live = h.wakeTimers.where((t) => t.isActive).toList();
    return live.isEmpty ? null : live.last;
  }

  Future<void> cache(String key, String provider, String text) =>
      OnlineCacheStore(h.db).putFound(
        key,
        provider,
        remoteId: provider == src ? 'vid1' : 'x',
        syncedText: text,
        now: h.clock.millisecondsSinceEpoch,
      );

  group('the source in the order', () {
    test('first and on by default: its lyrics end the search, LRCLIB is '
        'cancelled', () async {
      h.runner.blockUntilCancelled(lrclib, 'lyrics.search');
      h.sourceLyrics.answerLyrics(src, _srcText);
      h.play(track);
      final sub = watch(track);
      await h.until(() => sub.read() is LyricsShown);
      final shown = (sub.read() as LyricsShown).lyrics;
      expect(shown.online!.providerId, src);
      expect(shown.online!.fromPlaying, isTrue);
      expect(shown.online!.providerName, 'Tube');
      await h.until(() => h.runner.cancelled.isNotEmpty);
      expect(h.runner.cancelled.single.installId, lrclib);
      expect(h.sourceLyrics.calls.single.itemId, 'vid1');
    });

    test(
      'a failed source: LRCLIB is asked, the failure stays in the row',
      () async {
        h.sourceLyrics.answer(src, const RunFailed(RunFailReason.timeout));
        h.play(track);
        final sub = watch(track);
        await h.until(() => sub.read() is LyricsShown);
        expect(from(sub.read()), lrclib);
        expect(h.sourceLyrics.callsOf(src), 1);
      },
    );

    test(
      'a lyrics plugin only: no source, no change for a local track',
      () async {
        final local = await h.addSongRow('l.flac');
        h.play(local);
        final sub = watch(local);
        await h.until(() => sub.read() is LyricsShown);
        expect(from(sub.read()), lrclib);
        expect(h.sourceLyrics.calls, isEmpty);
      },
    );

    test('own writes are inserts: no second run of the source', () async {
      h.sourceLyrics.answerNone(src);
      h.play(track);
      final sub = watch(track);
      await h.until(() => from(sub.read()) == lrclib);
      for (var i = 0; i < 10; i++) {
        await pumpEventQueue();
      }
      expect(h.sourceLyrics.callsOf(src), 1);
      expect(h.runner.callsOf(lrclib), 1);
    });
  });

  group('retry', () {
    test(
      'busy source: LRCLIB shows, the source is asked again and swaps in',
      () async {
        h.sourceLyrics.answer(src, const RunBusy());
        h.play(track);
        final sub = watch(track);
        await h.until(() => from(sub.read()) == lrclib);
        await h.until(() => wake() != null);
        expect(h.sourceLyrics.callsOf(src), 1);
        h.sourceLyrics.answerLyrics(src, _srcText);
        h.clock = h.clock.add(const Duration(seconds: 31));
        wake()!.fire();
        await h.until(() => from(sub.read()) == src);
        expect(h.sourceLyrics.callsOf(src), 2);
      },
    );

    test(
      'a source in backoff from another track: asked when it ends',
      () async {
        h.container.read(onlineBackoffProvider).failed(src, network: true);
        h.play(track);
        final sub = watch(track);
        await h.until(() => from(sub.read()) == lrclib);
        expect(h.sourceLyrics.callsOf(src), 0);
        await h.until(() => wake() != null);
        h.sourceLyrics.answerLyrics(src, _srcText);
        h.clock = h.clock.add(const Duration(seconds: 61));
        wake()!.fire();
        await h.until(() => from(sub.read()) == src);
      },
    );

    test('a released track keeps no timer', () async {
      h.sourceLyrics.answer(src, const RunBusy());
      h.play(track);
      final sub = watch(track);
      await h.until(() => from(sub.read()) == lrclib);
      await h.until(() => wake() != null);
      sub.close();
      await pumpEventQueue();
      expect(wake(), isNull);
    });

    test('a wake time in the past waits a second, no spin', () async {
      h.sourceLyrics.answer(src, const RunBusy());
      h.play(track);
      final sub = watch(track);
      await h.until(() => from(sub.read()) == lrclib);
      await h.until(() => wake() != null);
      h.clock = h.clock.add(const Duration(minutes: 5));
      final before = h.sourceLyrics.callsOf(src);
      wake()!.fire();
      await h.until(() => h.sourceLyrics.callsOf(src) > before);
      // Asked (busy again), and a new future time is armed; not a loop.
      for (var i = 0; i < 10; i++) {
        await pumpEventQueue();
      }
      expect(h.sourceLyrics.callsOf(src), before + 1);
      expect(wake()!.after, greaterThan(const Duration(seconds: 1)));
    });
  });

  group('replay and other tracks', () {
    test(
      'both caches filled: the first state after loading is the source',
      () async {
        await cache(songTarget().cacheKey, lrclib, _lrclibText);
        await cache(_itemOf().cacheKey, src, _srcText);
        final next = h.newContainer();
        addTearDown(next.dispose);
        final seen = <TrackLyrics>[];
        next.listen(
          trackLyricsProvider(track),
          (_, n) => seen.add(n),
          fireImmediately: true,
        );
        await h.until(() => seen.any((s) => s is! LyricsLoading));
        expect(from(seen.firstWhere((s) => s is! LyricsLoading)), src);
        expect(h.sourceLyrics.calls, isEmpty);
      },
    );

    test('a track that is not playing keeps its cached lyrics', () async {
      await cache(songTarget().cacheKey, lrclib, _lrclibText);
      final sub = watch(track);
      await h.until(() => sub.read() is! LyricsLoading);
      expect(from(sub.read()), lrclib, reason: 'the source is open above it');
      final stored = h.container.listen(
        storedTrackLyricsProvider(track),
        (_, _) {},
      );
      await h.until(() => stored.read() is! LyricsLoading);
      expect(from(stored.read()), lrclib);
      expect(h.sourceLyrics.calls, isEmpty);
    });

    test('nothing cached, not playing: not playing', () async {
      final sub = watch(track);
      await h.until(() => sub.read() is! LyricsLoading);
      expect(sub.read(), const LyricsNone(reason: LyricsNoneReason.notPlaying));
    });

    test('a locked track with cached lyrics starts nothing', () async {
      await cache(songTarget().cacheKey, lrclib, _lrclibText);
      h.resolver.answers[track] = const Unplayable(UnplayableReason.noMount);
      h.play(track);
      final sub = watch(track);
      await h.until(() => from(sub.read()) == lrclib);
      for (var i = 0; i < 5; i++) {
        await pumpEventQueue();
      }
      expect(h.sourceLyrics.calls, isEmpty);
      expect(h.runner.calls, isEmpty);
    });

    test(
      'a locked track with nothing cached shows it is unavailable',
      () async {
        h.resolver.answers[track] = const Unplayable(UnplayableReason.noMount);
        h.play(track);
        final sub = watch(track);
        await h.until(() => sub.read() is LyricsUnavailable);
        expect(h.sourceLyrics.calls, isEmpty);
      },
    );
  });

  group('commands on the source lyrics', () {
    test(
      'keep stores the source copy; reject refuses it and goes on',
      () async {
        h.sourceLyrics.answerLyrics(src, _srcText);
        h.play(track);
        final sub = watch(track);
        await h.until(() => from(sub.read()) == src);
        final commands = h.container.read(onlineLyricsCommandsProvider);
        await commands.keepAuto(track);
        final pin = (await h.db.select(h.db.lyricsPins).get()).single;
        expect((pin.providerId, pin.remoteId), (src, 'vid1'));
        await commands.useOnline(track);
        await h.until(
          () =>
              sub.read() is LyricsShown &&
              (sub.read() as LyricsShown).lyrics.online!.how == OnlineHow.kept,
        );

        await commands.reject(track);
        final rejects = await h.db.select(h.db.lyricsRejects).get();
        expect(
          rejects.map((r) => (r.providerId, r.remoteId)),
          contains((src, 'vid1')),
        );
        // The row stays (the modal can still offer it); the lookup goes on.
        expect(await h.db.select(h.db.onlineLyrics).get(), isNotEmpty);
        await h.until(() => from(sub.read()) == lrclib);
        expect(h.sourceLyrics.callsOf(src), 1, reason: 'closed for this track');
      },
    );
  });

  group('changes under a running walk', () {
    test(
      'clearing LRCLIB\'s saved lyrics while the source runs asks again',
      () async {
        await cache(songTarget().cacheKey, lrclib, _lrclibText);
        final gate = h.sourceLyrics.block(src);
        h.play(track);
        final sub = watch(track);
        await h.until(() => h.sourceLyrics.callsOf(src) == 1);
        expect(from(sub.read()), lrclib);
        await h.container.read(pluginDataOpsProvider).clearSavedLyrics(lrclib);
        gate.complete(lyricsAnswer());
        await h.until(() => h.runner.callsOf(lrclib) == 1);
        await h.until(() => from(sub.read()) == lrclib);
        expect(h.sourceLyrics.cancelled, 0);
      },
    );

    test(
      'LRCLIB rejected while the source runs, the source finds nothing',
      () async {
        await cache(songTarget().cacheKey, lrclib, _lrclibText);
        final gate = h.sourceLyrics.block(src);
        h.play(track);
        final sub = watch(track);
        await h.until(() => h.sourceLyrics.callsOf(src) == 1);
        h.runner.answer(lrclib, 'lyrics.search', searchAnswer([]));
        await h.container.read(onlineLyricsCommandsProvider).reject(track);
        gate.complete(lyricsAnswer());
        await h.until(() => sub.read() is LyricsNotFound);
        expect(h.runner.callsOf(lrclib), 1);
      },
    );
  });

  group('playback has not started', () {
    test(
      'restored paused: LRCLIB is asked, the source waits for play',
      () async {
        h.sourceLyrics.answerLyrics(src, _srcText);
        h.play(track, playing: false);
        final sub = watch(track);
        await h.until(() => from(sub.read()) == lrclib);
        expect(h.sourceLyrics.calls, isEmpty);
        h.play(track);
        await h.until(() => from(sub.read()) == src);
        expect(h.sourceLyrics.callsOf(src), 1);
      },
    );

    test(
      'lyrics of another length stay searching until the source is asked',
      () async {
        h.sourceLyrics.answerLyrics(src, _srcText);
        h.play(track, playing: false);
        final sub = watch(track);
        await h.until(() => from(sub.read()) == lrclib);
        for (var i = 0; i < 10; i++) {
          await pumpEventQueue();
        }
        expect((sub.read() as LyricsShown).searching, isTrue);
        h.play(track);
        await h.until(() => from(sub.read()) == src);
        expect((sub.read() as LyricsShown).searching, isFalse);
      },
    );

    test('play then pause: the source is still allowed', () async {
      h.sourceLyrics.answerLyrics(src, _srcText);
      h.play(track, playing: false);
      final sub = watch(track);
      await h.until(() => from(sub.read()) == lrclib);
      h.play(track);
      h.play(track, playing: false);
      await h.until(() => from(sub.read()) == src);
      expect(h.sourceLyrics.callsOf(src), 1);
    });

    test('skipping to another track while paused holds that one', () async {
      final other = await h.addRemoteSong(src, 'vid2');
      h.sourceLyrics.answerLyrics(src, _srcText);
      h.play(track);
      h.play(other, entryId: 2, playing: false);
      final sub = watch(other);
      await h.until(() => from(sub.read()) == lrclib);
      expect(h.sourceLyrics.calls.where((c) => c.itemId == 'vid2'), isEmpty);
    });

    test(
      'the gate opens while LRCLIB runs: the source is asked after it',
      () async {
        h.sourceLyrics.answerLyrics(src, _srcText);
        final gate = Completer<RunOutcome>();
        h.runner.on(lrclib, 'lyrics.search', (_, _) => gate.future);
        h.play(track, playing: false);
        final sub = watch(track);
        await h.until(() => h.runner.callsOf(lrclib) == 1);
        h.play(track);
        gate.complete(
          searchAnswer([
            searchItem(id: 'x', lyrics: _lrclibText, durationMs: 202000),
          ]),
        );
        await h.until(() => from(sub.read()) == src);
        expect(h.sourceLyrics.callsOf(src), 1);
      },
    );

    test('no lyrics plugin, held: not playing; then play: searching', () async {
      await h.container.read(pluginRowsProvider).remove(lrclib);
      h.sourceLyrics.answerLyrics(src, _srcText);
      h.play(track, playing: false);
      final sub = watch(track);
      await h.until(() => sub.read() is! LyricsLoading);
      expect(sub.read(), const LyricsNone(reason: LyricsNoneReason.notPlaying));
      h.play(track);
      await h.until(() => from(sub.read()) == src);
    });
  });

  group('time and the gate', () {
    Future<void> spin() async {
      for (var i = 0; i < 10; i++) {
        await pumpEventQueue();
      }
    }

    test(
      'a busy source and LRCLIB timing out after 31 s: no endless spinner',
      () async {
        h.sourceLyrics.answer(src, const RunBusy());
        final gate = Completer<RunOutcome>();
        h.runner.on(lrclib, 'lyrics.search', (_, _) => gate.future);
        h.play(track);
        final sub = watch(track);
        await h.until(() => h.runner.callsOf(lrclib) == 1);
        h.clock = h.clock.add(const Duration(seconds: 31));
        gate.complete(const RunFailed(RunFailReason.timeout));
        await spin();
        h.clock = h.clock.add(const Duration(minutes: 10));
        wake()?.fire();
        await spin();
        expect(sub.read(), isNot(isA<LyricsSearching>()));
        expect(
          h.sourceLyrics.callsOf(src),
          greaterThan(1),
          reason: 'the source is asked again',
        );
      },
    );

    test(
      'restored paused with LRCLIB failed, then play: the source is asked',
      () async {
        h.sourceLyrics.answerLyrics(src, _srcText);
        h.runner.answer(
          lrclib,
          'lyrics.search',
          const RunFailed(RunFailReason.timeout),
        );
        h.play(track, playing: false);
        final sub = watch(track);
        await h.until(() => sub.read() is LyricsLookupFailed);
        await spin();
        h.play(track);
        await h.until(() => from(sub.read()) == src);
      },
    );

    test(
      'a local track restored paused keeps its end when play starts',
      () async {
        final local = await h.addSongRow('l.flac');
        // The streaming list arrives once at startup and resets the lookups
        // (accepted): the check starts after it.
        h.container.listen(streamingLyricsSourcesProvider, (_, _) {});
        h.container.read(onlineLookupsProvider);
        await h.until(
          () => h.container.read(streamingLyricsSourcesProvider).isNotEmpty,
        );
        await spin();
        h.runner.answer(lrclib, 'lyrics.search', const RunBusy());
        h.play(local, playing: false);
        final sub = watch(local);
        await h.until(() => sub.read() is LyricsLookupFailed);
        await spin();
        final before = h.runner.callsOf(lrclib);
        h.play(local);
        await spin();
        expect(
          h.runner.callsOf(lrclib),
          before,
          reason: 'asked again only at its retry time',
        );
        expect(sub.read(), isA<LyricsLookupFailed>());
      },
    );

    test('a second track joining a job with an end does not write providers '
        'while its driver builds', () async {
      final a = await h.addSongRow('a.flac');
      final b = await h.addSongRow('b.flac');
      h.runner.answer(lrclib, 'lyrics.search', const RunBusy());
      final first = songTarget(id: a.value);
      final second = songTarget(id: b.value);
      h.container.listen(lookupDriverProvider(first), (_, _) {});
      await h.until(() => h.container.read(lookupOutcomesProvider).isNotEmpty);
      final seen = <int>[];
      h.container.listen(lookupOutcomesProvider, (_, m) => seen.add(m.length));
      // Built inside a provider build: a write to the ends would throw.
      final sub = h.container.listen(lookupDriverProvider(second), (_, _) {});
      expect(sub.read, returnsNormally);
      await spin();
      expect(seen, isNotEmpty, reason: 'the dropped end is published after');
    });
  });
}
