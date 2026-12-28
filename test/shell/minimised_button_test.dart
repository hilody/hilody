import 'dart:async';

import 'package:flutter_inappwebview_platform_interface/flutter_inappwebview_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/src/playback/domain/small_player.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/small_player_providers.dart';
import 'package:hilody/src/playback/ui/mini_player.dart';
import 'package:hilody/src/screens/plugins/common/plugin_icon.dart';
import 'package:hilody/src/screens/plugins/plugin_paths.dart';
import 'package:hilody/src/screens/plugins/web/web_page_host.dart';
import 'package:hilody/src/shell/ui/minimised_button.dart';
import 'package:hilody/src/shell/ui/mobile_dock.dart';
import 'package:hilody/src/shell/ui/mobile_shell.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../router/online_over_tabs_support.dart';
import '../support/bottom_bar_finders.dart';
import '../support/fake_web_view.dart';
import '../support/icon_button_finders.dart';
import 'support/bubble_support.dart';

const _home = 'https://music.example.com/';

/// A frame of a 120 Hz screen, fine enough to see where a move ends.
const _frame = Duration(milliseconds: 8);

/// The place of the button, shown or not.
final _slot = find.byType(MinimisedButton);
final _page = find.byType(WebPageView);

/// The button a person can hit.
final _button = find
    .descendant(of: _slot, matching: find.byType(KIconButton))
    .hitTestable();

/// What every label of the button ends with.
final _said = RegExp(r'minimised$');

bool _buttonPainted(WidgetTester tester) =>
    _slot.evaluate().isNotEmpty &&
    tester
        .widget<Visibility>(
          find.descendant(of: _slot, matching: find.byType(Visibility)).first,
        )
        .visible;

/// What is cut out of the screen for the web page.
Rect _pageFrame(WidgetTester tester) => tester.getRect(
  find.ancestor(of: _page, matching: find.byType(ClipRRect)).first,
);

Future<void> _settle(WidgetTester tester) async {
  for (var frame = 0; frame < 20; frame++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// The whole app on a phone with a current song, the small player as a card
/// or as a pill resting at the bottom, and a web page to open over it.
class _Rig {
  _Rig(this.tester, this.app, this.web);

  final WidgetTester tester;
  final OverTabsRig app;
  final FakeWebViewPlatform web;

  static Future<_Rig> pump(
    WidgetTester tester,
    SmallPlayer style,
    double width, {
    bool song = true,
  }) async {
    final web = FakeWebViewPlatform.install();
    final app = await pumpOverTabs(
      tester,
      wide: false,
      width: width,
      overrides: [hasCurrentTrackProvider.overrideWith((ref) => song)],
    );
    final container = app.container;
    unawaited(container.read(smallPlayerProvider.notifier).set(style));
    unawaited(container.read(bubbleHideAfterProvider.notifier).set(0));
    unawaited(
      container
          .read(bubblePlaceProvider.notifier)
          .set(const BubblePlace(BubbleSide.right, 1)),
    );
    await tester.pumpAndSettle();
    return _Rig(tester, app, web);
  }

  WebPageHostState get host =>
      tester.state<WebPageHostState>(find.byType(WebPageHost));

  Future<void> open() async {
    unawaited(host.open(sourceId, Uri.parse(_home)));
    await _settle(tester);
    web.views.last.create();
    await _settle(tester);
    final view = web.views.last;
    final address = WebUri(_home);
    view.params.onLoadStart!(view.controller, address);
    view.params.onPageCommitVisible!(view.controller, address);
    view.params.onLoadStop!(view.controller, address);
    await _settle(tester);
  }

  Future<void> chooseMinimise() async {
    await tester.tap(byIconButton('Options'));
    await _settle(tester);
    await tester.tap(find.text('Minimise'));
  }

  Future<void> minimise() async {
    await chooseMinimise();
    await _settle(tester);
  }

  Future<void> openMinimised() async {
    await open();
    await minimise();
  }

  /// Ends the app with its timers.
  Future<void> end() async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }
}

void main() {
  for (final style in SmallPlayer.values) {
    for (final width in [400.0, 700.0]) {
      final where = '${style.name} at ${width.toInt()}';
      final bar = width < 600;
      final card = style == SmallPlayer.card;

      testWidgets('$where: the button has its place in the lowest row', (
        tester,
      ) async {
        final rig = await _Rig.pump(tester, style, width);
        final dock = find.byType(MobileDock);
        final heightWithout = bar ? tester.getSize(dock).height : null;
        await rig.openMinimised();

        final button = tester.getRect(_slot);
        expect(_button, findsOneWidget);
        expect(button.size, const Size(56, 56));
        expect(button.right, width - 16);
        if (bar) {
          final row = tester.getRect(bottomBar());
          expect(button.center.dy, row.center.dy);
          expect(button.left - row.right, 8);
          expect(row.bottom, 800 - 8);
          expect(tester.getSize(dock).height, heightWithout);
        } else {
          expect(button.bottom, 800 - 8);
          if (card) {
            final mini = tester.getRect(find.byType(MiniPlayer));
            expect(button.left - mini.right, 8);
            expect(mini.bottom, button.bottom);
          }
        }
        await rig.end();
      });

      for (final still in [false, true]) {
        testWidgets('$where: page or button, never both nor neither, on every '
            'frame, animations off $still', (tester) async {
          if (still) {
            tester.platformDispatcher.accessibilityFeaturesTestValue =
                const FakeAccessibilityFeatures(disableAnimations: true);
            addTearDown(
              tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
            );
          }
          final semantics = tester.ensureSemantics();
          final rig = await _Rig.pump(tester, style, width);
          await rig.open();
          final read = find.semantics.byLabel(_said);

          void check() {
            final page = _page.evaluate().isNotEmpty;
            expect(_buttonPainted(tester), !page);
            final face = find.descendant(
              of: find.byType(MinimisedButton, skipOffstage: false),
              matching: find.byType(PluginIcon, skipOffstage: false),
              skipOffstage: false,
            );
            expect(
              Focus.of(tester.element(face)).canRequestFocus,
              !page,
              reason: 'a hidden button takes no focus',
            );
            if (page) {
              expect(_button, findsNothing);
              expect(read, findsNothing);
            }
          }

          await rig.chooseMinimise();
          Rect? last;
          for (var i = 0; i < 180; i++) {
            await tester.pump(_frame);
            check();
            if (_page.evaluate().isNotEmpty) last = _pageFrame(tester);
          }
          expect(_page, findsNothing);
          expect(_button, findsOneWidget);
          final button = tester.getRect(_slot);
          if (!still) {
            // The sheet's spring rests within about 1 dp of its end.
            expect(last, rectMoreOrLessEquals(button, epsilon: 1.1));
          }

          await tester.tap(_button);
          await tester.pump();
          check();
          expect(_page, findsOneWidget);
          if (!still) {
            expect(
              _pageFrame(tester),
              rectMoreOrLessEquals(button, epsilon: 1),
            );
          }
          for (var i = 0; i < 180; i++) {
            await tester.pump(_frame);
            check();
          }
          expect(_page, findsOneWidget);
          semantics.dispose();
          await rig.end();
        });
      }

      testWidgets('$where: under Now Playing the button goes down with the bar '
          'and comes back', (tester) async {
        final semantics = tester.ensureSemantics();
        final rig = await _Rig.pump(tester, style, width);
        await rig.openMinimised();
        final read = find.semantics.byLabel(_said);
        final panel = rig.app.container.read(nowPlayingPanelProvider.notifier);
        // Offstage once the panel is fully open.
        final button = find.byType(KMorphTarget, skipOffstage: false);
        final top = tester.getTopLeft(button).dy;
        final barHidden = find.byType(KBottomBar, skipOffstage: false);
        final barTop = bar ? tester.getTopLeft(barHidden).dy : null;
        var lowest = top;

        Future<void> follow() async {
          for (var i = 0; i < 180; i++) {
            await tester.pump(_frame);
            final dy = tester.getTopLeft(button).dy;
            if (dy > lowest) lowest = dy;
            if (bar) {
              expect(
                dy - top,
                moreOrLessEquals(
                  tester.getTopLeft(barHidden).dy - barTop!,
                  epsilon: 0.01,
                ),
              );
            }
          }
        }

        panel.open();
        await follow();
        expect(lowest, greaterThanOrEqualTo(800));
        expect(read, findsNothing);
        expect(_button, findsNothing);

        await tester.binding.handlePopRoute();
        await follow();
        expect(tester.getTopLeft(button).dy, top);
        expect(read, findsOne);
        expect(_button, findsOneWidget);
        semantics.dispose();
        await rig.end();
      });

      testWidgets('$where: back from a plugin page the button does not move', (
        tester,
      ) async {
        final rig = await _Rig.pump(tester, style, width);
        await rig.openMinimised();
        final router = GoRouter.of(tester.element(find.byType(MobileShell)));
        unawaited(router.push<void>(PluginPaths.plugin(sourceId)));
        await _settle(tester);
        final button = tester.getRect(_slot);
        expect(_button, findsOneWidget);
        // Something else is in the dock to rise: the bar, or the card.
        final rising = bar
            ? bottomBar()
            : card
            ? find.byType(MiniPlayer)
            : null;

        router.pop();
        await tester.pump();
        final started = rising == null ? null : tester.getRect(rising).top;
        for (var i = 0; i < 120; i++) {
          expect(tester.getRect(_slot), button, reason: 'frame $i');
          await tester.pump(_frame);
        }
        if (rising != null) {
          expect(tester.getRect(rising).top, lessThan(started!));
        }
        await rig.end();
      });
    }
  }

  for (final width in [400.0, 700.0]) {
    testWidgets('the pill stands above the button, at ${width.toInt()}', (
      tester,
    ) async {
      final rig = await _Rig.pump(tester, SmallPlayer.bubble, width);
      final without = pillBox(tester).bottom;
      await rig.open();
      expect(pillHidden(tester), isTrue);

      await rig.minimise();
      expect(pillHidden(tester), isFalse);
      // The dock's top: the bar's row, or the lone button.
      final top = width < 600
          ? tester.getRect(bottomBar()).top
          : tester.getRect(_slot).top;
      expect(pillBox(tester).bottom, top - 8);
      expect(pillBox(tester).bottom, width < 600 ? without : lessThan(without));

      unawaited(rig.host.close());
      await _settle(tester);
      expect(_slot, findsNothing);
      expect(pillBox(tester).bottom, without);
      await rig.end();
    });
  }

  testWidgets('a lone button on a plugin page: the pill stands above its row, '
      'and drops when the button goes', (tester) async {
    final rig = await _Rig.pump(tester, SmallPlayer.bubble, 400);
    await rig.openMinimised();
    final router = GoRouter.of(tester.element(find.byType(MobileShell)));
    unawaited(router.push<void>(PluginPaths.plugin(sourceId)));
    await _settle(tester);
    expect(bottomBar(), findsNothing);
    final button = tester.getRect(_slot);
    expect(button.right, 400 - 16);
    // Centred in a row of the bar's height.
    expect(button.bottom, 800 - 8 - (KLayout.bottomBar - 56) / 2);
    final above = pillBox(tester).bottom;
    expect(above, 800 - 8 - KLayout.bottomBar - 8);

    unawaited(rig.host.close());
    await _settle(tester);
    expect(_slot, findsNothing);
    expect(pillBox(tester).bottom, greaterThan(above));
    await rig.end();
  });
}
