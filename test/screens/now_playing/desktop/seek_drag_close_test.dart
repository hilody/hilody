import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/domain/audio_engine.dart';
import 'package:kanaru/src/playback/state/now_playing_panel.dart';
import 'package:kanaru/src/playback/state/playback_scrub_provider.dart';
import 'package:kanaru/src/screens/now_playing/ui/desktop/desktop_now_playing.dart';
import 'package:kanaru/src/screens/now_playing/ui/desktop/desktop_track_column.dart';
import 'package:kanaru_ui/kanaru_ui.dart' show KWaveformSeekBar;

import '../../../shell/support/desktop_now_playing_host.dart';
import '../../../support/async_settle.dart';

/// Now Playing open on a playing song, the pointer down and moved on the seek
/// bar of the track column.
Future<(DesktopHost, TestGesture)> _dragging(WidgetTester tester) async {
  final host = await pumpDesktopShell(tester);
  host.h.engine.emit(
    EngineLoaded(host.h.loadedToken, const Duration(seconds: 240)),
  );
  host.container.read(nowPlayingPanelProvider.notifier).open();
  await tester.pump();
  await settleSlide(tester);
  await settleIo(tester);
  final bar = tester.getRect(
    find.descendant(
      of: find.byType(DesktopTrackColumn),
      matching: find.byType(KWaveformSeekBar),
    ),
  );
  final g = await tester.startGesture(
    Offset(bar.left + 40, bar.center.dy),
    kind: PointerDeviceKind.mouse,
  );
  await g.moveTo(Offset(bar.left + 120, bar.center.dy));
  await tester.pump();
  expect(host.container.read(playbackScrubProvider), isNotNull);
  return (host, g);
}

/// Pointer down on the bar and held still long enough to count as a hold.
Future<TestGesture> _holding(WidgetTester tester, DesktopHost host) async {
  host.h.engine.emit(
    EngineLoaded(host.h.loadedToken, const Duration(seconds: 240)),
  );
  host.container.read(nowPlayingPanelProvider.notifier).open();
  await tester.pump();
  await settleSlide(tester);
  await settleIo(tester);
  final bar = tester.getRect(
    find.descendant(
      of: find.byType(DesktopTrackColumn),
      matching: find.byType(KWaveformSeekBar),
    ),
  );
  final g = await tester.startGesture(
    Offset(bar.left + 40, bar.center.dy),
    kind: PointerDeviceKind.mouse,
  );
  await tester.pump(const Duration(milliseconds: 600));
  expect(host.container.read(playbackScrubProvider), isNotNull);
  return g;
}

void main() {
  testWidgets('closing Now Playing with Esc during a hold on the seek bar '
      'ends the scrub without an error', (tester) async {
    final host = await pumpDesktopShell(tester);
    final g = await _holding(tester, host);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await settleSlide(tester);
    expect(find.byType(DesktopNowPlaying), findsNothing);
    expect(tester.takeException(), isNull);
    expect(host.container.read(playbackScrubProvider), isNull);
    await g.up();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('the queue becoming empty during a hold on the seek bar ends '
      'the scrub without an error', (tester) async {
    final host = await pumpDesktopShell(tester);
    final g = await _holding(tester, host);
    await host.run(tester, host.h.c.clearQueue);
    await tester.pump();
    await settleSlide(tester);
    expect(tester.takeException(), isNull);
    expect(host.container.read(playbackScrubProvider), isNull);
    await g.up();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('closing Now Playing with Esc during a seek drag ends the scrub '
      'without an error', (tester) async {
    final (host, g) = await _dragging(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await settleSlide(tester);
    expect(find.byType(DesktopNowPlaying), findsNothing);
    expect(tester.takeException(), isNull);
    expect(host.container.read(playbackScrubProvider), isNull);
    await g.up();
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(host.container.read(playbackScrubProvider), isNull);
  });

  testWidgets('the queue becoming empty during a seek drag ends the scrub '
      'without an error', (tester) async {
    final (host, g) = await _dragging(tester);
    await host.run(tester, host.h.c.clearQueue);
    await tester.pump();
    await settleSlide(tester);
    expect(tester.takeException(), isNull);
    expect(host.container.read(playbackScrubProvider), isNull);
    await g.up();
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(host.container.read(playbackScrubProvider), isNull);
  });
}
