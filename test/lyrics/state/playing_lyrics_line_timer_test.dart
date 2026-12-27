import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lrc_parser.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/state/playing_lyrics_providers.dart';
import 'package:hilody/src/playback/domain/playback_loading.dart';

import '../ui/lyric_playback.dart';

Duration _ms(int ms) => Duration(milliseconds: ms);

Lyrics _lrc(String text) => parseLyricsText(text, LyricsOrigin.lrc)!;

/// Lines at 1 s, 2 s and 3 s.
final _lyrics = _lrc('[00:01.00]a\n[00:02.00]b\n[00:03.00]c');

class _Shown extends Notifier<Lyrics> {
  @override
  Lyrics build() => _lyrics;

  void show(Lyrics lyrics) => state = lyrics;
}

final _shown = NotifierProvider<_Shown, Lyrics>(_Shown.new);

class _Searching extends Notifier<bool> {
  @override
  bool build() => true;

  void end() => state = false;
}

final _searching = NotifierProvider<_Searching, bool>(_Searching.new);

void main() {
  late LyricPlayback playback;
  late ProviderContainer container;
  late ProviderSubscription<int> line;

  /// Playing at [at], the line watched.
  Future<void> open(WidgetTester tester, int at, {double speed = 1}) async {
    playback = LyricPlayback();
    addTearDown(playback.dispose);
    playback.playing.value = true;
    playback.speed.value = speed;
    playback.report(at);
    container = ProviderContainer(
      overrides: [
        ...playback.overrides,
        playingLyricsProvider.overrideWith(
          (ref) => PlayingLyrics(
            entryId: 1,
            lyrics: LyricsShown(
              ref.watch(_shown),
              searching: ref.watch(_searching),
            ),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    line = container.listen(playingLyricsLineProvider, (_, _) {});
    await tester.pump();
  }

  Future<void> pass(WidgetTester tester, int ms) async {
    await tester.pump(_ms(ms));
    await tester.pump();
  }

  Future<void> report(WidgetTester tester, int ms) async {
    playback.report(ms);
    await tester.pump();
    await tester.pump();
  }

  for (final speed in [1.0, 1.5]) {
    testWidgets(
      'the line changes at its time, not at the report, at ${speed}x',
      (tester) async {
        await open(tester, 1530, speed: speed);
        var at = 1530.0;
        final changed = <int, double>{};
        for (var real = 10; real <= 2000; real += 10) {
          await pass(tester, 10);
          at += 10 * speed;
          if (real % 200 == 0) await report(tester, at.round());
          changed.putIfAbsent(line.read(), () => at);
        }
        expect(changed[1], inInclusiveRange(2000, 2000 + 20 * speed));
        expect(changed[2], inInclusiveRange(3000, 3000 + 20 * speed));
      },
    );
  }

  testWidgets('a pause just before the line keeps it', (tester) async {
    await open(tester, 1900);
    await pass(tester, 90);
    playback.playing.value = false;
    await pass(tester, 500);
    expect(line.read(), 0);
  });

  testWidgets('loading just before the line keeps it', (tester) async {
    await open(tester, 1900);
    playback.loading.value = LoadingKind.stalled;
    await pass(tester, 500);
    expect(line.read(), 0);
  });

  testWidgets('a seek to just before a line waits for the song', (
    tester,
  ) async {
    await open(tester, 10000);
    await report(tester, 1990);
    await pass(tester, 500);
    expect(line.read(), 0);
    await report(tester, 1995);
    await pass(tester, 5);
    expect(line.read(), 1);
  });

  testWidgets('a late report a little behind keeps the line', (tester) async {
    await open(tester, 1800);
    await pass(tester, 210);
    expect(line.read(), 1);
    await report(tester, 1960);
    expect(line.read(), 1);
  });

  testWidgets('the end of a search keeps the line', (tester) async {
    await open(tester, 1800);
    await pass(tester, 210);
    expect(line.read(), 1);
    container.read(_searching.notifier).end();
    await pass(tester, 1);
    expect(line.read(), 1);
  });

  testWidgets('a short seek back takes the line back', (tester) async {
    await open(tester, 2100);
    expect(line.read(), 1);
    await report(tester, 1900);
    expect(line.read(), 0);
    // The song moves again: the line comes at its time.
    await report(tester, 1905);
    await pass(tester, 100);
    expect(line.read(), 1);
  });

  testWidgets('a short seek back waits for the song', (tester) async {
    await open(tester, 2100);
    await report(tester, 1950);
    await pass(tester, 280);
    expect(line.read(), 0);
  });

  /// Passes real time up to the song reaching the line at 3 s, [ms] after its
  /// last report, and expects the line to change then and not before.
  Future<void> thirdLineIn(WidgetTester tester, int ms) async {
    await pass(tester, ms - 10);
    expect(line.read(), 1);
    await pass(tester, 15);
    expect(line.read(), 2);
  }

  testWidgets('after a short stall the next line is not early', (tester) async {
    await open(tester, 2500);
    // The song stood for 250 ms of the 400.
    await pass(tester, 400);
    await report(tester, 2650);
    await thirdLineIn(tester, 350);
  });

  testWidgets('a speed the sound takes late leaves no lead', (tester) async {
    await open(tester, 2200);
    playback.speed.value = 2;
    // The sound ran on at 1x for those 200 ms.
    await pass(tester, 200);
    await report(tester, 2400);
    await thirdLineIn(tester, 300);
  });

  testWidgets('after a short seek back the next line is not early', (
    tester,
  ) async {
    await open(tester, 2500);
    await report(tester, 2350);
    await pass(tester, 250);
    await report(tester, 2360);
    await thirdLineIn(tester, 640);
  });

  testWidgets('after a press of play the line waits for a report', (
    tester,
  ) async {
    await open(tester, 1900);
    playback.playing.value = false;
    await pass(tester, 10);
    playback.playing.value = true;
    await pass(tester, 10);
    await pass(tester, 500);
    expect(line.read(), 0);
  });

  testWidgets('after loading the line waits for a report', (tester) async {
    await open(tester, 1900);
    playback.loading.value = LoadingKind.stalled;
    await tester.pump();
    playback.loading.value = LoadingKind.none;
    await pass(tester, 500);
    expect(line.read(), 0);
  });

  testWidgets('a new speed times the line again', (tester) async {
    await open(tester, 1600);
    await pass(tester, 200);
    playback.speed.value = 2;
    await pass(tester, 90);
    expect(line.read(), 0);
    await pass(tester, 15);
    expect(line.read(), 1);
  });

  testWidgets('lines 50 ms apart are all shown', (tester) async {
    await open(tester, 900);
    container
        .read(_shown.notifier)
        .show(_lrc('[00:01.00]a\n[00:01.05]b\n[00:01.10]c'));
    await tester.pump();
    final seen = <int>[];
    container.listen(playingLyricsLineProvider, (_, i) => seen.add(i));
    for (var i = 0; i < 25; i++) {
      await pass(tester, 10);
    }
    expect(seen, [0, 1, 2]);
  });

  testWidgets('with no report it stops a second ahead', (tester) async {
    await open(tester, 1500);
    await pass(tester, 5000);
    expect(line.read(), 1);
  });

  testWidgets('another track drops the timer of the last one', (tester) async {
    await open(tester, 1900);
    container.read(_shown.notifier).show(_lrc('[00:00.50]x\n[00:09.00]y'));
    await pass(tester, 500);
    expect(line.read(), 0);
  });

  testWidgets('unwatched, no timer is left', (tester) async {
    await open(tester, 1900);
    line.close();
    await pass(tester, 1);
    // A pending timer fails the test by itself.
  });
}
