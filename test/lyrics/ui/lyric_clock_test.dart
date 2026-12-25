import 'package:flutter/scheduler.dart';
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

class _HostState extends ConsumerState<_Host>
    with SingleTickerProviderStateMixin {
  late final LyricClock _clock = LyricClock(ref, this, entryId: 1);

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
  }) async {
    playback = LyricPlayback();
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

  /// Frames of 100 ms, the longest step the clock takes.
  Future<void> run(WidgetTester tester, int ms) async {
    for (var t = 0; t < ms; t += 100) {
      await tester.pump(_ms(100));
    }
  }

  bool scheduled() => SchedulerBinding.instance.transientCallbackCount > 0;

  for (final speed in [1.0, 1.5]) {
    testWidgets('runs on between reports at ${speed}x', (tester) async {
      await open(tester, speed: speed);
      await run(tester, 400);
      expect(clock.value, _ms(2000 + (400 * speed).round()));
    });
  }

  testWidgets('a report a little behind never takes it back', (tester) async {
    await open(tester);
    await run(tester, 500);
    playback.report(2400);
    await tester.pump();
    expect(clock.value, _ms(2500));
    await run(tester, 200);
    // A fifth of the 100 ms is taken off: 2480 + 200.
    expect(clock.value, _ms(2680));
  });

  for (final off in [-5000, 5000]) {
    testWidgets('a report $off ms off is taken at once', (tester) async {
      await open(tester, at: 10000);
      await run(tester, 200);
      playback.report(10200 + off);
      await tester.pump();
      expect(clock.value, _ms(10200 + off));
    });
  }

  testWidgets('the same position again keeps it running', (tester) async {
    await open(tester);
    await run(tester, 500);
    // Something else of the report changed, so it is published again.
    playback.position.value = const PlaybackPosition(
      entryId: 1,
      position: Duration(seconds: 2),
    );
    await tester.pump();
    await run(tester, 100);
    expect(clock.value, _ms(2600));
  });

  testWidgets('another entry is ignored', (tester) async {
    await open(tester);
    playback.report(30000, entryId: 2);
    await tester.pump();
    expect(clock.value, _ms(2000));
  });

  testWidgets('with no report it stops a second ahead', (tester) async {
    await open(tester);
    await run(tester, 3000);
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
    testWidgets('no frame is scheduled when $name', (tester) async {
      await open(tester);
      expect(scheduled(), isTrue);
      stop();
      await tester.pump();
      await tester.pump(_ms(100));
      expect(scheduled(), isFalse);
    });
  }

  testWidgets('a seek back past the last word starts it again', (tester) async {
    await open(tester, at: 61000);
    expect(scheduled(), isFalse);
    playback.report(2000);
    await tester.pump();
    playback.report(2200);
    await tester.pump();
    await run(tester, 200);
    expect(clock.value, _ms(2400));
  });

  testWidgets('after a seek it waits for the song to move', (tester) async {
    await open(tester, at: 20000);
    playback.report(5000);
    await tester.pump();
    await run(tester, 500);
    expect(clock.value, _ms(5000));
    expect(scheduled(), isFalse);
    playback.report(5100);
    await tester.pump();
    expect(clock.value, _ms(5100));
    await run(tester, 200);
    expect(clock.value, _ms(5300));
  });

  testWidgets('after play is pressed it waits for the song to move', (
    tester,
  ) async {
    await open(tester);
    playback.playing.value = false;
    await tester.pump();
    playback.playing.value = true;
    await tester.pump();
    await run(tester, 500);
    expect(clock.value, _ms(2000));
    playback.report(2100);
    await tester.pump();
    await run(tester, 200);
    expect(clock.value, _ms(2300));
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
      await run(tester, 200);
      stop();
      await tester.pump();
      resume();
      await tester.pump();
      playback.report(2050);
      await tester.pump();
      expect(clock.value, _ms(2200));
      // It runs on once the song has caught up.
      await run(tester, 300);
      expect(clock.value, _ms(2350));
    });
  }

  testWidgets(
    'a report a little behind past the last word takes nothing back',
    (tester) async {
      await open(tester);
      clock.watch((from: _ms(1000), to: _ms(2300)));
      await run(tester, 400);
      expect(scheduled(), isFalse);
      playback.report(2250);
      await tester.pump();
      expect(clock.value, _ms(2300));
      expect(scheduled(), isFalse);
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
    await run(tester, 500);
    expect(clock.value, _ms(2000));
  });

  testWidgets('a second seek does not let it run ahead', (tester) async {
    await open(tester, at: 20000);
    playback.report(5000);
    await tester.pump();
    playback.report(8000);
    await tester.pump();
    await run(tester, 500);
    expect(clock.value, _ms(8000));
  });

  testWidgets('the frame after a long mute counts 100 ms at most', (
    tester,
  ) async {
    await open(tester);
    await tester.pump(_ms(700));
    expect(clock.value, _ms(2100));
  });
}
