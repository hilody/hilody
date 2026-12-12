import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/lyrics/ui/lyrics_body.dart';
import 'package:kanaru/src/playback/state/now_playing_panel.dart';
import 'package:kanaru/src/playback/state/playback_scrub_provider.dart';
import 'package:kanaru/src/playback/domain/audio_engine.dart';
import 'package:kanaru/src/playback/ui/play_pause_button.dart';
import 'package:kanaru/src/playback/ui/playback_time_label.dart';
import 'package:kanaru/src/playback/ui/transport_buttons.dart'
    show RepeatButton;
import 'package:kanaru/src/playback/ui/track_cover.dart';
import 'package:kanaru/src/screens/now_playing/state/desktop_view.dart';
import 'package:kanaru/src/screens/now_playing/ui/desktop/desktop_lyrics_strip.dart';
import 'package:kanaru/src/screens/now_playing/ui/desktop/desktop_now_playing_body.dart';
import 'package:kanaru/src/screens/now_playing/ui/desktop/desktop_track_column.dart';
import 'package:kanaru/src/screens/now_playing/ui/now_playing_seek_slot.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shell/support/desktop_now_playing_host.dart';
import '../../../support/async_settle.dart';
import '../../../support/icon_button_finders.dart';

Future<DesktopHost> _open(
  WidgetTester tester, {
  Size size = const Size(1280, 800),
  bool withChat = false,
  bool play = true,
}) async {
  final host = await pumpDesktopShell(
    tester,
    size: size,
    withChat: withChat,
    play: false,
  );
  if (play) {
    await host.run(tester, () async {
      await host.h.play();
      await host.h.c.pause();
      host.h.engine.emit(
        EngineLoaded(host.h.loadedToken, const Duration(seconds: 240)),
      );
    });
  }
  host.container.read(nowPlayingPanelProvider.notifier).open();
  await tester.pump();
  await settleSlide(tester);
  await settleIo(tester);
  return host;
}

Future<void> _v(WidgetTester tester, {int ms = 400}) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
  await tester.pump();
  await tester.pump(Duration(milliseconds: ms));
}

NowPlayingViewMode _mode(DesktopHost host) =>
    host.container.read(nowPlayingViewModeProvider);

double _headerOpacity(WidgetTester tester) => tester
    .widget<AnimatedOpacity>(
      find
          .ancestor(
            of: byIconButton('Minimise'),
            matching: find.byType(AnimatedOpacity),
          )
          .first,
    )
    .opacity;

/// Width of the seek slot of the view on screen.
double _seekWidth(WidgetTester tester) =>
    tester.getSize(find.byType(NowPlayingSeekSlot)).width;

Finder _bar() => find.byType(KWaveformSeekBar);

void main() {
  test('the modes go split, lyrics only, cover only, split', () {
    expect(NowPlayingViewMode.split.next, NowPlayingViewMode.lyricsOnly);
    expect(NowPlayingViewMode.lyricsOnly.next, NowPlayingViewMode.coverOnly);
    expect(NowPlayingViewMode.coverOnly.next, NowPlayingViewMode.split);
  });

  test('a new container starts in the split view', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final other = ProviderContainer();
    addTearDown(other.dispose);
    expect(c.read(nowPlayingViewModeProvider), NowPlayingViewMode.split);
    c.read(nowPlayingViewModeProvider.notifier).cycle();
    expect(other.read(nowPlayingViewModeProvider), NowPlayingViewMode.split);
  });

  for (final width in [1200.0, 1280.0, 1920.0]) {
    testWidgets('the seek band is one length in all views at $width', (
      tester,
    ) async {
      await _open(tester, size: Size(width, 900));
      final body = tester.getSize(find.byType(DesktopNowPlayingBody)).width;
      final expected = splitSeekWidth(body);
      expect(_seekWidth(tester), closeTo(expected, 0.01));
      await _v(tester);
      expect(_seekWidth(tester), closeTo(expected, 0.01));
      await _v(tester);
      expect(_seekWidth(tester), closeTo(expected, 0.01));
      // The time row and the transport row have it too.
      expect(
        tester.getSize(find.byType(KTimeRow)).width,
        closeTo(expected, 0.01),
      );
      expect(
        tester.getSize(find.byType(KTransportRow)).width,
        closeTo(expected, 0.01),
      );
    });
  }

  for (final size in [const Size(1920, 1080), const Size(2560, 1440)]) {
    testWidgets('cover only at $size: a square cover, no 500 cap', (
      tester,
    ) async {
      await _open(tester, size: size);
      await _v(tester);
      await _v(tester);
      final cover = tester.getSize(
        find.descendant(
          of: find.byType(DesktopTrackColumn),
          matching: find.byType(TrackCover),
        ),
      );
      expect(cover.width, cover.height);
      expect(cover.width, greaterThan(500));
      // The cover is what the column's height leaves after the fixed reserve
      // and the 16 dp above and below.
      final column = tester.getRect(find.byType(DesktopTrackColumn));
      final reserve = splitReserveIn(
        tester.element(find.byType(DesktopTrackColumn)),
        titleStyle: desktopTitleStyle(
          tester.element(find.byType(DesktopTrackColumn)),
        ),
        lineStyle: desktopLineStyle(
          tester.element(find.byType(DesktopTrackColumn)),
        ),
        seekHeight: nowPlayingSeekSlotHeight,
      );
      expect(cover.height, closeTo(column.height - reserve - 32, 1));
      expect(cover.width, lessThanOrEqualTo(size.width - 64));
    });
  }

  for (final mode in [1, 2]) {
    testWidgets('chat open (780) at 200 % text: no overflow, view $mode', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _open(tester, size: const Size(1200, 800), withChat: true);
      for (var i = 0; i < mode; i++) {
        await _v(tester);
      }
      expect(tester.takeException(), isNull);
      if (mode == 1) {
        final strip = tester.getRect(find.byType(KNowPlayingStrip));
        final slot = tester.getRect(find.byType(NowPlayingSeekSlot));
        expect(slot.width, greaterThanOrEqualTo(160));
        expect(slot.right, lessThan(strip.right));
        // The times and the controls are whole: all there, none under another.
        final times = find.descendant(
          of: find.byType(KNowPlayingStrip),
          matching: find.byType(PlaybackTimeLabel),
        );
        expect(times, findsNWidgets(2));
        final repeat = find.descendant(
          of: find.byType(KNowPlayingStrip),
          matching: find.byType(RepeatButton),
        );
        expect(repeat, findsOneWidget);
        final rects = [
          tester.getRect(times.first),
          slot,
          tester.getRect(times.last),
          tester.getRect(repeat),
        ];
        for (final r in rects) {
          expect(
            strip.contains(r.topLeft) && strip.contains(r.bottomRight),
            isTrue,
            reason: '$r inside $strip',
          );
        }
        for (var i = 0; i < rects.length; i++) {
          for (var j = i + 1; j < rects.length; j++) {
            expect(
              rects[i].overlaps(rects[j]),
              isFalse,
              reason: '${rects[i]} over ${rects[j]}',
            );
          }
        }
      }
    });
  }

  testWidgets('the lyrics end above the strip, which stays when it hides', (
    tester,
  ) async {
    await _open(tester);
    await _v(tester);
    double gap() =>
        tester.getTopLeft(find.byType(KNowPlayingStrip)).dy -
        tester.getBottomLeft(find.byType(LyricsBody)).dy;
    expect(gap(), closeTo(0, 0.5));
    // The strip fades with the header; the lyrics do not move.
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(milliseconds: 300));
    expect(_headerOpacity(tester), 0);
    expect(gap(), closeTo(0, 0.5));
  });

  group('a held pointer', () {
    testWidgets('V and the button do nothing during a drag, work after it', (
      tester,
    ) async {
      final host = await _open(tester);
      final bar = tester.getRect(_bar());
      final g = await tester.startGesture(
        Offset(bar.left + 40, bar.center.dy),
        kind: PointerDeviceKind.mouse,
      );
      await g.moveBy(const Offset(40, 0));
      await tester.pump();
      await _v(tester);
      expect(_mode(host), NowPlayingViewMode.split);
      await tester.tap(byIconButton('Lyrics only (V)'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(_mode(host), NowPlayingViewMode.split);
      await tester.runAsync(() async {
        await g.up();
        await host.h.settle();
      });
      await tester.pump();
      await _v(tester);
      expect(_mode(host), NowPlayingViewMode.lyricsOnly);
    });

    testWidgets('a drag out of the column keeps the header until the end', (
      tester,
    ) async {
      await _open(tester);
      final bar = tester.getRect(_bar());
      final g = await tester.startGesture(
        Offset(bar.left + 40, bar.center.dy),
        kind: PointerDeviceKind.mouse,
      );
      // Into the lyrics, away from the column and the header, and far enough
      // above the bar that the release cancels the seek.
      await g.moveTo(Offset(1270, bar.center.dy - 200));
      await tester.pump();
      await tester.pump(const Duration(seconds: 6));
      expect(_headerOpacity(tester), 1);
      // Not inside runAsync: the hide timer must be a fake-async one (and a
      // cancelled release starts no player command).
      await g.up();
      await tester.pump(const Duration(seconds: 4));
      await tester.pump(const Duration(milliseconds: 300));
      expect(_headerOpacity(tester), 0);
    });

    testWidgets('a cancelled pointer lets go too', (tester) async {
      final host = await _open(tester);
      final bar = tester.getRect(_bar());
      final g = await tester.startGesture(
        Offset(bar.left + 40, bar.center.dy),
        kind: PointerDeviceKind.mouse,
      );
      await g.moveBy(const Offset(20, 0));
      await tester.pump();
      await g.cancel();
      await tester.pump();
      await _v(tester);
      expect(_mode(host), NowPlayingViewMode.lyricsOnly);
    });

    testWidgets('a drag begun on the new bar inside the 300 ms cross-fade', (
      tester,
    ) async {
      final host = await _open(tester);
      await _v(tester, ms: 100);
      final strip = find.byType(DesktopLyricsStrip);
      final bar = tester.getRect(find.descendant(of: strip, matching: _bar()));
      final g = await tester.startGesture(
        Offset(bar.left + 80, bar.center.dy),
        kind: PointerDeviceKind.mouse,
      );
      await g.moveBy(const Offset(60, 0));
      await tester.pump();
      expect(host.container.read(playbackScrubProvider), isNotNull);
      // The outgoing body is disposed in the middle of the drag.
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(DesktopTrackColumn), findsNothing);
      final scrub = host.container.read(playbackScrubProvider);
      expect(scrub, isNotNull, reason: 'the old bar must not end it');
      await g.moveBy(const Offset(20, 0));
      await tester.pump();
      expect(
        host.container.read(playbackScrubProvider)!.at,
        greaterThan(scrub!.at),
      );
      await tester.runAsync(() async {
        await g.up();
        await host.h.settle();
      });
      await tester.pump();
    });
  });

  group('cover only pins the block, not the empty sides', () {
    testWidgets('the header hides with the mouse beside the cover', (
      tester,
    ) async {
      await _open(tester, size: const Size(1920, 1080));
      await _v(tester);
      await _v(tester);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(60, 540));
      await mouse.moveTo(const Offset(62, 540));
      await tester.pump(const Duration(seconds: 4));
      await tester.pump(const Duration(milliseconds: 300));
      expect(_headerOpacity(tester), 0);
      await mouse.removePointer();
    });

    testWidgets('the mouse resting on Play keeps it', (tester) async {
      await _open(tester, size: const Size(1920, 1080));
      await _v(tester);
      await _v(tester);
      final play = tester.getCenter(
        find.descendant(
          of: find.byType(KTransportRow),
          matching: find.byType(PlayPauseButton),
        ),
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: play);
      await mouse.moveTo(play + const Offset(1, 0));
      await tester.pump(const Duration(seconds: 6));
      expect(_headerOpacity(tester), 1);
      await mouse.removePointer();
    });
  });
}
