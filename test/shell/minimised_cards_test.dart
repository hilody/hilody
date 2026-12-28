import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview_platform_interface/flutter_inappwebview_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/src/ai/ui/chat_page_mobile.dart';
import 'package:hilody/src/playback/domain/small_player.dart';
import 'package:hilody/src/playback/ui/mini_player.dart';
import 'package:hilody/src/screens/plugins/common/plugin_icon.dart';
import 'package:hilody/src/screens/plugins/plugin_paths.dart';
import 'package:hilody/src/shell/state/chat_place.dart';
import 'package:hilody/src/shell/state/minimised_items.dart';
import 'package:hilody/src/shell/ui/minimised_button.dart';
import 'package:hilody/src/shell/ui/mobile_shell.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../router/online_over_tabs_support.dart';
import '../support/icon_button_finders.dart';
import 'support/bubble_support.dart';
import 'support/minimised_support.dart';

const _close = 'Close the web page';

/// The bar under the cards says how many there are.
final _count = find.text('1 item open');
final _foot = find.byKey(const ValueKey('minimised-foot'));
final _cross = find.descendant(of: _foot, matching: byIconButton('Close'));
final _closeAll = find.widgetWithText(TextButton, 'Close all');
final _ask = find.byType(AlertDialog);
final _yes = find.descendant(of: _ask, matching: find.text('Close'));
final _card = find.byType(KSwipeActions).hitTestable().last;
final _line = find.byType(KKeptDetailLine);

/// The button's icon, which stands where its keyboard focus is.
final _face = find.descendant(
  of: buttonSlot,
  matching: find.byType(PluginIcon),
);

Future<MinimisedRig> _pump(
  WidgetTester tester, {
  SmallPlayer style = SmallPlayer.card,
  double width = 400,
  String url = webHome,
}) async {
  final rig = await MinimisedRig.pump(tester, style, width);
  await rig.openMinimised(url);
  return rig;
}

Future<void> _hold(WidgetTester tester) async {
  await tester.longPress(hitButton);
  await settleFrames(tester);
}

void _custom(WidgetTester tester, String label) =>
    tester.semantics.performAction(
      find.semantics.byLabel(buttonSaid),
      SemanticsAction.customAction,
      args: CustomSemanticsAction.getIdentifier(
        CustomSemanticsAction(label: label),
      ),
    );

/// The cards are gone and the page is closed with its session.
void _expectClosed(MinimisedRig rig) {
  expect(_count, findsNothing);
  expect(buttonSlot, findsNothing);
  expect(webPageFinder, findsNothing);
  expect(rig.web.views.single.disposed, isTrue);
}

/// The cards are gone and the page is still behind the button.
void _expectStillMinimised(MinimisedRig rig) {
  expect(_count, findsNothing);
  expect(hitButton, findsOneWidget);
  expect(rig.web.views.single.disposed, isFalse);
}

final _two = find.text('2 items open');

/// The card that says [name].
Finder _cardOf(String name) => find.ancestor(
  of: find.textContaining(name).hitTestable(),
  matching: find.byType(KSwipeActions),
);

/// A minimised web page, then a minimised chat.
Future<MinimisedRig> _pumpBoth(
  WidgetTester tester, {
  SmallPlayer style = SmallPlayer.card,
  String chatTitle = '',
}) async {
  final rig = await MinimisedRig.pump(tester, style, 400, chatTitle: chatTitle);
  await rig.openMinimised();
  await rig.minimiseChat();
  return rig;
}

void main() {
  for (final style in SmallPlayer.values) {
    testWidgets('${style.name}: a hold opens the card, a tap on it the page', (
      tester,
    ) async {
      final rig = await _pump(tester, style: style);
      if (style == SmallPlayer.card) {
        expect(find.byType(MiniPlayer), findsOneWidget);
      } else {
        expect(pillHidden(tester), isFalse);
      }

      await _hold(tester);
      expect(_count, findsOneWidget);
      expect(_line, findsOneWidget);
      if (style == SmallPlayer.bubble) expect(pillHidden(tester), isTrue);

      await tester.tap(_card);
      await settleFrames(tester);
      expect(_count, findsNothing);
      expect(webPageFinder, findsOneWidget);
      expect(rig.web.views, hasLength(1));
      expect(rig.web.log.last, 'resume');
      await rig.end();
    });
  }

  testWidgets('✕ on the card closes the page and its session', (tester) async {
    final rig = await _pump(tester);
    await _hold(tester);
    expect(tester.getSize(byIconButton(_close)), const Size(48, 48));
    await tester.tap(byIconButton(_close));
    await settleFrames(tester);
    _expectClosed(rig);
    await rig.end();
  });

  testWidgets('a swipe past the share removes the card and closes the page', (
    tester,
  ) async {
    final rig = await _pump(tester);
    await _hold(tester);
    await tester.drag(_card, const Offset(-300, 0));
    await settleFrames(tester);
    _expectClosed(rig);
    await rig.end();
  });

  testWidgets('a short fast flick closes the page', (tester) async {
    final rig = await _pump(tester);
    await _hold(tester);
    await tester.fling(_card, const Offset(80, 0), 1500);
    await settleFrames(tester);
    _expectClosed(rig);
    await rig.end();
  });

  testWidgets('a short slow drag leaves the card', (tester) async {
    final rig = await _pump(tester);
    await _hold(tester);
    await tester.timedDrag(
      _card,
      const Offset(80, 0),
      const Duration(seconds: 1),
    );
    await settleFrames(tester);
    expect(_count, findsOneWidget);
    expect(rig.web.views.single.disposed, isFalse);
    await rig.end();
  });

  for (final (way, leave) in <(String, Future<void> Function(WidgetTester))>[
    ('Back', (t) => t.binding.handlePopRoute()),
    ('Esc', (t) => t.sendKeyEvent(LogicalKeyboardKey.escape)),
    ('a tap on the ground', (t) => t.tapAt(const Offset(200, 300))),
  ]) {
    testWidgets('$way takes the cards away, the page stays minimised', (
      tester,
    ) async {
      final rig = await _pump(tester);
      await _hold(tester);
      await leave(tester);
      await settleFrames(tester);
      _expectStillMinimised(rig);
      // Focus is back on the button.
      expect(Focus.of(tester.element(_face)).hasPrimaryFocus, isTrue);
      await rig.end();
    });
  }

  testWidgets('the cards leave when their plugin is removed', (tester) async {
    final rig = await _pump(tester);
    await _hold(tester);
    await rig.app.setInstalledNoSettle(false);
    await settleFrames(tester);
    _expectClosed(rig);
    expect(find.byType(KKeptDetailLine, skipOffstage: false), findsNothing);
    await rig.end();
  });

  testWidgets('the cards leave from under a dialog, which stays', (
    tester,
  ) async {
    final rig = await _pump(tester);
    await _hold(tester);
    unawaited(
      showDialog<void>(
        context: tester.element(_line),
        builder: (_) => const Dialog(child: Text('over the cards')),
      ),
    );
    await settleFrames(tester);

    await rig.app.setInstalledNoSettle(false);
    await settleFrames(tester);
    expect(find.text('over the cards'), findsOneWidget);
    expect(find.byType(KKeptDetailLine, skipOffstage: false), findsNothing);

    await tester.binding.handlePopRoute();
    await settleFrames(tester);
    expect(find.text('over the cards'), findsNothing);
    expect(_count, findsNothing);
    await rig.end();
  });

  testWidgets('cards taken from under a dialog leave the focus in it', (
    tester,
  ) async {
    final rig = await _pump(tester);
    await _hold(tester);
    unawaited(
      showDialog<void>(
        context: tester.element(_line),
        builder: (_) => const Dialog(child: Text('over the cards')),
      ),
    );
    await settleFrames(tester);

    // The button stays: only the cards leave.
    tester.view.physicalSize = const Size(420, 800);
    await settleFrames(tester);
    expect(find.byType(KKeptDetailLine, skipOffstage: false), findsNothing);
    expect(focusInButton, isFalse);
    await rig.end();
  });

  testWidgets('two quick holds make one route', (tester) async {
    final rig = await _pump(tester);
    final button = tester.widget<KIconButton>(hitButton);
    button.onLongPress!();
    button.onLongPress!();
    await settleFrames(tester);
    expect(_count, findsOneWidget);
    await tester.binding.handlePopRoute();
    await settleFrames(tester);
    _expectStillMinimised(rig);
    await rig.end();
  });

  for (final (name, keys) in [
    ('Shift+F10', [LogicalKeyboardKey.shiftLeft, LogicalKeyboardKey.f10]),
    ('the Menu key', [LogicalKeyboardKey.contextMenu]),
  ]) {
    testWidgets('$name on the button opens the card', (tester) async {
      final rig = await _pump(tester);
      Focus.of(tester.element(_face)).requestFocus();
      await tester.pump();
      for (final key in keys) {
        await tester.sendKeyDownEvent(key);
      }
      for (final key in keys.reversed) {
        await tester.sendKeyUpEvent(key);
      }
      await settleFrames(tester);
      expect(_count, findsOneWidget);
      await rig.end();
    });
  }

  testWidgets('the button offers the cards and the close to a screen reader', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final rig = await _pump(tester);
    _custom(tester, 'Show cards');
    await settleFrames(tester);
    expect(_count, findsOneWidget);
    await tester.binding.handlePopRoute();
    await settleFrames(tester);

    _custom(tester, _close);
    await settleFrames(tester);
    _expectClosed(rig);
    semantics.dispose();
    await rig.end();
  });

  testWidgets('a change of window size takes the cards away', (tester) async {
    final rig = await _pump(tester);
    await _hold(tester);
    tester.view.physicalSize = const Size(800, 400);
    await settleFrames(tester);
    _expectStillMinimised(rig);
    await rig.end();
  });

  testWidgets('a half turn, which swaps the side insets only, takes the cards '
      'away', (tester) async {
    final rig = await _pump(tester);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);
    void cutout({double left = 0, double right = 0}) {
      final inset = FakeViewPadding(left: left, right: right);
      tester.view
        ..padding = inset
        ..viewPadding = inset;
    }

    cutout(left: 30);
    await settleFrames(tester);
    await _hold(tester);
    expect(_foot, findsOneWidget);
    cutout(right: 30);
    await settleFrames(tester);
    expect(_foot, findsNothing);
    _expectStillMinimised(rig);
    await rig.end();
  });

  testWidgets('a double tap on the ✕ does not press the button under it', (
    tester,
  ) async {
    final rig = await _pump(tester);
    await _hold(tester);
    final cross = tester.getCenter(_cross);
    await tester.tapAt(cross);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(cross);
    await settleFrames(tester);
    _expectStillMinimised(rig);
    // The next tap counts again.
    await tester.tapAt(cross);
    await settleFrames(tester);
    expect(hitButton, findsNothing);
    await rig.end();
  });

  for (final brightness in Brightness.values) {
    testWidgets('the bar has the cards\' colours, ${brightness.name}', (
      tester,
    ) async {
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      final rig = await _pumpBoth(tester);
      await _hold(tester);
      final scheme = Theme.of(tester.element(_two)).colorScheme;
      expect(scheme.brightness, brightness);
      expect(
        tester
            .widget<Material>(
              find.descendant(of: _foot, matching: find.byType(Material)).first,
            )
            .color,
        scheme.surfaceContainerHigh,
      );
      expect(tester.widget<Text>(_two).style!.color, scheme.onSurfaceVariant);
      expect(
        tester
            .widget<TextButton>(_closeAll)
            .style!
            .foregroundColor!
            .resolve({}),
        scheme.primary,
      );
      await rig.end();
    });
  }

  for (final (edgeToEdge, icons) in [(true, Brightness.light), (false, null)]) {
    testWidgets('light theme, edge to edge $edgeToEdge: the navigation bar '
        'icons over the ground are $icons', (tester) async {
      final rig = await MinimisedRig.pump(
        tester,
        SmallPlayer.card,
        400,
        edgeToEdge: edgeToEdge,
      );
      tester.view.padding = const FakeViewPadding(bottom: 48);
      tester.view.viewPadding = const FakeViewPadding(bottom: 48);
      await rig.openMinimised(webHome);
      await _hold(tester);
      expect(Theme.of(tester.element(_count)).brightness, Brightness.light);
      // What the system is told, read in the strip under the safe area.
      expect(
        SystemChrome.latestStyle?.systemNavigationBarIconBrightness,
        icons,
      );
      final region = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
        find
            .ancestor(
              of: _count,
              matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
            )
            .first,
      );
      expect(region.value.systemNavigationBarIconBrightness, icons);
      await rig.end();
    });
  }

  for (final style in SmallPlayer.values) {
    for (final (kind, name) in [
      (MinimisedKind.web, 'music.example.com'),
      (MinimisedKind.chat, 'AI chat'),
    ]) {
      testWidgets('${style.name}: a tap on the ${kind.name} card of two opens '
          'it, and the button leaves the focus there', (tester) async {
        final rig = await _pumpBoth(tester, style: style);
        await _hold(tester);
        expect(_two, findsOneWidget);
        expect(_line, findsNWidgets(2));

        await tester.tap(_cardOf(name));
        await settleFrames(tester);
        expect(_two, findsNothing);
        expect(
          kind == MinimisedKind.web
              ? webPageFinder
              : find.byType(ChatPageMobile),
          findsOneWidget,
        );
        expect(focusInButton, isFalse);
        expect(rig.web.views.single.disposed, isFalse);
        await rig.end();
      });
    }

    for (final swipe in [false, true]) {
      for (final (kind, name, close, other) in [
        (MinimisedKind.web, 'music.example.com', _close, 'Close chat'),
        (MinimisedKind.chat, 'AI chat', 'Close chat', _close),
      ]) {
        final way = swipe ? 'a swipe' : '✕';
        testWidgets('${style.name}: $way on the ${kind.name} card of two '
            'leaves the other', (tester) async {
          final rig = await _pumpBoth(tester, style: style);
          await _hold(tester);
          if (swipe) {
            await tester.drag(_cardOf(name), const Offset(-300, 0));
          } else {
            await tester.tap(byIconButton(close));
          }
          await settleFrames(tester);
          expect(_count, findsOneWidget);
          expect(_line, findsOneWidget);
          expect(find.text('Close all'), findsNothing);
          expect(rig.kinds, [
            kind == MinimisedKind.web ? MinimisedKind.chat : MinimisedKind.web,
          ]);
          expect(rig.web.views.single.disposed, kind == MinimisedKind.web);

          // The last ✕ closes the stack.
          await tester.tap(byIconButton(other));
          await settleFrames(tester);
          expect(_count, findsNothing);
          expect(buttonSlot, findsNothing);
          await rig.end();
        });
      }
    }

    testWidgets('${style.name}: Close all asks, and yes closes both', (
      tester,
    ) async {
      final rig = await _pumpBoth(tester, style: style);
      await _hold(tester);
      await tester.tap(_closeAll);
      await settleFrames(tester);
      expect(find.text('Close all 2 items?'), findsOneWidget);
      expect(
        find.text(
          'Text you were typing on the page will be lost. You stay signed in.',
        ),
        findsOneWidget,
      );
      expect(rig.kinds, hasLength(2));
      await tester.tap(_yes);
      await settleFrames(tester);
      expect(_two, findsNothing);
      expect(buttonSlot, findsNothing);
      expect(rig.kinds, isEmpty);
      expect(rig.web.views.single.disposed, isTrue);
      await rig.end();
    });
  }

  testWidgets('a swiped card of two slides out before its thing goes', (
    tester,
  ) async {
    final rig = await _pumpBoth(tester);
    await _hold(tester);
    await tester.drag(_cardOf('AI chat'), const Offset(-300, 0));
    await tester.pump(const Duration(milliseconds: 60));
    expect(_line, findsNWidgets(2));
    expect(rig.kinds, hasLength(2));
    await settleFrames(tester);
    expect(rig.kinds, [MinimisedKind.web]);
    await rig.end();
  });

  testWidgets('a second tap where the ✕ was does not close the card that '
      'dropped there', (tester) async {
    final rig = await _pumpBoth(tester);
    await _hold(tester);
    final spot = tester.getCenter(byIconButton('Close chat'));
    await tester.tapAt(spot);
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.getCenter(byIconButton(_close)), spot);
    await tester.tapAt(spot);
    await settleFrames(tester);
    expect(rig.kinds, [MinimisedKind.web]);
    expect(_count, findsOneWidget);
    // Later the same tap does close it.
    await tester.tapAt(spot);
    await settleFrames(tester);
    _expectClosed(rig);
    await rig.end();
  });

  testWidgets('a tap between two cards closes them like the ground', (
    tester,
  ) async {
    final rig = await _pumpBoth(tester);
    await _hold(tester);
    final upper = tester.getRect(_cardOf('music.example.com'));
    await tester.tapAt(upper.bottomCenter + const Offset(0, 4));
    await settleFrames(tester);
    expect(_two, findsNothing);
    expect(rig.kinds, hasLength(2));
    await rig.end();
  });

  testWidgets('a tap on the ground with two cards keeps both', (tester) async {
    final rig = await _pumpBoth(tester);
    await _hold(tester);
    await tester.tapAt(const Offset(200, 300));
    await settleFrames(tester);
    expect(_two, findsNothing);
    expect(rig.kinds, hasLength(2));
    expect(rig.web.views.single.disposed, isFalse);
    await rig.end();
  });

  testWidgets('one card: the bar is as wide, 20 under it, with no Close all', (
    tester,
  ) async {
    final rig = await _pump(tester);
    await _hold(tester);
    expect(find.text('Close all'), findsNothing);
    final card = tester.getRect(find.byType(KSwipeActions));
    final foot = tester.getRect(_foot);
    expect(foot.left, card.left);
    expect(foot.right, card.right);
    expect(foot.top, card.bottom + 20);
    expect(foot.height, 56);
    await rig.end();
  });

  for (final (way, leave) in <(String, Future<void> Function(WidgetTester))>[
    (
      'Cancel',
      (t) => t.tap(find.descendant(of: _ask, matching: find.text('Cancel'))),
    ),
    ('Back', (t) => t.binding.handlePopRoute()),
    ('Esc', (t) => t.sendKeyEvent(LogicalKeyboardKey.escape)),
    ('the scrim', (t) => t.tapAt(const Offset(10, 10))),
  ]) {
    testWidgets('$way on the question keeps both and the cards', (
      tester,
    ) async {
      final rig = await _pumpBoth(tester);
      await _hold(tester);
      await tester.tap(_closeAll);
      await settleFrames(tester);
      expect(_ask, findsOneWidget);
      await leave(tester);
      await settleFrames(tester);
      expect(_ask, findsNothing);
      expect(_line, findsNWidgets(2));
      expect(rig.kinds, hasLength(2));
      expect(rig.web.views.single.disposed, isFalse);
      await rig.end();
    });
  }

  testWidgets('yes closes what is left when one thing went by itself', (
    tester,
  ) async {
    final rig = await _pumpBoth(tester);
    await _hold(tester);
    await tester.tap(_closeAll);
    await settleFrames(tester);
    await rig.app.setInstalledNoSettle(false);
    await settleFrames(tester);
    expect(_ask, findsOneWidget);
    await tester.tap(_yes);
    await settleFrames(tester);
    expect(rig.kinds, isEmpty);
    expect(_line, findsNothing);
    await rig.end();
  });

  testWidgets('with all gone the cards leave from under the question, and yes '
      'does nothing', (tester) async {
    final rig = await _pumpBoth(tester);
    await _hold(tester);
    await tester.tap(_closeAll);
    await settleFrames(tester);
    rig.app.container.read(chatPlaceProvider.notifier).putAway();
    await rig.app.setInstalledNoSettle(false);
    await settleFrames(tester);
    expect(_ask, findsOneWidget);
    expect(find.byType(KKeptDetailLine, skipOffstage: false), findsNothing);
    await tester.tap(_yes);
    await settleFrames(tester);
    expect(_ask, findsNothing);
    expect(tester.takeException(), isNull);
    await rig.end();
  });

  testWidgets('a turn of the window takes the cards from under the question, '
      'and yes still closes both', (tester) async {
    final rig = await _pumpBoth(tester);
    await _hold(tester);
    await tester.tap(_closeAll);
    await settleFrames(tester);
    tester.view.physicalSize = const Size(800, 400);
    await settleFrames(tester);
    expect(find.byType(KKeptDetailLine, skipOffstage: false), findsNothing);
    await tester.tap(_yes);
    await settleFrames(tester);
    expect(rig.kinds, isEmpty);
    expect(rig.web.views.single.disposed, isTrue);
    await rig.end();
  });

  testWidgets('yes leaves a page that was not there at the question', (
    tester,
  ) async {
    final rig = await _pumpBoth(tester);
    await _hold(tester);
    await tester.tap(_closeAll);
    await settleFrames(tester);
    final page = rig.app.container.read(minimisedItemsProvider).first;
    rig.app.container.read(minimisedItemsProvider.notifier).setWebPage((
      kind: page.kind,
      id: 'another plugin',
      name: page.name,
      detail: page.detail,
      status: page.status,
      minimised: true,
    ));
    await settleFrames(tester);
    await tester.tap(_yes);
    await settleFrames(tester);
    expect(rig.kinds, [MinimisedKind.web]);
    expect(rig.web.views.single.disposed, isFalse);
    expect(_line, findsNothing);
    await rig.end();
  });

  for (final (name, style, size) in [
    ('the bar\'s row', SmallPlayer.card, const Size(400, 800)),
    ('the bubble', SmallPlayer.bubble, const Size(400, 800)),
    ('the player\'s row in landscape', SmallPlayer.card, const Size(700, 360)),
  ]) {
    testWidgets('$name: the ✕ of the bar is on the button, and closes '
        'nothing', (tester) async {
      final rig = await _pumpBoth(tester, style: style);
      tester.view.physicalSize = size * tester.view.devicePixelRatio;
      await settleFrames(tester);
      final button = tester.getRect(buttonSlot);
      await _hold(tester);
      expect(tester.getRect(_cross), button);
      final foot = tester.getRect(_foot);
      expect(foot.right, button.right);
      // A wide window: no wider than a dialog, still ending at the button.
      expect(foot.width, size.width > 600 ? 440 : size.width - 32);

      await tester.tap(_cross);
      await settleFrames(tester);
      expect(_two, findsNothing);
      expect(rig.kinds, hasLength(2));
      expect(rig.web.views.single.disposed, isFalse);
      expect(focusInButton, isTrue);
      await rig.end();
    });
  }

  testWidgets('alone on a plugin page, the ✕ is on the button', (tester) async {
    final rig = await _pumpBoth(tester);
    final router = GoRouter.of(tester.element(find.byType(MobileShell)));
    unawaited(router.push<void>(PluginPaths.plugin(sourceId)));
    await settleFrames(tester);
    final button = tester.getRect(buttonSlot);
    await _hold(tester);
    expect(tester.getRect(_cross), button);
    await rig.end();
  });

  testWidgets('right to left, the bar is mirrored and ends at the button', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 400);
    addTearDown(tester.view.reset);
    await pumpButtonAlone(tester, direction: TextDirection.rtl);
    final button = tester.getRect(buttonSlot);
    await tester.longPress(find.byType(MinimisedButton));
    await tester.pumpAndSettle();
    expect(tester.getRect(_cross), button);
    final foot = tester.getRect(_foot);
    expect(foot.left, button.left);
    expect(foot.width, 440);
    expect(
      tester.getRect(_two).left,
      greaterThan(tester.getRect(_cross).right),
    );
    // The button's name may still be timing out.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a side inset and the status bar are kept clear', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 200);
    tester.view.padding = const FakeViewPadding(left: 48, top: 30);
    addTearDown(tester.view.reset);
    await pumpButtonAlone(tester);
    await tester.longPress(find.byType(MinimisedButton));
    await tester.pumpAndSettle();
    expect(tester.getRect(_foot).left, 64);
    expect(
      tester.getRect(find.byType(SingleChildScrollView)).top,
      greaterThanOrEqualTo(46),
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('lifting the finger that held the button leaves the cards', (
    tester,
  ) async {
    final rig = await _pumpBoth(tester);
    final spot = tester.getCenter(hitButton);
    final finger = await tester.startGesture(spot);
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await settleFrames(tester);
    expect(tester.getCenter(_cross), spot);
    await finger.up();
    await settleFrames(tester);
    expect(_two, findsOneWidget);

    await tester.tapAt(spot);
    await settleFrames(tester);
    expect(_two, findsNothing);
    expect(rig.kinds, hasLength(2));
    await rig.end();
  });

  testWidgets('the chat card says the name of its conversation', (
    tester,
  ) async {
    final rig = await _pumpBoth(tester, chatTitle: 'Road trip');
    await _hold(tester);
    expect(find.textContaining('Road trip'), findsOneWidget);
    await rig.end();
  });

  testWidgets('the list turns round while the cards are open: no card moves, '
      'and ✕ closes the thing it is on', (tester) async {
    final rig = await _pumpBoth(tester);
    await _hold(tester);
    expect(rig.kinds, [MinimisedKind.web, MinimisedKind.chat]);
    final web = tester.getRect(_cardOf('music.example.com'));
    final chat = tester.getRect(_cardOf('AI chat'));
    expect(web.bottom + 8, chat.top);

    // The web page is brought forward and back: the list now ends with it.
    final items = rig.app.container.read(minimisedItemsProvider.notifier);
    final page = rig.app.container.read(minimisedItemsProvider).first;
    items.setWebPage((
      kind: page.kind,
      id: page.id,
      name: page.name,
      detail: page.detail,
      status: page.status,
      minimised: false,
    ));
    items.setWebPage(page);
    await settleFrames(tester);
    expect(rig.kinds, [MinimisedKind.chat, MinimisedKind.web]);
    expect(tester.getRect(_cardOf('music.example.com')), web);
    expect(tester.getRect(_cardOf('AI chat')), chat);

    await tester.tap(byIconButton('Close chat'));
    await settleFrames(tester);
    expect(rig.kinds, [MinimisedKind.web]);
    expect(rig.web.views.single.disposed, isFalse);
    await rig.end();
  });

  testWidgets('Back at Home with only a chat leaves the app and closes '
      'nothing', (tester) async {
    // Else the framework never tells the platform who handles Back.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final rig = await MinimisedRig.pump(tester, SmallPlayer.card, 400);
    final platform = <String>[];
    final handlesBack = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        platform.add(call.method);
        if (call.method == 'SystemNavigator.setFrameworkHandlesBack') {
          handlesBack.add(call.arguments);
        }
        return null;
      },
    );
    await rig.minimiseChat();
    // Android itself leaves the app: nothing here waits for a Back.
    expect(handlesBack, isNot(contains(true)));
    await tester.binding.handlePopRoute();
    await settleFrames(tester);
    expect(platform, contains('SystemNavigator.pop'));
    expect(rig.kinds, [MinimisedKind.chat]);
    expect(rig.app.container.read(chatPlaceProvider), ChatPlace.minimised);
    await rig.end();
  });

  testWidgets('the cards are a route named by their count', (tester) async {
    final semantics = tester.ensureSemantics();
    final rig = await _pumpBoth(tester);
    await _hold(tester);
    expect(
      find.semantics.byPredicate((node) {
        final data = node.getSemanticsData();
        return data.label == '2 items open' &&
            data.flagsCollection.namesRoute &&
            data.flagsCollection.scopesRoute;
      }),
      findsOne,
    );
    semantics.dispose();
    await rig.end();
  });

  // Without the app around them: at this size and text scale only the cards
  // are on trial.
  testWidgets('two cards fit 320 × 480 at 200 % text', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 480);
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpButtonAlone(tester, webName: 'A very long name of a page ' * 4);
    final button = tester.getRect(buttonSlot);
    await tester.longPress(find.byType(MinimisedButton));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(byIconButton(_close).hitTestable(), findsOneWidget);
    expect(byIconButton('Close chat').hitTestable(), findsOneWidget);
    // Grown upwards, the ✕ still on the button.
    expect(tester.getRect(_cross), button);
    expect(_cross.hitTestable(), findsOneWidget);
    expect(_closeAll.hitTestable(), findsOneWidget);
    expect(tester.getSize(_closeAll).height, greaterThanOrEqualTo(48));
    // Drawn whole: inside the bar, and no word broken.
    final foot = tester.getRect(_foot);
    final label = find.text('Close all');
    expect(foot.contains(tester.getRect(label).topLeft), isTrue);
    expect(foot.contains(tester.getRect(label).bottomRight), isTrue);
    expect(
      tester.getSize(label).width,
      greaterThanOrEqualTo(
        tester.renderObject<RenderBox>(label).getMinIntrinsicWidth(1000),
      ),
    );
    // The button's name may still be timing out.
    await tester.pumpWidget(const SizedBox());
  });

  for (final (title, long) in [('NCT', false), ('A very long ' * 8, true)]) {
    testWidgets('393 wide, the card keeps the end of the host (long name '
        '$long)', (tester) async {
      final rig = await _pump(tester, width: 393, url: 'https://nhaccua.vn/');
      final view = rig.web.views.single;
      view.params.onTitleChanged!(view.controller, title);
      await settleFrames(tester);
      await _hold(tester);
      final detail = tester
          .widget<Text>(
            find.descendant(of: _line, matching: find.textContaining(' · ')),
          )
          .data!;
      if (long) {
        expect(detail, startsWith(' · …'));
        expect(detail, endsWith('.vn'));
      } else {
        expect(detail, ' · nhaccua.vn');
      }
      await rig.end();
    });
  }

  testWidgets('393 wide, the way to reload a dead page is not cut at its '
      'start', (tester) async {
    final rig = await _pump(tester, width: 393);
    final view = rig.web.views.single;
    view.params.onTitleChanged!(view.controller, 'A very long ' * 8);
    await settleFrames(tester);
    view.params.onRenderProcessGone!(
      view.controller,
      RenderProcessGoneDetail(didCrash: false),
    );
    await settleFrames(tester);
    await _hold(tester);
    expect(find.text(' · Tap to reload'), findsOneWidget);
    await rig.end();
  });
}
