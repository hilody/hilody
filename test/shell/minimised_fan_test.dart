import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/ai/domain/loop/loop_state.dart';
import 'package:hilody/src/ai/state/chat_session.dart';
import 'package:hilody/src/ai/state/chat_view/composer_draft.dart';
import 'package:hilody/src/ai/ui/chat_page_mobile.dart';
import 'package:hilody/src/playback/domain/small_player.dart';
import 'package:hilody/src/plugins/state/store_ops.dart'
    show pluginIconProvider;
import 'package:hilody/src/shell/state/chat_place.dart';
import 'package:hilody/src/shell/state/minimised_items.dart';
import 'package:hilody/src/shell/ui/minimised_button.dart';
import 'package:hilody/src/shell/ui/minimised_fan.dart';
import 'package:hilody/src/shell/ui/minimised_look.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../ai/ui/support/chat_ui_support.dart';
import '../support/icon_button_finders.dart';
import 'support/bubble_support.dart';
import 'support/minimised_support.dart';

const _web = 'music.example.com';
const _chat = 'AI chat';

final _fan = find.byType(MinimisedFan);
final _cross = find.descendant(of: _fan, matching: byIconButton('Close'));
final _badge = find.descendant(
  of: buttonSlot,
  matching: find.byType(KCoverNumberBadge),
);
final _dot = find.byKey(const ValueKey('minimised-dot'));
final _ring = find.descendant(of: buttonSlot, matching: find.byType(KSpinner));

/// The name [name] as the fan draws it.
Finder _name(String name) =>
    find.descendant(of: _fan, matching: find.text(name));

/// The whole target that says [name].
Finder _row(String name) =>
    find.ancestor(of: _name(name), matching: find.byType(MergeSemantics)).first;

/// The round block of the icon in the row of [name].
Finder _circle(String name) => find
    .ancestor(
      of: find.descendant(of: _row(name), matching: find.byType(MinimisedIcon)),
      matching: find.byType(KFloatingBlock),
    )
    .first;

double _opacity(WidgetTester tester, String name) => tester
    .widget<FadeTransition>(
      find
          .ancestor(of: _row(name), matching: find.byType(FadeTransition))
          .first,
    )
    .opacity
    .value;

/// A minimised web page, then a minimised chat.
Future<MinimisedRig> _pumpBoth(
  WidgetTester tester, {
  SmallPlayer style = SmallPlayer.card,
  double width = 400,
}) async {
  final rig = await MinimisedRig.pump(tester, style, width);
  await rig.openMinimised();
  await rig.minimiseChat();
  return rig;
}

Future<void> _open(WidgetTester tester) async {
  await tester.tap(hitButton);
  await settleFrames(tester);
}

Future<void> _turn(
  WidgetTester tester,
  ProviderContainer container,
  TurnState turn,
) async {
  (container.read(chatSessionProvider.notifier) as FakeChatSession).setTurn(
    turn,
  );
  await settleFrames(tester);
}

/// The button alone at the bottom end, without the app around it: a web page
/// and a chat minimised.
Future<ProviderContainer> _pumpAlone(
  WidgetTester tester, {
  String webName = _web,
  TextDirection direction = TextDirection.ltr,
}) async {
  final container = ProviderContainer(
    overrides: chatUiOverrides(session: FakeChatSession()),
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildHilodyTheme(brightness: Brightness.light),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        // Around the navigator, so the fan's route gets it too.
        builder: (_, child) =>
            Directionality(textDirection: direction, child: child!),
        home: const KMorphSheet(
          behind: Scaffold(
            body: Align(
              alignment: AlignmentDirectional.bottomEnd,
              child: Padding(
                padding: EdgeInsets.all(16),
                child: MinimisedButton(),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  container.read(minimisedItemsProvider.notifier).setWebPage((
    kind: MinimisedKind.web,
    id: 'id',
    name: webName,
    detail: null,
    status: MinimisedStatus.idle,
    minimised: true,
  ));
  container.read(chatPlaceProvider.notifier).leaveBehind();
  container
      .read(composerDraftProvider.notifier)
      .set(const TextEditingValue(text: 'hello'));
  await tester.pumpAndSettle();
  return container;
}

void _phone(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
}

void main() {
  for (final style in SmallPlayer.values) {
    testWidgets('${style.name}: a tap fans both out over the button, the last '
        'one nearest, with the ✕ on it', (tester) async {
      final rig = await _pumpBoth(tester, style: style);
      if (style == SmallPlayer.bubble) expect(pillHidden(tester), isFalse);
      final button = tester.getRect(buttonSlot);

      await _open(tester);
      final web = tester.getRect(_row(_web));
      final chat = tester.getRect(_row(_chat));
      expect(web.bottom + 8, chat.top);
      expect(chat.bottom + 12, button.top);
      for (final name in [_web, _chat]) {
        final circle = tester.getRect(_circle(name));
        expect(circle.size, const Size(52, 52));
        expect(circle.center.dx, button.center.dx);
        expect(tester.getRect(_name(name)).right, lessThan(circle.left));
      }
      expect(tester.getRect(_cross), button);
      if (style == SmallPlayer.bubble) expect(pillHidden(tester), isTrue);
      await rig.end();
    });
  }

  for (final (name, onIcon) in [(_web, false), (_chat, true)]) {
    testWidgets('a tap on the ${onIcon ? 'icon' : 'name'} of $name opens it, '
        'and the button leaves the focus there', (tester) async {
      final rig = await _pumpBoth(tester);
      await _open(tester);
      await tester.tap(onIcon ? _circle(name) : _name(name));
      await settleFrames(tester);
      expect(_fan, findsNothing);
      expect(
        name == _web ? webPageFinder : find.byType(ChatPageMobile),
        findsOneWidget,
      );
      expect(focusInButton, isFalse);
      expect(rig.web.views, hasLength(1));
      expect(rig.web.views.single.disposed, isFalse);
      await rig.end();
    });
  }

  testWidgets('Enter opens the nearest one', (tester) async {
    final rig = await _pumpBoth(tester);
    await _open(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settleFrames(tester);
    expect(_fan, findsNothing);
    expect(find.byType(ChatPageMobile), findsOneWidget);
    await rig.end();
  });

  for (final (way, leave) in <(String, Future<void> Function(WidgetTester))>[
    ('Back', (t) => t.binding.handlePopRoute()),
    ('Esc', (t) => t.sendKeyEvent(LogicalKeyboardKey.escape)),
    ('a tap on the ground', (t) => t.tapAt(const Offset(200, 300))),
    ('✕', (t) => t.tap(_cross)),
  ]) {
    testWidgets('$way takes the fan away and keeps both', (tester) async {
      final rig = await _pumpBoth(tester);
      await _open(tester);
      await leave(tester);
      await settleFrames(tester);
      expect(_fan, findsNothing);
      expect(rig.kinds, hasLength(2));
      expect(rig.web.views.single.disposed, isFalse);
      expect(find.byType(ChatPageMobile), findsNothing);
      expect(webPageFinder, findsNothing);
      expect(focusInButton, isTrue);
      expect(_badge, findsOneWidget);
      await rig.end();
    });
  }

  testWidgets('a tap between two rows closes it', (tester) async {
    final rig = await _pumpBoth(tester);
    await _open(tester);
    final x = tester.getCenter(_circle(_web)).dx;
    await tester.tapAt(Offset(x, tester.getRect(_row(_web)).bottom + 4));
    await settleFrames(tester);
    expect(_fan, findsNothing);
    expect(rig.kinds, hasLength(2));
    await rig.end();
  });

  for (final (gone, left) in [
    (MinimisedKind.web, MinimisedKind.chat),
    (MinimisedKind.chat, MinimisedKind.web),
  ]) {
    testWidgets('the fan leaves when the ${gone.name} goes, and the other '
        'stays', (tester) async {
      final rig = await _pumpBoth(tester);
      await _open(tester);
      if (gone == MinimisedKind.web) {
        await rig.app.setInstalledNoSettle(false);
      } else {
        rig.app.container.read(chatPlaceProvider.notifier).putAway();
      }
      await settleFrames(tester);
      expect(find.byType(MinimisedFan, skipOffstage: false), findsNothing);
      expect(rig.kinds, [left]);
      expect(hitButton, findsOneWidget);
      await rig.end();
    });
  }

  testWidgets('a page pushed over the fan takes it away and keeps the focus', (
    tester,
  ) async {
    final rig = await _pumpBoth(tester);
    await _open(tester);
    unawaited(
      Navigator.of(tester.element(_fan), rootNavigator: true).push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('over the fan')),
        ),
      ),
    );
    await settleFrames(tester);
    expect(find.byType(MinimisedFan, skipOffstage: false), findsNothing);
    expect(find.text('over the fan'), findsOneWidget);
    expect(focusInButton, isFalse);

    await tester.binding.handlePopRoute();
    await settleFrames(tester);
    expect(find.text('over the fan'), findsNothing);
    expect(find.byType(MinimisedFan, skipOffstage: false), findsNothing);
    await rig.end();
  });

  testWidgets('a change of window size takes the fan away', (tester) async {
    final rig = await _pumpBoth(tester);
    await _open(tester);
    tester.view.physicalSize = const Size(800, 400);
    await settleFrames(tester);
    expect(_fan, findsNothing);
    expect(rig.kinds, hasLength(2));
    expect(hitButton, findsOneWidget);
    await rig.end();
  });

  testWidgets('a chat that waits is nearest and says so; one that answers only '
      'tells a screen reader', (tester) async {
    final semantics = tester.ensureSemantics();
    final rig = await MinimisedRig.pump(tester, SmallPlayer.card, 400);
    await rig.minimiseChat();
    await rig.openMinimised();
    await _turn(tester, rig.app.container, TurnState.awaitingConfirm);
    await _open(tester);
    expect(
      tester.getRect(_row(_chat)).top,
      greaterThan(tester.getRect(_row(_web)).top),
    );
    expect(_name('· Needs your OK'), findsOneWidget);

    await _turn(tester, rig.app.container, TurnState.streaming);
    expect(
      find.descendant(of: _fan, matching: find.textContaining('Answering')),
      findsNothing,
    );
    expect(_name('· Needs your OK'), findsNothing);
    expect(find.semantics.byLabel('AI chat, Answering, minimised'), findsOne);
    semantics.dispose();
    await rig.end();
  });

  testWidgets('the button wears no number and no dot under the fan', (
    tester,
  ) async {
    final rig = await _pumpBoth(tester);
    await _turn(tester, rig.app.container, TurnState.awaitingConfirm);
    expect(_badge, findsOneWidget);
    expect(_dot, findsOneWidget);
    await _open(tester);
    expect(_fan, findsOneWidget);
    expect(_badge, findsNothing);
    expect(_dot, findsNothing);
    await tester.tap(_cross);
    await settleFrames(tester);
    expect(_badge, findsOneWidget);
    expect(_dot, findsOneWidget);
    await rig.end();
  });

  testWidgets('the button shows no ring under the fan', (tester) async {
    final rig = await _pumpBoth(tester);
    await _turn(tester, rig.app.container, TurnState.streaming);
    expect(_ring, findsOneWidget);
    await _open(tester);
    expect(_fan, findsOneWidget);
    expect(_ring, findsNothing);
    await rig.end();
  });

  testWidgets('the name of what has just landed goes as the fan opens', (
    tester,
  ) async {
    final rig = await MinimisedRig.pump(tester, SmallPlayer.card, 400);
    await rig.openMinimised();
    await rig.minimiseChat(settle: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final beside = find.descendant(of: buttonSlot, matching: find.text(_chat));
    expect(beside, findsOneWidget);
    await tester.tap(hitButton);
    // Well inside its two seconds, past its fade.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(beside, findsNothing);
    await rig.end();
  });

  testWidgets('a hold with two gives the cards and no fan', (tester) async {
    final rig = await _pumpBoth(tester);
    await tester.longPress(hitButton);
    await settleFrames(tester);
    expect(find.text('2 items open'), findsOneWidget);
    expect(_fan, findsNothing);
    await rig.end();
  });

  testWidgets('the fan is a route, each row one button with what it is', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final rig = await _pumpBoth(tester);
    await _turn(tester, rig.app.container, TurnState.awaitingConfirm);
    await _open(tester);
    expect(
      find.semantics.byPredicate((node) {
        final data = node.getSemanticsData();
        return data.label == '2 items minimised' &&
            data.flagsCollection.namesRoute &&
            data.flagsCollection.scopesRoute;
      }),
      findsOne,
    );
    for (final label in [
      'music.example.com, minimised',
      'AI chat, Needs your OK, minimised',
    ]) {
      expect(
        find.semantics.byPredicate((node) {
          final data = node.getSemanticsData();
          return data.label == label &&
              data.flagsCollection.isButton &&
              data.hasAction(SemanticsAction.tap);
        }),
        findsOne,
        reason: label,
      );
    }
    expect(find.semantics.byLabel(_web), findsNothing);
    semantics.dispose();
    await rig.end();
  });

  testWidgets('with animations off all is there at once', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final rig = await _pumpBoth(tester);
    await tester.tap(hitButton);
    await tester.pump();
    for (final name in [_web, _chat]) {
      expect(_opacity(tester, name), 1);
      expect(tester.getSize(_circle(name)), const Size(52, 52));
      expect(tester.getRect(_circle(name)).width, 52);
    }
    await rig.end();
  });

  testWidgets('the nearest one comes in first', (tester) async {
    final rig = await _pumpBoth(tester);
    await tester.tap(hitButton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(_opacity(tester, _web), lessThan(_opacity(tester, _chat)));
    await settleFrames(tester);
    expect(_opacity(tester, _web), 1);
    await rig.end();
  });

  testWidgets('700 × 360: the ✕ is on the button and both can be hit', (
    tester,
  ) async {
    final rig = await _pumpBoth(tester, width: 700);
    tester.view.physicalSize = const Size(700, 360);
    await settleFrames(tester);
    final button = tester.getRect(buttonSlot);
    await _open(tester);
    expect(tester.getRect(_cross), button);
    expect(_row(_web).hitTestable(), findsOneWidget);
    expect(_row(_chat).hitTestable(), findsOneWidget);
    await rig.end();
  });

  testWidgets('right to left, the circles stand over the button and the names '
      'to their right', (tester) async {
    _phone(tester, const Size(400, 800));
    await _pumpAlone(tester, direction: TextDirection.rtl);
    final button = tester.getRect(buttonSlot);
    expect(button.left, 16);
    await tester.tap(find.byType(MinimisedButton));
    await tester.pumpAndSettle();
    expect(tester.getRect(_cross), button);
    for (final name in [_web, _chat]) {
      final circle = tester.getRect(_circle(name));
      expect(circle.center.dx, button.center.dx);
      expect(tester.getRect(_name(name)).left, greaterThan(circle.right));
    }
    // The button's name may still be timing out.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('320 × 480 at 200 % text: the status is whole and both can be '
      'hit', (tester) async {
    _phone(tester, const Size(320, 480));
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final name = 'A very long name of a page ' * 4;
    final container = await _pumpAlone(tester, webName: name);
    (container.read(chatSessionProvider.notifier) as FakeChatSession).setTurn(
      TurnState.awaitingConfirm,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(MinimisedButton));
    await tester.pumpAndSettle();
    final status = tester.getRect(_name('· Needs your OK'));
    expect(status.left, greaterThanOrEqualTo(16));
    expect(status.right, lessThanOrEqualTo(320));
    expect(_row(name).hitTestable(), findsOneWidget);
    expect(_row(_chat).hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('of eight things six show, the others after a scroll', (
    tester,
  ) async {
    _phone(tester, const Size(400, 800));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [pluginIconProvider.overrideWith((ref, id) async => null)],
        child: MaterialApp(
          theme: buildHilodyTheme(brightness: Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: MinimisedFan(
              items: [
                for (var i = 0; i < 8; i++)
                  (
                    kind: MinimisedKind.web,
                    id: '$i',
                    name: 'Page $i',
                    detail: null,
                    status: MinimisedStatus.idle,
                    minimised: true,
                  ),
              ],
              end: 16,
              bottom: 16,
              animation: kAlwaysCompleteAnimation,
              onOpen: (_) {},
              onClose: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Page 7').hitTestable(), findsOneWidget);
    expect(find.text('Page 0').hitTestable(), findsNothing);
    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, 200));
    await tester.pumpAndSettle();
    expect(find.text('Page 0').hitTestable(), findsOneWidget);
  });
}
