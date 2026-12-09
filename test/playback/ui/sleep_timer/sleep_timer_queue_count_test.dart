import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/domain/repeat_mode.dart';
import 'package:kanaru/src/playback/state/queue_view_provider.dart';
import 'package:kanaru/src/playback/state/sleep_estimates.dart';
import 'package:kanaru/src/playback/state/sleep_timer_provider.dart';
import 'package:kanaru/src/playback/ui/sleep_timer/sleep_timer_entries.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart' hide RepeatMode;

import '../../support/ui_host.dart';
import 'sleep_timer_modal_host.dart';

/// The real queue and player (six songs), a timer that only keeps its state:
/// the number must follow the queue by itself.
Future<UiHost> _pump(WidgetTester tester, {bool play = true}) => pumpWithPlayer(
  tester,
  const Row(
    children: [
      SleepTimerDesktopEntry(),
      SizedBox(width: 160, child: SleepTimerTile()),
    ],
  ),
  play: play,
  size: const Size(1300, 800),
  overrides: [sleepTimerProvider.overrideWith(FakeSleepTimer.new)],
);

FakeSleepTimer _timer(UiHost host) =>
    host.container.read(sleepTimerProvider.notifier) as FakeSleepTimer;

Future<void> _startQueue(WidgetTester tester, UiHost host) async {
  _timer(host).set(runningEndOf(SleepTimerMode.endOfQueue));
  await host.run(tester, () async {});
}

String _pill(WidgetTester tester) =>
    tester.widget<KPill>(find.byType(KPill)).label;
String _tile(WidgetTester tester) =>
    tester.widget<KActionTile>(find.byType(KActionTile)).caption!;

void main() {
  testWidgets('tile and pill show the songs left, and follow the queue', (
    tester,
  ) async {
    final host = await _pump(tester);
    await _startQueue(tester, host);
    expect(_tile(tester), '6 tracks');
    expect(_pill(tester), _tile(tester));

    await host.run(tester, host.h.c.next);
    expect(_tile(tester), '5 tracks');
    expect(_pill(tester), '5 tracks');

    await host.run(tester, () => host.h.c.enqueue([host.h.tracks[0]]));
    expect(_tile(tester), '6 tracks');
  });

  testWidgets('shuffle off puts the loaded song back at its own place, and the '
      'count follows', (tester) async {
    final host = await _pump(tester);
    await _startQueue(tester, host);
    await host.run(tester, () => host.h.c.setShuffle(true));
    await host.run(tester, host.h.c.next);
    await host.run(tester, host.h.c.next);
    expect(_tile(tester), '4 tracks');
    await host.run(tester, () => host.h.c.setShuffle(false));
    expect(_tile(tester), '2 tracks');
    expect(_pill(tester), _tile(tester));
  });

  testWidgets('the last song reads "1 track"', (tester) async {
    final host = await _pump(tester);
    await _startQueue(tester, host);
    for (var i = 0; i < 5; i++) {
      await host.run(tester, host.h.c.next);
    }
    expect(_tile(tester), '1 track');
    expect(_pill(tester), '1 track');
  });

  testWidgets('repeat one: the end-of-queue word, back with the count when it '
      'goes off', (tester) async {
    final host = await _pump(tester);
    await _startQueue(tester, host);
    await host.run(tester, () => host.h.c.setRepeat(RepeatMode.one));
    expect(_tile(tester), 'Queue end');
    expect(_pill(tester), 'Queue end');
    await host.run(tester, () => host.h.c.setRepeat(RepeatMode.off));
    expect(_tile(tester), '6 tracks');
  });

  testWidgets('the real repeat-one provider follows the queue, and the bar '
      'time is held back only before the last song', (tester) async {
    final host = await _pump(tester);
    await _startQueue(tester, host);
    expect(host.container.read(queueRepeatsOneProvider), isFalse);
    await host.run(tester, () => host.h.c.setRepeat(RepeatMode.one));
    expect(host.container.read(queueRepeatsOneProvider), isTrue);
    final first = host.container.read(queueLeftProvider)!;
    expect(first.tracks, 6);
    expect(queueBarTime(first, repeatsOne: true), isNull);
    for (var i = 0; i < 5; i++) {
      await host.run(tester, host.h.c.next);
    }
    final last = host.container.read(queueLeftProvider)!;
    expect(last.tracks, 1);
    expect(queueBarTime(last, repeatsOne: true), last.time);
    await host.run(tester, () => host.h.c.setRepeat(RepeatMode.off));
    expect(host.container.read(queueRepeatsOneProvider), isFalse);
  });

  testWidgets('no count known: the end-of-queue word', (tester) async {
    final host = await _pump(tester, play: false);
    _timer(host).set(runningEndOf(SleepTimerMode.endOfQueue));
    await tester.pump();
    expect(host.container.read(queueEndShortProvider)?.left, isNull);
    expect(_tile(tester), 'Queue end');
  });

  testWidgets('semantics name the kind and add the number', (tester) async {
    final handle = tester.ensureSemantics();
    final host = await _pump(tester);
    await _startQueue(tester, host);
    expect(
      tester.getSemantics(find.byType(KActionTile)).label,
      'Sleep timer: end of the queue, 6 tracks left',
    );
    expect(
      tester.widget<KPill>(find.byType(KPill)).semanticLabel,
      'Sleep timer: end of the queue, 6 tracks left',
    );
    await host.run(tester, () => host.h.c.setRepeat(RepeatMode.one));
    expect(
      tester.widget<KActionTile>(find.byType(KActionTile)).semanticLabel,
      'Sleep timer: end of the queue',
    );
    handle.dispose();
  });

  testWidgets('a plain second tick does not rebuild the short value', (
    tester,
  ) async {
    // The dialog's figure carries a time that changes every second.
    final seconds = _Seconds.provider;
    final host = await pumpWithPlayer(
      tester,
      const SleepTimerTile(),
      overrides: [
        sleepTimerProvider.overrideWith(FakeSleepTimer.new),
        queueLeftProvider.overrideWith((ref) {
          final view = ref.watch(queueViewProvider).value;
          if (view?.current == null) return null;
          return (
            tracks: view!.length - view.current!,
            time: Duration(seconds: ref.watch(seconds)),
          );
        }),
      ],
    );
    await _startQueue(tester, host);
    var left = 0;
    var short = 0;
    host.container.listen(queueLeftProvider, (_, _) => left++);
    host.container.listen(queueEndShortProvider, (_, _) => short++);
    for (var i = 0; i < 3; i++) {
      host.container.read(seconds.notifier).tick();
      await tester.pump();
    }
    expect(left, 3);
    expect(short, 0);
    expect(_tile(tester), '6 tracks');
    await host.run(tester, host.h.c.next);
    expect(short, 1);
  });
}

class _Seconds extends Notifier<int> {
  static final provider = NotifierProvider<_Seconds, int>(_Seconds.new);

  @override
  int build() => 0;

  void tick() => state++;
}
