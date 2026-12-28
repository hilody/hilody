import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview_platform_interface/flutter_inappwebview_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/small_player.dart';
import 'package:hilody/src/playback/ui/mini_player.dart';
import 'package:hilody/src/screens/plugins/common/plugin_icon.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/icon_button_finders.dart';
import 'support/bubble_support.dart';
import 'support/minimised_support.dart';

const _close = 'Close the web page';

final _title = find.text('1 item open');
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
  expect(_title, findsNothing);
  expect(buttonSlot, findsNothing);
  expect(webPageFinder, findsNothing);
  expect(rig.web.views.single.disposed, isTrue);
}

/// The cards are gone and the page is still behind the button.
void _expectStillMinimised(MinimisedRig rig) {
  expect(_title, findsNothing);
  expect(hitButton, findsOneWidget);
  expect(rig.web.views.single.disposed, isFalse);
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
      expect(_title, findsOneWidget);
      expect(_line, findsOneWidget);
      if (style == SmallPlayer.bubble) expect(pillHidden(tester), isTrue);

      await tester.tap(_card);
      await settleFrames(tester);
      expect(_title, findsNothing);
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
    expect(_title, findsOneWidget);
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
    expect(_title, findsNothing);
    await rig.end();
  });

  testWidgets('after ✕ a tap where the card was opens nothing', (tester) async {
    final rig = await _pump(tester);
    await _hold(tester);
    final card = tester.getCenter(_line);
    await tester.tap(byIconButton(_close));
    // The page is still ending and the card still fading.
    await tester.pump();
    await tester.tapAt(card);
    await settleFrames(tester);
    _expectClosed(rig);
    expect(rig.web.views, hasLength(1));
    await rig.end();
  });

  testWidgets('two quick holds make one route', (tester) async {
    final rig = await _pump(tester);
    final button = tester.widget<KIconButton>(hitButton);
    button.onLongPress!();
    button.onLongPress!();
    await settleFrames(tester);
    expect(_title, findsOneWidget);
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
      expect(_title, findsOneWidget);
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
    expect(_title, findsOneWidget);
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

  for (final brightness in Brightness.values) {
    testWidgets('the title is white on the ground, ${brightness.name}', (
      tester,
    ) async {
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      final rig = await _pump(tester);
      await _hold(tester);
      expect(Theme.of(tester.element(_title)).brightness, brightness);
      expect(tester.widget<Text>(_title).style!.color, Colors.white);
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
      await rig.openMinimised(webHome);
      await _hold(tester);
      expect(Theme.of(tester.element(_title)).brightness, Brightness.light);
      final region = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
        find
            .ancestor(
              of: _title,
              matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
            )
            .first,
      );
      expect(region.value.systemNavigationBarIconBrightness, icons);
      await rig.end();
    });
  }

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
