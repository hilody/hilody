import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/state/track_lyrics_providers.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import '../support/fake_plugin_runner.dart';
import '../support/lyrics_harness.dart';

Future<void> _spin() async {
  for (var i = 0; i < 20; i++) {
    await pumpEventQueue();
  }
}

void main() {
  late LyricsHarness h;
  late String lrclib;
  late TrackId local;
  setUp(() async {
    h = LyricsHarness();
    lrclib = await h.installLyrics('lrclib');
    local = await h.addSongRow('l.flac');
  });
  tearDown(() => h.dispose());

  final found = searchAnswer([searchItem(id: 'x', lyrics: '[00:01.00] words')]);

  group('a covered view', () {
    for (final away in [10, 120]) {
      test(
        'LRCLIB times out while the view is paused, back after $away s',
        () async {
          final gate = Completer<RunOutcome>();
          h.runner.on(lrclib, 'lyrics.search', (_, _) => gate.future);
          h.play(local);
          final sub = h.container.listen(trackLyricsProvider(local), (_, _) {});
          await h.until(() => h.runner.callsOf(lrclib) == 1);
          sub.pause();
          await _spin();
          gate.complete(const RunFailed(RunFailReason.timeout));
          await _spin();
          h.clock = h.clock.add(Duration(seconds: away));
          h.runner.answer(lrclib, 'lyrics.search', found);
          sub.resume();
          await _spin();
          for (final t in h.lookupTimers.where((t) => t.isActive).toList()) {
            t.fire();
          }
          if (away > 60) {
            await h.until(() => sub.read() is LyricsShown);
          } else {
            // Still inside the 60 s backoff: the end shows, nothing is asked.
            expect(sub.read(), isA<LyricsLookupFailed>());
            expect(h.runner.callsOf(lrclib), 1);
          }
        },
      );
    }

    test(
      'LRCLIB misses while the view is paused: still not found back',
      () async {
        final gate = Completer<RunOutcome>();
        h.runner.on(lrclib, 'lyrics.search', (_, _) => gate.future);
        h.play(local);
        final sub = h.container.listen(trackLyricsProvider(local), (_, _) {});
        await h.until(() => h.runner.callsOf(lrclib) == 1);
        sub.pause();
        await _spin();
        gate.complete(searchAnswer([]));
        await _spin();
        h.clock = h.clock.add(const Duration(minutes: 2));
        sub.resume();
        await _spin();
        for (final t in h.lookupTimers.where((t) => t.isActive).toList()) {
          t.fire();
        }
        await _spin();
        expect(sub.read(), isA<LyricsNotFound>());
        expect(h.runner.callsOf(lrclib), 1, reason: 'a fresh miss is trusted');
      },
    );

    testWidgets('a real covered view (TickerMode off) comes back asking', (
      tester,
    ) async {
      final gate = Completer<RunOutcome>();
      final on = ValueNotifier(true);
      TrackLyrics? shown;
      await tester.runAsync(() async {
        h.runner.on(lrclib, 'lyrics.search', (_, _) => gate.future);
        h.play(local);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: h.container,
            child: ValueListenableBuilder<bool>(
              valueListenable: on,
              builder: (_, v, _) => TickerMode(
                enabled: v,
                child: Consumer(
                  builder: (_, ref, _) {
                    shown = ref.watch(trackLyricsProvider(local));
                    return const SizedBox();
                  },
                ),
              ),
            ),
          ),
        );
        Future<void> pumps() async {
          for (var i = 0; i < 30; i++) {
            await pumpEventQueue();
            await tester.pump();
          }
        }

        await pumps();
        on.value = false;
        await pumps();
        gate.complete(const RunFailed(RunFailReason.timeout));
        await pumps();
        h.clock = h.clock.add(const Duration(minutes: 2));
        h.runner.answer(lrclib, 'lyrics.search', found);
        on.value = true;
        await pumps();
        for (final t in h.lookupTimers.where((t) => t.isActive).toList()) {
          t.fire();
        }
        await pumps();
        await tester.pumpWidget(const SizedBox());
      });
      expect(shown, isA<LyricsShown>());
    });
  });

  group('the walk of a normal lookup', () {
    for (final (name, answer) in [
      ('a find', found),
      ('a miss', searchAnswer([])),
    ]) {
      test('$name gives one walk and one run per source', () async {
        h.runner.answer(lrclib, 'lyrics.search', answer);
        h.play(local);
        final sub = h.container.listen(trackLyricsProvider(local), (_, _) {});
        await h.until(() => sub.read() is! LyricsSearching);
        await _spin();
        // Whatever restart the resolution armed must be gone by now.
        for (final t in h.lookupTimers.where((t) => t.isActive).toList()) {
          t.fire();
        }
        await _spin();
        expect(h.runner.callsOf(lrclib), 1);
      });
    }
  });

  group('a whole song', () {
    test(
      'sources that never answer are asked a few times, not every second',
      () async {
        final src = await h.installStreamingSource('Tube');
        final remote = await h.addRemoteSong(src, 'vid1');
        h.sourceLyrics.answer(
          src,
          const RunUnavailable(RunUnavailableReason.notInstalled),
        );
        h.runner.answer(lrclib, 'lyrics.search', const RunBusy());
        h.play(remote);
        final sub = h.container.listen(trackLyricsProvider(remote), (_, _) {});
        await h.until(() => sub.read() is! LyricsLoading);
        await h.advance(const Duration(minutes: 5));
        // About one run per 30 s each; the rule is one walk a second at most.
        expect(h.sourceLyrics.callsOf(src), inInclusiveRange(2, 14));
        expect(h.runner.callsOf(lrclib), inInclusiveRange(2, 14));
        expect(sub.read(), isNot(isA<LyricsSearching>()));
      },
    );
  });
}
