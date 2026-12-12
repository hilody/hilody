import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/state/now_playing_panel.dart';
import 'package:kanaru/src/playback/ui/track_cover.dart';
import 'package:kanaru/src/playback/ui/transport_buttons.dart'
    show RepeatButton;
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
final _cover = find.byTooltip('Back to split view');

void main() {
  testWidgets('the cover button has a label and goes back to the split view', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final host = await _open(tester);
    expect(_cover, findsOneWidget);
    expect(semanticsLabels(tester), contains('Back to split view'));
    expect(tester.getSize(_cover).width, 48);
    await tester.tap(_cover);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(_mode(host), NowPlayingViewMode.split);
    expect(find.byType(DesktopTrackColumn), findsOneWidget);
    // Keys still reach the screen after the focused strip is gone.
    await _v(tester);
    expect(_mode(host), NowPlayingViewMode.lyricsOnly);
    handle.dispose();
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
    final excluded = tester
        .widgetList<ExcludeFocus>(
          find.ancestor(of: _cover, matching: find.byType(ExcludeFocus)),
        )
        .any((w) => w.excluding);
    expect(excluded, isTrue);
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
      find.descendant(of: _strip, matching: find.byType(RepeatButton)),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
