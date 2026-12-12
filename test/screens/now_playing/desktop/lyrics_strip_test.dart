import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/state/now_playing_panel.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';
import 'package:kanaru/src/playback/ui/playback_time_label.dart';
import 'package:kanaru/src/playback/ui/track_cover.dart';
import 'package:kanaru/src/playback/ui/transport_buttons.dart'
    show NextButton, RepeatButton;
import 'package:kanaru/src/screens/now_playing/state/desktop_view.dart';
import 'package:kanaru/src/screens/now_playing/ui/desktop/desktop_lyrics_strip.dart';
import 'package:kanaru/src/screens/now_playing/ui/desktop/desktop_track_column.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shell/support/desktop_now_playing_host.dart';
import '../../../support/async_settle.dart';
import '../../../support/icon_button_finders.dart';
import '../../../support/semantics_labels.dart';

/// Opens Now Playing in the lyrics-only view.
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
    });
  }
  host.container.read(nowPlayingPanelProvider.notifier).open();
  await tester.pump();
  await settleSlide(tester);
  await settleIo(tester);
  host.container
      .read(nowPlayingViewModeProvider.notifier)
      .show(NowPlayingViewMode.lyricsOnly);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  return host;
}

NowPlayingViewMode _mode(DesktopHost host) =>
    host.container.read(nowPlayingViewModeProvider);

Future<void> _v(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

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

Future<void> _hide(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 4));
  await tester.pump(const Duration(milliseconds: 300));
}

final _strip = find.byType(DesktopLyricsStrip);
// The tooltip leaves the semantics to the button around it, which
// `byTooltip` (it reads the semantics tooltip) does not find.
final _cover = find.byWidgetPredicate(
  (w) => w is Tooltip && w.message == 'Back to split view',
);

void main() {
  testWidgets('the cover button has a label and goes back to the split view', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final host = await _open(tester);
    expect(_cover, findsOneWidget);
    expect(semanticsLabels(tester), contains('Back to split view'));
    // Focused, Enter presses it; the strip is gone afterwards.
    Focus.of(
      tester.element(
        find.descendant(of: _cover, matching: find.byType(TrackCover)),
      ),
    ).requestFocus();
    // One frame moves the focus, the next one tells the semantics.
    await tester.pump();
    await tester.pump();
    // One node: the focused one is the button and has the name.
    final focused = focusedSemantics(tester);
    expect(focused, hasLength(1));
    expect(focused.single.label, 'Back to split view');
    expect(focused.single.getSemanticsData().flagsCollection.isButton, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(_mode(host), NowPlayingViewMode.split);
    expect(find.byType(DesktopTrackColumn), findsOneWidget);
    // Keys still reach the screen after the focused strip is gone.
    await _v(tester);
    expect(_mode(host), NowPlayingViewMode.lyricsOnly);
    handle.dispose();
  });

  testWidgets('a click on the cover button goes back to the split view', (
    tester,
  ) async {
    final host = await _open(tester);
    await tester.tap(_cover);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(_mode(host), NowPlayingViewMode.split);
  });

  testWidgets('the strip has the title, the artist, times and five buttons', (
    tester,
  ) async {
    await _open(tester);
    expect(find.descendant(of: _strip, matching: find.text('T0')), findsOne);
    for (final tip in ['Previous', 'Next', 'Shuffle']) {
      expect(
        find.descendant(of: _strip, matching: byIconButton(tip)),
        findsOneWidget,
        reason: tip,
      );
    }
    expect(
      find.descendant(of: _strip, matching: find.byType(RepeatButton)),
      findsOneWidget,
    );
  });

  testWidgets('the Repeat menu opens upwards and holds the header', (
    tester,
  ) async {
    await _open(tester);
    final repeat = find.descendant(
      of: _strip,
      matching: find.byType(RepeatButton),
    );
    final button = tester.getRect(repeat);
    await tester.longPress(repeat);
    await tester.pumpAndSettle();
    final menu = tester.getRect(find.byType(SelectionRow).first);
    expect(menu.bottom, lessThan(button.top + 12));
    // Long after the usual stillness, the header and the strip are shown.
    await tester.pump(const Duration(seconds: 6));
    expect(_headerOpacity(tester), 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(SelectionRow), findsNothing);
    await _hide(tester);
    expect(_headerOpacity(tester), 0);
  });

  testWidgets('hidden, the strip is not clickable, focusable or read', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final host = await _open(tester);
    expect(semanticsLabels(tester), contains('Back to split view'));
    await _hide(tester);
    expect(_headerOpacity(tester), 0);
    expect(semanticsLabels(tester), isNot(contains('Back to split view')));
    await tester.tap(_cover, warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 400));
    expect(_mode(host), NowPlayingViewMode.lyricsOnly);
    // A pointer move shows it again, and it is back in semantics.
    final mouse = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(mouse.hover(const Offset(400, 300)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(semanticsLabels(tester), contains('Back to split view'));
    await _hide(tester);
    handle.dispose();
  });

  testWidgets('Tab walks the strip from left to right and stays in it', (
    tester,
  ) async {
    await _open(tester);
    Focus.of(
      tester.element(
        find.descendant(of: _cover, matching: find.byType(TrackCover)),
      ),
    ).requestFocus();
    await tester.pump();
    double focusedX() {
      final box =
          FocusManager.instance.primaryFocus!.context!.findRenderObject()!
              as RenderBox;
      return box.localToGlobal(box.size.center(Offset.zero)).dx;
    }

    final xs = [focusedX()];
    // Cover, seek bar, Shuffle, Previous, Play, Next, Repeat.
    for (var i = 0; i < 6; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      xs.add(focusedX());
    }
    expect(xs, [...xs]..sort());
    final strip = tester.getRect(_strip);
    expect(xs.last, lessThan(strip.right));
    expect(xs.last, greaterThan(strip.center.dx));
  });

  testWidgets('V with the focus on a button of the column keeps working', (
    tester,
  ) async {
    final host = await _open(tester);
    await _v(tester);
    await _v(tester);
    expect(_mode(host), NowPlayingViewMode.split);
    // The button inside the column holds the focus when the column leaves.
    Focus.of(
      tester.element(
        find
            .descendant(
              of: find.descendant(
                of: find.byType(DesktopTrackColumn),
                matching: find.byType(RepeatButton),
              ),
              matching: find.byType(Icon),
            )
            .first,
      ),
    ).requestFocus();
    await tester.pump();
    expect(
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<RepeatButton>(),
      isNotNull,
    );
    await _v(tester);
    expect(_mode(host), NowPlayingViewMode.lyricsOnly);
    // Nothing of the screen has the focus now unless it is taken back: the
    // next V must still arrive.
    await _v(tester);
    expect(_mode(host), NowPlayingViewMode.coverOnly);
  });

  testWidgets('without a song the strip is empty and V still cycles', (
    tester,
  ) async {
    final host = await _open(tester, play: false);
    expect(_cover, findsNothing);
    await _v(tester);
    await _v(tester);
    expect(_mode(host), NowPlayingViewMode.split);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced motion: the switch is at once', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final host = await _open(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.pump();
    await tester.pump();
    expect(_mode(host), NowPlayingViewMode.coverOnly);
    expect(find.byType(DesktopLyricsStrip), findsNothing);
    expect(find.byType(DesktopTrackColumn), findsOneWidget);
  });

  testWidgets('with the chat open the title is dropped, times stay', (
    tester,
  ) async {
    await _open(tester, withChat: true, size: const Size(1200, 800));
    expect(
      find.descendant(of: _strip, matching: find.text('T0')).hitTestable(),
      findsNothing,
    );
    expect(
      find.descendant(of: _strip, matching: find.byType(PlaybackTimeLabel)),
      findsNWidgets(2),
    );
    expect(
      find.descendant(of: _strip, matching: find.byType(RepeatButton)),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  group('with a real mouse', () {
    Future<TestGesture> mouse(WidgetTester tester, Offset at) async {
      final g = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await g.addPointer(location: at);
      await tester.pump();
      return g;
    }

    Future<void> click(WidgetTester tester, TestGesture g, Offset at) async {
      await g.moveTo(at);
      await tester.pump();
      await g.down(at);
      await g.up();
      await tester.pump();
    }

    testWidgets('a mode chosen from the Repeat menu leaves the chrome shown', (
      tester,
    ) async {
      final host = await _open(tester);
      final repeat = tester.getCenter(
        find.descendant(of: _strip, matching: find.byType(RepeatButton)),
      );
      final right = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await right.down(repeat);
      await right.up();
      await right.removePointer();
      final g = await mouse(tester, repeat);
      await tester.pumpAndSettle();
      final row = tester.getCenter(find.byType(SelectionRow).first);
      await g.moveTo(row);
      await tester.pump();
      await g.down(row);
      // The choice starts a player command: it runs in real time.
      await tester.runAsync(() async {
        await g.up();
        await host.h.settle();
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(SelectionRow), findsNothing);
      expect(_headerOpacity(tester), 1);
      // The usual stillness starts when the menu is gone.
      await _hide(tester);
      expect(_headerOpacity(tester), 0);
      await g.removePointer();
    });

    testWidgets('the song menu closed with Esc leaves the chrome shown', (
      tester,
    ) async {
      await _open(tester);
      final more = tester.getCenter(byIconButton('More'));
      final g = await mouse(tester, more);
      await click(tester, g, more);
      await tester.pumpAndSettle();
      expect(find.text('Sleep timer'), findsOneWidget);
      await g.moveTo(tester.getCenter(find.text('Sleep timer')));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Sleep timer'), findsNothing);
      await tester.pump(const Duration(milliseconds: 500));
      expect(_headerOpacity(tester), 1);
      await _hide(tester);
      await g.removePointer();
    });

    testWidgets('a dialog closed leaves the chrome shown', (tester) async {
      await _open(tester);
      final more = tester.getCenter(byIconButton('More'));
      final g = await mouse(tester, more);
      await click(tester, g, more);
      await tester.pumpAndSettle();
      await click(tester, g, tester.getCenter(find.text('Sleep timer')));
      await tester.pumpAndSettle();
      expect(find.text('Sleep timer'), findsWidgets);
      await g.moveTo(const Offset(640, 400));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));
      expect(_headerOpacity(tester), 1);
      await _hide(tester);
      await g.removePointer();
    });

    testWidgets('a drag that leaves and comes back keeps the strip', (
      tester,
    ) async {
      await _open(tester);
      final bar = tester.getRect(
        find.descendant(of: _strip, matching: find.byType(KWaveformSeekBar)),
      );
      final g = await mouse(tester, Offset(bar.left + 40, bar.center.dy));
      await g.down(Offset(bar.left + 40, bar.center.dy));
      await g.moveTo(const Offset(-40, -40));
      await tester.pump();
      // Back over the lyrics, far enough above the bar to cancel the seek.
      await g.moveTo(Offset(600, bar.center.dy - 300));
      await tester.pump();
      await g.up();
      await tester.pump(const Duration(milliseconds: 500));
      expect(_headerOpacity(tester), 1);
      await _hide(tester);
      await g.removePointer();
    });
  });

  testWidgets('Tab does not land in the hidden strip', (tester) async {
    await _open(tester);
    bool inStrip(FocusNode n) =>
        n.context?.findAncestorWidgetOfExactType<DesktopLyricsStrip>() != null;
    Iterable<FocusNode> traversable() =>
        FocusScope.of(tester.element(find.byType(DesktopLyricsStrip)))
            .traversalDescendants;
    expect(traversable().any(inStrip), isTrue);
    await _hide(tester);
    expect(_headerOpacity(tester), 0);
    expect(traversable().any(inStrip), isFalse);
    // The first key shows the strip again, and Tab reaches it.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump(const Duration(milliseconds: 300));
    expect(traversable().any(inStrip), isTrue);
    await _hide(tester);
  });

  testWidgets('a focused button keeps the focus when the strip hides', (
    tester,
  ) async {
    final host = await _open(tester);
    final before = host.container.read(nowPlayingProvider).value?.trackId;
    final next = find.descendant(
      of: find.descendant(of: _strip, matching: byIconButton('Next')),
      matching: find.byType(Icon),
    );
    Focus.of(tester.element(next.first)).requestFocus();
    await tester.pump();
    await _hide(tester);
    expect(_headerOpacity(tester), 0);
    expect(
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<NextButton>(),
      isNotNull,
    );
    await tester.runAsync(() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await host.h.settle();
    });
    await tester.pump();
    expect(
      host.container.read(nowPlayingProvider).value?.trackId,
      isNot(before),
    );
    expect(find.byType(SelectionRow), findsNothing);
    expect(_headerOpacity(tester), 1);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('V with the focus in the leaving body moves it to the screen', (
    tester,
  ) async {
    final host = await _open(tester);
    await _v(tester);
    await _v(tester);
    expect(_mode(host), NowPlayingViewMode.split);
    // The header's ⋮ had the focus before the column's button took it: it is
    // the node the focus would fall back to.
    Focus.of(
      tester.element(
        find
            .descendant(of: byIconButton('More'), matching: find.byType(Icon))
            .first,
      ),
    ).requestFocus();
    await tester.pump();
    Focus.of(
      tester.element(
        find
            .descendant(
              of: find.descendant(
                of: find.byType(DesktopTrackColumn),
                matching: find.byType(RepeatButton),
              ),
              matching: find.byType(Icon),
            )
            .first,
      ),
    ).requestFocus();
    await tester.pump();
    await _v(tester);
    expect(_mode(host), NowPlayingViewMode.lyricsOnly);
    final focus = FocusManager.instance.primaryFocus;
    expect(focus?.debugLabel, 'Now Playing');
  });

  testWidgets('the cover button does nothing while a drag is held', (
    tester,
  ) async {
    final host = await _open(tester);
    Focus.of(
      tester.element(
        find.descendant(of: _cover, matching: find.byType(TrackCover)),
      ),
    ).requestFocus();
    await tester.pump();
    final bar = tester.getRect(
      find.descendant(of: _strip, matching: find.byType(KWaveformSeekBar)),
    );
    final g = await tester.startGesture(
      Offset(bar.left + 40, bar.center.dy),
      kind: PointerDeviceKind.mouse,
    );
    await g.moveBy(const Offset(30, 0));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(const Duration(milliseconds: 400));
    expect(_mode(host), NowPlayingViewMode.lyricsOnly);
    await tester.runAsync(() async {
      await g.up();
      await host.h.settle();
    });
    await tester.pump();
  });
}
