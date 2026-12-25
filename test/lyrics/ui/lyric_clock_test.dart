import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/ui/lyric_clock.dart';
import 'package:hilody/src/playback/domain/playback_loading.dart';
import 'package:hilody/src/playback/domain/playback_views.dart';
import 'package:material_ui/material_ui.dart';

import 'lyric_playback.dart';

const _range = (from: Duration(seconds: 1), to: Duration(seconds: 60));

Duration _ms(int ms) => Duration(milliseconds: ms);

class _Host extends ConsumerStatefulWidget {
  const _Host(this.onClock);
  final void Function(LyricClock) onClock;

  @override
  ConsumerState<_Host> createState() => _HostState();
}

class _HostState extends ConsumerState<_Host> {
  late final LyricClock _clock = LyricClock(ref, entryId: 1);

  @override
  void initState() {
    super.initState();
    widget.onClock(_clock);
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}

void main() {
  late LyricPlayback playback;
  late LyricClock clock;

  /// A clock playing at [at], its range running.
  Future<void> open(
    WidgetTester tester, {
    int at = 2000,
    double speed = 1,
    int lag = 0,
  }) async {
    playback = LyricPlayback(lag: _ms(lag));
    addTearDown(playback.dispose);
    playback.playing.value = true;
    playback.speed.value = speed;
    await tester.pumpWidget(
      ProviderScope(
        overrides: playback.overrides,
        child: _Host((c) => clock = c),
      ),
    );
    playback.report(at);
    await tester.pump();
    clock.watch(_range);
    await tester.pump();
  }

  /// Time enough for [ticks] of the clock, 33 ms each.
  Future<void> run(WidgetTester tester, int ticks) async {
    for (var i = 0; i < ticks; i++) {
      await tester.pump(_ms(33));
    }
  }

  for (final speed in [1.0, 1.5]) {
    testWidgets('runs on between reports at ${speed}x', (tester) async {
      await open(tester, speed: speed);
      await run(tester, 12);
      expect(clock.value, _ms(2000 + (396 * speed).round()));
    });
  }

  testWidgets('a report a little behind never takes it back', (tester) async {
    await open(tester);
    await run(tester, 15);
    playback.report(2400);
    await tester.pump();
    expect(clock.value, _ms(2495));
    await run(tester, 6);
    // A fifth of the 95 ms is taken off: 2476 + 198.
    expect(clock.value, _ms(2674));
  });

  for (final off in [-5000, 5000]) {
    testWidgets('a report $off ms off is taken at once', (tester) async {
      await open(tester, at: 10000);
      await run(tester, 6);
      playback.report(10200 + off);
      await tester.pump();
      expect(clock.value, _ms(10200 + off));
    });
  }

  testWidgets('the same position again keeps it running', (tester) async {
    await open(tester);
    await run(tester, 15);
    // Something else of the report changed, so it is published again.
    playback.position.value = const PlaybackPosition(
      entryId: 1,
      position: Duration(seconds: 2),
    );
    await tester.pump();
    await run(tester, 3);
    expect(clock.value, _ms(2594));
  });

  testWidgets('another entry is ignored', (tester) async {
    await open(tester);
    playback.report(30000, entryId: 2);
    await tester.pump();
    expect(clock.value, _ms(2000));
  });

  testWidgets('with no report it stops a second ahead', (tester) async {
    await open(tester);
    await run(tester, 91);
    expect(clock.value, _ms(3000));
  });

  final stops = <String, void Function()>{
    'paused': () => playback.playing.value = false,
    'loading': () => playback.loading.value = LoadingKind.stalled,
    'past the last word': () => clock.watch((from: _ms(0), to: _ms(1500))),
    'long before the first word': () =>
        clock.watch((from: _ms(9000), to: _ms(9500))),
    'no range': () => clock.watch(null),
  };
  for (final MapEntry(key: name, value: stop) in stops.entries) {
    testWidgets('it stops when $name', (tester) async {
      await open(tester);
      expect(clock.running, isTrue);
      stop();
      await tester.pump();
      await tester.pump(_ms(100));
      expect(clock.running, isFalse);
    });
  }

  testWidgets('a seek back past the last word starts it again', (tester) async {
    await open(tester, at: 61000);
    expect(clock.running, isFalse);
    playback.report(2000);
    await tester.pump();
    playback.report(2200);
    await tester.pump();
    await run(tester, 6);
    expect(clock.value, _ms(2398));
  });

  testWidgets('after a seek it waits for the song to move', (tester) async {
    await open(tester, at: 20000);
    playback.report(5000);
    await tester.pump();
    await run(tester, 15);
    expect(clock.value, _ms(5000));
    expect(clock.running, isFalse);
    playback.report(5100);
    await tester.pump();
    expect(clock.value, _ms(5100));
    await run(tester, 6);
    expect(clock.value, _ms(5298));
  });

  testWidgets('after play is pressed it waits for the song to move', (
    tester,
  ) async {
    await open(tester);
    playback.playing.value = false;
    await tester.pump();
    playback.playing.value = true;
    await tester.pump();
    await run(tester, 15);
    expect(clock.value, _ms(2000));
    playback.report(2100);
    await tester.pump();
    await run(tester, 6);
    expect(clock.value, _ms(2298));
  });

  final pauses = <String, (void Function(), void Function())>{
    'play is pressed': (
      () => playback.playing.value = false,
      () => playback.playing.value = true,
    ),
    'loading ends': (
      () => playback.loading.value = LoadingKind.stalled,
      () => playback.loading.value = LoadingKind.none,
    ),
  };
  for (final MapEntry(key: name, value: (stop, resume)) in pauses.entries) {
    testWidgets('a report a little behind after $name takes nothing back', (
      tester,
    ) async {
      await open(tester);
      await run(tester, 6);
      stop();
      await tester.pump();
      resume();
      await tester.pump();
      playback.report(2050);
      await tester.pump();
      expect(clock.value, _ms(2198));
      // It runs on once the song has caught up.
      await run(tester, 9);
      expect(clock.value, _ms(2347));
    });
  }

  testWidgets(
    'a report a little behind past the last word takes nothing back',
    (tester) async {
      await open(tester);
      clock.watch((from: _ms(1000), to: _ms(2310)));
      await run(tester, 12);
      expect(clock.running, isFalse);
      playback.report(2250);
      await tester.pump();
      expect(clock.value, _ms(2330));
      expect(clock.running, isFalse);
    },
  );

  testWidgets('it stands after loading until a report shows the song moving', (
    tester,
  ) async {
    await open(tester);
    playback.loading.value = LoadingKind.stalled;
    await tester.pump();
    playback.loading.value = LoadingKind.none;
    await tester.pump();
    await run(tester, 15);
    expect(clock.value, _ms(2000));
  });

  testWidgets('a second seek does not let it run ahead', (tester) async {
    await open(tester, at: 20000);
    playback.report(5000);
    await tester.pump();
    playback.report(8000);
    await tester.pump();
    await run(tester, 15);
    expect(clock.value, _ms(8000));
  });

  testWidgets('a late tick counts 100 ms at most', (tester) async {
    await open(tester);
    // The isolate is busy: time passes and no timer fires.
    (tester.binding as AutomatedTestWidgetsFlutterBinding).elapseBlocking(
      _ms(700),
    );
    await tester.pump(_ms(1));
    expect(clock.value, _ms(2100));
  });

  testWidgets('it moves 31 times a second at most', (tester) async {
    await open(tester);
    var moves = 0;
    clock.addListener(() => moves++);
    // A second of 60 Hz frames; a report brings no move of its own.
    for (var i = 1; i <= 60; i++) {
      if (i % 12 == 0) playback.report(2000 + i * 16);
      await tester.pump(_ms(16));
    }
    expect(moves, inInclusiveRange(20, 31));
  });

  testWidgets('it keeps up with the song when reports fall between its ticks', (
    tester,
  ) async {
    await open(tester);
    var behind = 0;
    for (var ms = 5; ms <= 4000; ms += 5) {
      await tester.pump(_ms(5));
      if (ms % 205 == 0) playback.report(2000 + ms);
      if (ms > 2000) behind += 2000 + ms - clock.value.inMilliseconds;
    }
    // Half a tick on average, as it moves once a tick.
    expect(behind / 400, inInclusiveRange(0, 33));
  });

  for (final speed in [1.0, 1.5]) {
    testWidgets('it stays the output lag behind at ${speed}x', (tester) async {
      await open(tester, speed: speed, lag: 120);
      var behind = 0;
      for (var ms = 5; ms <= 8000; ms += 5) {
        await tester.pump(_ms(5));
        final song = 2000 + (ms * speed).round();
        if (ms % 200 == 0) playback.report(song);
        if (ms > 6000) behind += song - clock.value.inMilliseconds;
      }
      // The lag in track time, and up to a tick as it moves once a tick.
      expect(behind / 400, inInclusiveRange(120 * speed, 153 * speed));
    });
  }

  testWidgets('with a lag, a seek back waits for the sound to move', (
    tester,
  ) async {
    await open(tester, at: 20000, lag: 120);
    playback.report(5000);
    await tester.pump();
    expect(clock.value, _ms(5000));
    playback.report(5100);
    await tester.pump();
    await run(tester, 6);
    expect(clock.value, _ms(5000));
    expect(clock.running, isFalse);
    playback.report(5200);
    await tester.pump();
    await run(tester, 6);
    expect(clock.value, _ms(5278));
  });

  for (final MapEntry(key: name, value: (stop, resume)) in pauses.entries) {
    testWidgets('with a lag, after $name it waits for the sound to move', (
      tester,
    ) async {
      await open(tester, lag: 120);
      await run(tester, 6);
      stop();
      await tester.pump();
      resume();
      await tester.pump();
      playback.report(2100);
      await tester.pump();
      await run(tester, 6);
      expect(clock.value, _ms(2198));
      expect(clock.running, isFalse);
      // 2130 is heard: behind what is shown, which is kept until it catches up.
      playback.report(2250);
      await tester.pump();
      expect(clock.value, _ms(2198));
      await run(tester, 9);
      expect(clock.value, _ms(2427));
    });
  }

  testWidgets('it stops while the app is hidden', (tester) async {
    await open(tester);
    Future<void> turn(AppLifecycleState state) async {
      tester.binding.handleAppLifecycleStateChanged(state);
      await tester.pump(_ms(100));
    }

    await turn(AppLifecycleState.inactive);
    expect(clock.running, isTrue);
    await turn(AppLifecycleState.hidden);
    expect(clock.running, isFalse);
    await turn(AppLifecycleState.paused);
    final at = clock.value;
    await turn(AppLifecycleState.hidden);
    await turn(AppLifecycleState.inactive);
    expect(clock.running, isTrue);
    expect(clock.value, greaterThan(at));
    await turn(AppLifecycleState.resumed);
  });
}
