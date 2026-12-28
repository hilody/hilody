import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/play_intent.dart';
import 'package:hilody/src/playback/ui/play_pause_button.dart';
import 'package:hilody/src/shell/ui/player_bar.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../playback/support/ui_host.dart';

void main() {
  _ringOnScreen();
  for (final loading in [false, true]) {
    testWidgets('Tab reaches the play button, loading $loading', (
      tester,
    ) async {
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      addTearDown(
        () => FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.automatic,
      );
      final host = await pumpWithPlayer(
        tester,
        const Align(alignment: Alignment.bottomCenter, child: PlayerBar()),
        size: const Size(1280, 700),
      );
      if (loading) {
        host.h.engine.holdSound = true;
        await host.run(tester, host.h.play);
        await host.run(
          tester,
          () async =>
              host.h.loadingTicker.fireFor(const Duration(milliseconds: 500)),
        );
        expect(host.h.c.loadingNow.shown, true);
      }
      final stops = <String>[];
      for (var i = 0; i < 8; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        final ctx = FocusManager.instance.primaryFocus?.context;
        if (ctx == null) continue;
        final onPlay = find
            .ancestor(
              of: find.byElementPredicate((e) => e == ctx),
              matching: find.byType(PlayPauseButton),
            )
            .evaluate()
            .isNotEmpty;
        stops.add(onPlay ? 'PLAY' : ctx.widget.runtimeType.toString());
        if (onPlay && loading) {
          final onSurface = Theme.of(ctx).colorScheme.onSurface;
          final ring = find.descendant(
            of: find.byType(KPlayButton),
            matching: find.byWidgetPredicate(
              (w) =>
                  w is DecoratedBox &&
                  w.decoration is BoxDecoration &&
                  (w.decoration as BoxDecoration).shape == BoxShape.circle &&
                  (w.decoration as BoxDecoration).border?.top.color ==
                      onSurface,
            ),
          );
          expect(
            ring,
            findsOneWidget,
            reason: 'ring on the focused play button',
          );
        }
      }
      expect(stops, contains('PLAY'));
      // Ends the hold of the loading shape and its timer.
      if (loading) await host.run(tester, host.h.c.pause);
    });
  }
}

/// The focus ring as it lands on screen, not only as a widget: the bar is
/// rendered to an image and the pixel in the middle of the ring's 2 px stroke
/// (left of the disc, 3 px gap) is read back. A ring clipped by a parent,
/// painted under the disc or never built leaves that pixel the bar's colour.
void _ringOnScreen() {
  final shot = GlobalKey();

  Future<UiHost> pausedOnQueue(WidgetTester tester) async {
    final host = await pumpWithPlayer(
      tester,
      Align(
        alignment: Alignment.bottomCenter,
        child: RepaintBoundary(key: shot, child: const PlayerBar()),
      ),
      size: const Size(1280, 700),
      play: false,
    );
    // A queued track, paused before it opened: Play has to open it again,
    // so the loading shape shows (the device check's state).
    host.h.engine.holdSound = true;
    await host.run(tester, host.h.play);
    await host.run(tester, host.h.c.pause);
    expect(host.h.c.loadingNow.shown, false);
    return host;
  }

  bool focusOnPlay() {
    final ctx = FocusManager.instance.primaryFocus?.context;
    return ctx != null &&
        find
            .ancestor(
              of: find.byElementPredicate((e) => e == ctx),
              matching: find.byType(KPlayButton),
            )
            .evaluate()
            .isNotEmpty;
  }

  Future<void> tabToPlay(WidgetTester tester) async {
    for (var i = 0; i < 8 && !focusOnPlay(); i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    expect(focusOnPlay(), isTrue);
  }

  Future<void> showLoading(WidgetTester tester, UiHost host) async {
    await host.run(
      tester,
      () async =>
          host.h.loadingTicker.fireFor(const Duration(milliseconds: 500)),
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(host.h.c.loadingNow.shown, true);
  }

  /// The colour in the middle of the ring's stroke, left of the button.
  Future<Color> ringPixel(WidgetTester tester) async {
    final button = tester.getRect(find.byType(KPlayButton));
    final origin = tester.getTopLeft(find.byKey(shot));
    final boundary =
        tester.renderObject(find.byKey(shot)) as RenderRepaintBoundary;
    final bytes = (await tester.runAsync(() async {
      final image = await boundary.toImage();
      final data = await image.toByteData();
      image.dispose();
      return data;
    }))!;
    final x = (button.left - origin.dx - 2).round();
    final y = (button.center.dy - origin.dy).round();
    final i = (y * boundary.size.width.round() + x) * 4;
    return Color.fromARGB(
      bytes.getUint8(i + 3),
      bytes.getUint8(i),
      bytes.getUint8(i + 1),
      bytes.getUint8(i + 2),
    );
  }

  Color onSurfaceOf(WidgetTester tester) =>
      Theme.of(tester.element(find.byType(PlayerBar))).colorScheme.onSurface;

  /// Near [want]: anti-aliasing and the bar's tint move a channel a little.
  Matcher near(Color want) => predicate<Color>(
    (c) =>
        (c.r - want.r).abs() < 0.12 &&
        (c.g - want.g).abs() < 0.12 &&
        (c.b - want.b).abs() < 0.12,
    'within 0.12 of $want',
  );

  /// Sets the highlight strategy for one test and puts `automatic` back.
  void useHighlight(FocusHighlightStrategy strategy) {
    FocusManager.instance.highlightStrategy = strategy;
    addTearDown(
      () => FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.automatic,
    );
  }

  testWidgets('Tab to play, Space opens the track: the ring is on screen', (
    tester,
  ) async {
    useHighlight(FocusHighlightStrategy.alwaysTraditional);
    final host = await pausedOnQueue(tester);
    final before = await ringPixel(tester);
    expect(before, isNot(near(onSurfaceOf(tester))));
    await tabToPlay(tester);
    // Idle and focused: the filled disc's own focus look, no ring.
    expect(await ringPixel(tester), before);
    await tester.runAsync(() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await host.h.settle();
    });
    await tester.pump();
    expect(host.h.c.intent, PlayIntent.playing);
    await showLoading(tester, host);
    expect(focusOnPlay(), isTrue, reason: 'Space keeps focus on play');
    expect(await ringPixel(tester), near(onSurfaceOf(tester)));
    await host.run(tester, host.h.c.pause);
  });

  testWidgets('a load that starts while play is focused shows the ring', (
    tester,
  ) async {
    useHighlight(FocusHighlightStrategy.alwaysTraditional);
    final host = await pausedOnQueue(tester);
    await tabToPlay(tester);
    // The next song opens from elsewhere (a row, a media key).
    await host.run(tester, () => host.h.play(start: 1));
    await showLoading(tester, host);
    expect(focusOnPlay(), isTrue);
    expect(await ringPixel(tester), near(onSurfaceOf(tester)));
    await host.run(tester, host.h.c.pause);
  });

  testWidgets('a mouse click on play shows no ring', (tester) async {
    useHighlight(FocusHighlightStrategy.automatic);
    final host = await pausedOnQueue(tester);
    final before = await ringPixel(tester);
    expect(before, isNot(near(onSurfaceOf(tester))));
    await tester.runAsync(() async {
      await tester.tap(find.byType(KPlayButton), kind: PointerDeviceKind.mouse);
      await host.h.settle();
    });
    await tester.pump();
    await showLoading(tester, host);
    // As Material: a click does not take keyboard focus, so no ring.
    expect(focusOnPlay(), isFalse);
    expect(await ringPixel(tester), before);
    await host.run(tester, host.h.c.pause);
  });
}
