import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/loop/loop_state.dart';
import 'package:hilody/src/ai/state/chat_session.dart';
import 'package:hilody/src/ai/state/chat_view/composer_draft.dart';
import 'package:hilody/src/ai/ui/chat_page_mobile.dart';
import 'package:hilody/src/shell/state/chat_place.dart';
import 'package:hilody/src/shell/state/minimised_items.dart';
import 'package:hilody/src/plugins/state/store_ops.dart'
    show pluginIconProvider;
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/src/playback/domain/small_player.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/playback/ui/mini_player.dart';
import 'package:hilody/src/screens/plugins/common/plugin_icon.dart';
import 'package:hilody/src/screens/plugins/plugin_paths.dart';
import 'package:hilody/src/shell/ui/minimised_button.dart';
import 'package:hilody/src/shell/ui/minimised_fan.dart';
import 'package:hilody/src/shell/ui/minimised_look.dart';
import 'package:hilody/src/shell/ui/mobile_dock.dart';
import 'package:hilody/src/shell/ui/mobile_shell.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../ai/ui/support/chat_ui_support.dart';
import '../router/online_over_tabs_support.dart';
import '../support/bottom_bar_finders.dart';
import 'support/bubble_support.dart';
import '../support/icon_button_finders.dart';
import 'support/minimised_support.dart';

void main() {
  for (final style in SmallPlayer.values) {
    for (final width in [400.0, 700.0]) {
      final where = '${style.name} at ${width.toInt()}';
      final bar = width < 600;
      final card = style == SmallPlayer.card;

      testWidgets('$where: the button has its place in the lowest row', (
        tester,
      ) async {
        final rig = await MinimisedRig.pump(tester, style, width);
        final dock = find.byType(MobileDock);
        final heightWithout = bar ? tester.getSize(dock).height : null;
        await rig.openMinimised();

        final button = tester.getRect(buttonSlot);
        expect(hitButton, findsOneWidget);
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
          final rig = await MinimisedRig.pump(tester, style, width);
          await rig.open();
          final read = find.semantics.byLabel(buttonSaid);

          void check() {
            final page = webPageFinder.evaluate().isNotEmpty;
            expect(buttonPainted(tester), !page);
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
              expect(hitButton, findsNothing);
              expect(read, findsNothing);
            }
          }

          await rig.chooseMinimise();
          Rect? last;
          for (var i = 0; i < 180; i++) {
            await tester.pump(minimisedFrame);
            check();
            if (webPageFinder.evaluate().isNotEmpty) {
              last = webPageFrame(tester);
            }
          }
          expect(webPageFinder, findsNothing);
          expect(hitButton, findsOneWidget);
          final button = tester.getRect(buttonSlot);
          if (!still) {
            // The sheet's spring rests within about 1 dp of its end.
            expect(last, rectMoreOrLessEquals(button, epsilon: 1.1));
          }

          await tester.tap(hitButton);
          await tester.pump();
          check();
          expect(webPageFinder, findsOneWidget);
          if (!still) {
            expect(
              webPageFrame(tester),
              rectMoreOrLessEquals(button, epsilon: 1),
            );
          }
          for (var i = 0; i < 180; i++) {
            await tester.pump(minimisedFrame);
            check();
          }
          expect(webPageFinder, findsOneWidget);
          semantics.dispose();
          await rig.end();
        });
      }

      testWidgets('$where: under Now Playing the button goes down with the bar '
          'and comes back', (tester) async {
        final semantics = tester.ensureSemantics();
        final rig = await MinimisedRig.pump(tester, style, width);
        await rig.openMinimised();
        final read = find.semantics.byLabel(buttonSaid);
        final panel = rig.app.container.read(nowPlayingPanelProvider.notifier);
        // Offstage once the panel is fully open.
        final button = find.byType(KMorphTarget, skipOffstage: false);
        final top = tester.getTopLeft(button).dy;
        final barHidden = find.byType(KBottomBar, skipOffstage: false);
        final barTop = bar ? tester.getTopLeft(barHidden).dy : null;
        var lowest = top;

        Future<void> follow() async {
          for (var i = 0; i < 180; i++) {
            await tester.pump(minimisedFrame);
            final dy = tester.getTopLeft(button).dy;
            if (dy > lowest) {
              lowest = dy;
            }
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
        expect(hitButton, findsNothing);

        await tester.binding.handlePopRoute();
        await follow();
        expect(tester.getTopLeft(button).dy, top);
        expect(read, findsOne);
        expect(hitButton, findsOneWidget);
        semantics.dispose();
        await rig.end();
      });

      testWidgets('$where: back from a plugin page the button does not move', (
        tester,
      ) async {
        final rig = await MinimisedRig.pump(tester, style, width);
        await rig.openMinimised();
        final router = GoRouter.of(tester.element(find.byType(MobileShell)));
        unawaited(router.push<void>(PluginPaths.plugin(sourceId)));
        await settleFrames(tester);
        final button = tester.getRect(buttonSlot);
        expect(hitButton, findsOneWidget);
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
          expect(tester.getRect(buttonSlot), button, reason: 'frame $i');
          await tester.pump(minimisedFrame);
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
      final rig = await MinimisedRig.pump(tester, SmallPlayer.bubble, width);
      final without = pillBox(tester).bottom;
      await rig.open();
      expect(pillHidden(tester), isTrue);

      await rig.minimise();
      expect(pillHidden(tester), isFalse);
      // The dock's top: the bar's row, or the lone button.
      final top = width < 600
          ? tester.getRect(bottomBar()).top
          : tester.getRect(buttonSlot).top;
      expect(pillBox(tester).bottom, top - 8);
      expect(pillBox(tester).bottom, width < 600 ? without : lessThan(without));

      unawaited(rig.host.close());
      await settleFrames(tester);
      expect(buttonSlot, findsNothing);
      expect(pillBox(tester).bottom, without);
      await rig.end();
    });
  }

  testWidgets('a lone button on a plugin page: the pill stands above its row, '
      'and drops when the button goes', (tester) async {
    final rig = await MinimisedRig.pump(tester, SmallPlayer.bubble, 400);
    await rig.openMinimised();
    final router = GoRouter.of(tester.element(find.byType(MobileShell)));
    unawaited(router.push<void>(PluginPaths.plugin(sourceId)));
    await settleFrames(tester);
    expect(bottomBar(), findsNothing);
    final button = tester.getRect(buttonSlot);
    expect(button.right, 400 - 16);
    // Centred in a row of the bar's height.
    expect(button.bottom, 800 - 8 - (KLayout.bottomBar - 56) / 2);
    final above = pillBox(tester).bottom;
    expect(above, 800 - 8 - KLayout.bottomBar - 8);

    unawaited(rig.host.close());
    await settleFrames(tester);
    expect(buttonSlot, findsNothing);
    expect(pillBox(tester).bottom, greaterThan(above));
    await rig.end();
  });

  /// The name beside the button, after the page has shrunk into it.
  final name = find.descendant(
    of: buttonSlot,
    matching: find.text('music.example.com'),
  );

  Future<MinimisedRig> shrink(WidgetTester tester) async {
    final rig = await MinimisedRig.pump(tester, SmallPlayer.card, 400);
    await rig.open();
    await rig.chooseMinimise();
    for (var i = 0; i < 180 && !buttonPainted(tester); i++) {
      await tester.pump(minimisedFrame);
    }
    return rig;
  }

  testWidgets('the name shows beside the button for two seconds', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final rig = await shrink(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(name, findsOneWidget);
    // Only the button is read.
    expect(
      find.bySemanticsLabel(RegExp(r'music\.example\.com')),
      findsOneWidget,
    );
    expect(
      tester.getRect(name).right,
      lessThan(tester.getRect(buttonSlot).left),
    );
    expect(tester.getSize(buttonSlot), const Size(56, 56));
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(name, findsNothing);
    semantics.dispose();
    await rig.end();
  });

  testWidgets('opening the page again takes the name away', (tester) async {
    final rig = await shrink(tester);
    await tester.pump(const Duration(milliseconds: 500));
    expect(name, findsOneWidget);
    await tester.tap(hitButton);
    // Well inside the two seconds, past the fade.
    for (var i = 0; i < 30; i++) {
      await tester.pump(minimisedFrame);
    }
    expect(webPageFinder, findsOneWidget);
    expect(
      find
          .text('music.example.com', skipOffstage: false)
          .evaluate()
          .where(
            (e) => e.findAncestorWidgetOfExactType<MinimisedButton>() != null,
          ),
      isEmpty,
    );
    await rig.end();
  });

  testWidgets('the name takes no touch: the bar under it does', (tester) async {
    final rig = await shrink(tester);
    await tester.pump(const Duration(milliseconds: 500));
    final spot = tester.getCenter(name);
    expect(tester.getRect(bottomBar()).contains(spot), isTrue);
    final before = rig.app.base;
    await tester.tapAt(spot);
    await settleFrames(tester);
    expect(rig.app.base, isNot(before));
    await rig.end();
  });

  for (final (why, features) in const [
    ('animations off', FakeAccessibilityFeatures(disableAnimations: true)),
    ('a screen reader', FakeAccessibilityFeatures(accessibleNavigation: true)),
  ]) {
    testWidgets('no name with $why', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue = features;
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      final rig = await MinimisedRig.pump(tester, SmallPlayer.card, 400);
      await rig.open();
      await rig.chooseMinimise();
      for (var i = 0; i < 100; i++) {
        await tester.pump(minimisedFrame);
        expect(name, findsNothing);
      }
      expect(hitButton, findsOneWidget);
      await rig.end();
    });
  }

  final badge = find.descendant(
    of: buttonSlot,
    matching: find.byType(KCoverNumberBadge),
  );

  for (final style in SmallPlayer.values) {
    testWidgets('${style.name}: the number shows from two, and a tap then '
        'fans them out, not a page', (tester) async {
      final semantics = tester.ensureSemantics();
      final rig = await MinimisedRig.pump(tester, style, 400);
      await rig.openMinimised();
      expect(badge, findsNothing);

      await rig.minimiseChat();
      expect(tester.widget<KCoverNumberBadge>(badge).number, 2);
      expect(find.bySemanticsLabel('2 items minimised'), findsOneWidget);

      // On the badge itself: it takes no touch of the button's.
      await tester.tapAt(tester.getCenter(badge));
      await settleFrames(tester);
      for (final name in ['music.example.com', 'AI chat']) {
        expect(
          find.descendant(
            of: find.byType(MinimisedFan),
            matching: find.text(name),
          ),
          findsOneWidget,
        );
      }
      expect(find.text('2 items open'), findsNothing);
      expect(webPageFinder, findsNothing);
      expect(find.byType(ChatPageMobile), findsNothing);
      semantics.dispose();
      await rig.end();
    });
  }

  testWidgets('the number stays as big at a large text size', (tester) async {
    final rig = await MinimisedRig.pump(tester, SmallPlayer.card, 400);
    await rig.openMinimised();
    await rig.minimiseChat();
    final size = tester.getSize(badge);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await settleFrames(tester);
    expect(MediaQuery.textScalerOf(tester.element(buttonSlot)).scale(10), 20);
    expect(tester.getSize(badge), size);
    await rig.end();
  });

  testWidgets('a lone chat: a tap opens it, and it offers its close to a '
      'screen reader', (tester) async {
    final semantics = tester.ensureSemantics();
    final rig = await MinimisedRig.pump(tester, SmallPlayer.card, 400);
    await rig.minimiseChat();
    expect(badge, findsNothing);
    final said = find.semantics.byLabel('AI chat, minimised');
    expect(said, findsOne);

    await tester.tap(hitButton);
    await settleFrames(tester);
    expect(find.byType(ChatPageMobile), findsOneWidget);
    // Not Back: on an idle chat that closes it for good.
    await tester.tap(byIconButton('Minimise'));
    await settleFrames(tester);

    tester.semantics.performAction(
      said,
      SemanticsAction.customAction,
      args: CustomSemanticsAction.getIdentifier(
        const CustomSemanticsAction(label: 'Close chat'),
      ),
    );
    await settleFrames(tester);
    expect(buttonSlot, findsNothing);
    expect(rig.kinds, isEmpty);
    semantics.dispose();
    await rig.end();
  });

  testWidgets('a chat that waits keeps the button when a page is minimised '
      'after it', (tester) async {
    final rig = await MinimisedRig.pump(tester, SmallPlayer.card, 400);
    await rig.minimiseChat();
    (rig.app.container.read(chatSessionProvider.notifier) as FakeChatSession)
        .setTurn(TurnState.awaitingConfirm);
    await settleFrames(tester);
    await rig.open();
    await rig.chooseMinimise();
    // Nor is the page's name shown beside the chat's icon.
    for (var frame = 0; frame < 20; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
      expect(name, findsNothing);
    }
    expect(rig.kinds, [MinimisedKind.web, MinimisedKind.chat]);
    final icon = find.descendant(
      of: buttonSlot,
      matching: find.byType(MinimisedIcon),
    );
    expect(tester.widget<MinimisedIcon>(icon).item.kind, MinimisedKind.chat);
    await rig.end();
  });

  testWidgets('the name of the second thing shows too', (tester) async {
    final rig = await MinimisedRig.pump(tester, SmallPlayer.card, 400);
    await rig.openMinimised();
    await tester.pump(const Duration(seconds: 3));
    await settleFrames(tester);
    final chat = find.descendant(
      of: buttonSlot,
      matching: find.text('AI chat'),
    );
    expect(chat, findsNothing);
    // The name stays for two seconds: look in the middle of them.
    await rig.minimiseChat(settle: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(chat, findsOneWidget);
    await rig.end();
  });

  testWidgets('dark and right to left, the number stands in the top end '
      'corner', (tester) async {
    final container = ProviderContainer(
      overrides: chatUiOverrides(session: FakeChatSession()),
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildHilodyTheme(brightness: Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Directionality(
            textDirection: TextDirection.rtl,
            child: KMorphSheet(
              behind: Scaffold(body: Center(child: MinimisedButton())),
            ),
          ),
        ),
      ),
    );
    container.read(minimisedItemsProvider.notifier).setWebPage((
      kind: MinimisedKind.web,
      id: 'id',
      name: 'Top songs',
      detail: null,
      status: MinimisedStatus.idle,
      minimised: true,
    ));
    container.read(chatPlaceProvider.notifier).leaveBehind();
    container
        .read(composerDraftProvider.notifier)
        .set(const TextEditingValue(text: 'hello'));
    await tester.pumpAndSettle();
    expect(tester.widget<KCoverNumberBadge>(badge).number, 2);
    final button = tester.getCenter(buttonSlot);
    expect(tester.getCenter(badge).dx, lessThan(button.dx));
    expect(tester.getCenter(badge).dy, lessThan(button.dy));
    // The name may still be timing out.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('right to left, the name stands on the other side', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final container = ProviderContainer(
      overrides: [pluginIconProvider.overrideWith((ref, id) async => null)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildHilodyTheme(brightness: Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Directionality(
            textDirection: TextDirection.rtl,
            child: KMorphSheet(
              behind: Scaffold(body: Center(child: MinimisedButton())),
            ),
          ),
        ),
      ),
    );
    void set({required bool minimised}) =>
        container.read(minimisedItemsProvider.notifier).setWebPage((
          kind: MinimisedKind.web,
          id: 'id',
          name: 'Top songs',
          detail: null,
          status: MinimisedStatus.idle,
          minimised: minimised,
        ));
    set(minimised: false);
    await tester.pump();
    set(minimised: true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(
      tester.getRect(find.text('Top songs')).left,
      greaterThan(tester.getRect(find.byType(MinimisedButton)).right),
    );
    expect(find.bySemanticsLabel('Top songs'), findsNothing);
    semantics.dispose();
    // Ends with its timer running: dispose has to cancel it.
    await tester.pumpWidget(const SizedBox());
  });
}
