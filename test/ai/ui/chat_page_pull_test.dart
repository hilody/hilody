import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show TextField;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/hilody.dart';
import 'package:hilody/src/ai/ai_extension.dart';
import 'package:hilody/src/ai/domain/conversation/ai_message.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/state/chat_view/chat_view_state.dart';
import 'package:hilody/src/ai/ui/chat_header_title.dart';
import 'package:hilody/src/ai/ui/chat_page_mobile.dart';
import 'package:hilody/src/ai/ui/chat_surface.dart';
import 'package:hilody/src/ai/ui/composer/composer_field.dart';
import 'package:hilody/src/ai/ui/composer/variable_list.dart';
import 'package:hilody/src/ai/ui/empty_states.dart';
import 'package:hilody/src/ai/ui/history_page.dart';
import 'package:hilody/src/ai/ui/message_list.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/domain/now_playing.dart';
import 'package:hilody/src/playback/state/now_playing_panel.dart';
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/mobile_now_playing.dart';
import 'package:hilody/src/screens/now_playing/ui/mobile/now_playing_cover.dart';
import 'package:hilody/src/screens/screens_extension.dart';
import 'package:hilody/src/shell/state/right_panel.dart';
import 'package:hilody/src/shell/ui/chat_host_shell.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../shell/support/player_panel_harness.dart';
import '../../support/app_harness.dart';
import '../../support/icon_button_finders.dart';
import '../../support/nav_fixture.dart';
import 'support/chat_ui_support.dart';

final _page = find.byType(ChatPageMobile);
final _title = find.byType(ChatHeaderTitle);
const _distance = KPanelFeel.commitDistance;

Future<ProviderContainer> _open(
  WidgetTester t,
  double width, {
  bool withPlugin = true,
  bool deepLink = false,
  bool playing = false,
}) async {
  final c = await pumpHilodyApp(
    t,
    width: width,
    extensions: [
      if (playing) const ScreensExtension() else const NavFixture(),
      const AiExtension(),
    ],
    nowPlaying: playing
        ? const NowPlaying(entryId: 1, trackId: TrackId(1), index: 0, length: 1)
        : NowPlaying.none,
    overrides: [
      ...chatUiOverrides(session: FakeChatSession(), withPlugin: withPlugin),
      chatHostOverride,
    ],
  );
  if (playing) {
    c.read(nowPlayingPanelProvider.notifier).open(animate: false);
    await t.pump();
    await settlePanel(t);
  }
  final router = c.read(routerProvider);
  if (deepLink) {
    router.go('/chat');
  } else {
    openChatPage(router);
  }
  await t.pumpAndSettle();
  expect(chatPageOnTop(router), isTrue);
  return c;
}

double _height(WidgetTester t) =>
    t.view.physicalSize.height / t.view.devicePixelRatio;

double _value(WidgetTester t) =>
    ModalRoute.of(t.element(_page))!.animation!.value;

Future<TestGesture> _drag(WidgetTester t, Finder target, double dy) async {
  final finger = await t.startGesture(t.getCenter(target));
  await finger.moveBy(Offset(0, dy));
  await t.pump();
  return finger;
}

Future<void> _staysPut(WidgetTester t, Finder target) async {
  final finger = await _drag(t, target, 150);
  expect(_value(t), 1);
  expect(t.getTopLeft(_page).dy, 0);
  await finger.up();
  await t.pumpAndSettle();
}

void _closed(ProviderContainer c) {
  expect(chatPageOnTop(c.read(routerProvider)), isFalse);
  expect(find.byType(ChatPageMobile, skipOffstage: false), findsNothing);
}

void main() {
  for (final width in [400.0, 800.0]) {
    group('$width wide', () {
      testWidgets(
        'header springs back short, closes past the threshold and restores taps',
        (t) async {
          final c = await _open(t, width);
          final short = await _drag(t, _title, _distance - 10);
          expect(t.getTopLeft(_page).dy, closeTo(_distance - 10, 1e-5));
          await short.up();
          await t.pumpAndSettle();
          expect(_value(t), 1);

          await t.enterText(find.byType(TextField), '{{');
          await t.pumpAndSettle();
          expect(find.byType(VariableList), findsOneWidget);
          final long = await _drag(t, _title, _distance + 1);
          await long.up();
          await t.pumpAndSettle();
          _closed(c);
          expect(find.byType(VariableList), findsNothing);
          await t.tap(byIconButton('AI chat'));
          await t.pumpAndSettle();
          expect(_page, findsOneWidget);
        },
      );

      testWidgets('a short fast header flick closes the chat', (t) async {
        final c = await _open(t, width);
        // Keep all 20 dp in the velocity tracker's sample window.
        final finger = await t.startGesture(t.getCenter(_title));
        for (var i = 1; i <= 5; i++) {
          await finger.moveBy(
            const Offset(0, 4),
            timeStamp: Duration(microseconds: (i * 4 * 1000000 / 600).round()),
          );
        }
        await t.pump();
        expect(t.getTopLeft(_page).dy, closeTo(20, 1e-5));
        await finger.up(timeStamp: const Duration(milliseconds: 34));
        await t.pumpAndSettle();
        _closed(c);
      });

      testWidgets('the page below paints only while pulling', (t) async {
        await _open(t, width);
        expect(find.text('page /', skipOffstage: false), findsOneWidget);
        expect(find.text('page /'), findsNothing);
        final finger = await _drag(t, _title, _height(t) / 2);
        expect(_value(t), 0.5);
        expect(find.text('page /'), findsOneWidget);
        await finger.cancel();
        await t.pumpAndSettle();
        expect(find.text('page /'), findsNothing);
      });

      testWidgets('messages scroll without pulling at the top or halfway', (
        t,
      ) async {
        final c = await _open(t, width);
        c.read(fakeChatMessagesProvider.notifier).set([
          for (var i = 1; i <= 40; i++)
            chatMessage(
              i,
              role: AiMessageRole.user,
              parts: [TextPart('Question $i')],
            ),
        ]);
        await t.pumpAndSettle();
        final list = find.byType(ChatMessageList);
        final scroll = find.descendant(
          of: list,
          matching: find.byType(Scrollable),
        );
        final position = t.state<ScrollableState>(scroll.first).position;
        position.jumpTo(position.minScrollExtent);
        await t.pumpAndSettle();
        expect(position.pixels, position.minScrollExtent);
        await _staysPut(t, list);
        position.jumpTo(position.maxScrollExtent / 2);
        await t.pumpAndSettle();
        final before = position.pixels;
        await _staysPut(t, list);
        expect(position.pixels, lessThan(before));
      });

      for (final target in [
        ChatEmptyGreeting,
        ChatNoPluginGuide,
        ComposerField,
      ]) {
        testWidgets('dragging $target leaves the page still', (t) async {
          await _open(t, width, withPlugin: target != ChatNoPluginGuide);
          await _staysPut(t, find.byType(target));
        });
      }

      testWidgets('the variable list stays through a pull and a scroll', (
        t,
      ) async {
        final c = await _open(t, width);
        c.read(fakeChatMessagesProvider.notifier).set([
          for (var i = 1; i <= 40; i++)
            chatMessage(
              i,
              role: AiMessageRole.user,
              parts: [TextPart('Question $i')],
            ),
        ]);
        await t.pumpAndSettle();
        await t.enterText(find.byType(TextField), '{{');
        await t.pumpAndSettle();
        final list = find.byType(VariableList);
        final rest = t.getTopLeft(list);

        final finger = await _drag(t, _title, 50);
        await t.pump(const Duration(milliseconds: 300));
        expect(t.getTopLeft(list), rest + const Offset(0, 50));
        await finger.up();
        await t.pumpAndSettle();
        expect(t.getTopLeft(list), rest);

        await t.dragFrom(
          t.getTopLeft(find.byType(ChatMessageList)) + const Offset(20, 20),
          const Offset(0, 100),
        );
        await t.pumpAndSettle();
        expect(list, findsOneWidget);
      });

      testWidgets('History pulls the whole chat, Back leaves only History', (
        t,
      ) async {
        final c = await _open(t, width);
        c.read(chatViewProvider.notifier).openHistory();
        await t.pumpAndSettle();
        final header = find.byType(ChatHistoryHeader);
        await _staysPut(t, find.byType(ChatHistoryPage));
        final short = await _drag(t, header, _distance - 10);
        expect(_value(t), lessThan(1));
        await short.up();
        await t.pumpAndSettle();
        expect(_value(t), 1);
        expect(header, findsOneWidget);

        final long = await _drag(t, header, _distance + 1);
        await long.up();
        await t.pumpAndSettle();
        _closed(c);
        openChatPage(c.read(routerProvider));
        await t.pumpAndSettle();
        expect(header, findsOneWidget);
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
        expect(_title, findsOneWidget);
        expect(header, findsNothing);
      });

      testWidgets('a rename keeps focus and disables header pulls', (t) async {
        await _open(t, width);
        await t.tap(find.descendant(of: _title, matching: find.byType(Text)));
        await t.pumpAndSettle();
        final field = find.descendant(
          of: _title,
          matching: find.byType(EditableText),
        );
        final focus = t.widget<EditableText>(field).focusNode;
        expect(focus.hasFocus, isTrue);
        await _staysPut(t, field);
        expect(focus.hasFocus, isTrue);
      });

      testWidgets(
        'the keyboard leaves pull distance and composer focus intact until pop',
        (t) async {
          final c = await _open(t, width);
          final focus = t
              .widget<ComposerField>(find.byType(ComposerField))
              .focusNode;
          // ComposerField is the whole message box; the tap goes to the field.
          await t.tap(find.byType(TextField));
          t.view.viewInsets = FakeViewPadding(
            bottom: 300 * t.view.devicePixelRatio,
          );
          await t.pumpAndSettle();
          expect(focus.hasFocus, isTrue);
          final height = _height(t);
          final short = await _drag(t, _title, 50);
          expect(_value(t), closeTo(1 - 50 / height, 1e-6));
          expect(focus.hasFocus, isTrue);
          await short.up();
          await t.pumpAndSettle();
          expect(focus.hasFocus, isTrue);

          final full = await _drag(t, _title, height);
          expect(_value(t), 0);
          expect(t.getTopLeft(_page).dy, greaterThanOrEqualTo(height));
          await full.up();
          await t.pumpAndSettle();
          _closed(c);
          expect(focus.hasFocus, isFalse);
        },
      );

      testWidgets('a deep link cannot pull and the close button goes home', (
        t,
      ) async {
        final c = await _open(t, width, deepLink: true);
        expect(c.read(routerProvider).canPop(), isFalse);
        await _staysPut(t, _title);
        await t.tap(byIconButton('Close chat'));
        await t.pumpAndSettle();
        _closed(c);
        expect(find.text('page /'), findsOneWidget);
      });

      testWidgets(
        'Now Playing shows through and accepts a drag after dismissal',
        (t) async {
          final c = await _open(t, width, playing: true);
          expect(panelState(t).value, 1);
          expect(find.byType(MobileNowPlaying), findsNothing);
          final finger = await _drag(t, _title, _height(t) / 2);
          expect(_value(t), 0.5);
          expect(find.byType(MobileNowPlaying), findsOneWidget);
          await finger.up();
          await t.pumpAndSettle();
          _closed(c);
          expect(panelState(t).value, 1);
          // The cover also takes sideways drags: the first move picks the axis.
          final panel = await _drag(t, find.byType(NowPlayingCover), 40);
          await panel.moveBy(const Offset(0, 150));
          await t.pump();
          expect(panelState(t).value, lessThan(1));
          await panel.up();
          await settlePanel(t);
        },
      );

      testWidgets(
        'widening mid-pull hands off to the pane and removes the route',
        (t) async {
          final c = await _open(t, width);
          final finger = await _drag(t, _title, 50);
          expect(_value(t), lessThan(1));
          t.view.physicalSize = const Size(1280, 800);
          await t.pumpAndSettle();
          _closed(c);
          expect(c.read(rightPanelProvider), RightPanelKind.chat);
          expect(find.byType(ChatSurface), findsOneWidget);
          await finger.up();
          await t.pumpAndSettle();
          _closed(c);
        },
      );

      testWidgets('reduced motion closes immediately by button or release', (
        t,
      ) async {
        t.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
        final c = await _open(t, width);
        await t.tap(byIconButton('Close chat'));
        await t.pump();
        await t.pump();
        _closed(c);
        openChatPage(c.read(routerProvider));
        await t.pumpAndSettle();
        final finger = await _drag(t, _title, _distance + 1);
        expect(_value(t), lessThan(1));
        await finger.up();
        await t.pump();
        await t.pump();
        _closed(c);
      });
    });
  }
}
