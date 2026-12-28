import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/hilody.dart';
import 'package:hilody/src/ai/ai_extension.dart';
import 'package:hilody/src/ai/domain/loop/loop_state.dart';
import 'package:hilody/src/ai/state/chat_session.dart';
import 'package:hilody/src/ai/ui/chat_page_mobile.dart';
import 'package:hilody/src/playback/domain/small_player.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/shell/state/chat_place.dart';
import 'package:hilody/src/shell/state/minimised_items.dart';
import 'package:hilody/src/shell/ui/minimised_button.dart';
import 'package:hilody/src/shell/ui/mobile_dock.dart';
import 'package:hilody/src/shell/ui/mobile_shell.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../ai/ui/support/chat_ui_support.dart';
import '../support/app_harness.dart';
import '../support/icon_button_finders.dart';
import 'support/minimised_support.dart';
import 'support/wide_dock_support.dart';

final _ring = find.descendant(of: buttonSlot, matching: find.byType(KSpinner));
final _dot = find.byKey(const ValueKey('minimised-dot'));

/// The colour of the painted dot; null with none.
Color? _dotColor(WidgetTester tester) => _dot.evaluate().isEmpty
    ? null
    : (tester
                  .widget<DecoratedBox>(
                    find.descendant(
                      of: _dot,
                      matching: find.byType(DecoratedBox),
                    ),
                  )
                  .decoration
              as BoxDecoration)
          .color;

double _dotOpacity(WidgetTester tester) => tester
    .widget<FadeTransition>(
      find.descendant(of: _dot, matching: find.byType(FadeTransition)),
    )
    .opacity
    .value;

ColorScheme _scheme(WidgetTester tester) =>
    Theme.of(tester.element(buttonSlot)).colorScheme;

FakeChatSession _session(ProviderContainer c) =>
    c.read(chatSessionProvider.notifier) as FakeChatSession;

Future<void> _turn(
  WidgetTester tester,
  ProviderContainer c,
  TurnState turn,
) async {
  _session(c).setTurn(turn);
  await settleFrames(tester);
}

void _still(WidgetTester tester) {
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
}

/// A minimised web page and a minimised chat, one of them in front.
Future<MinimisedRig> _both(
  WidgetTester tester, {
  required bool webFront,
}) async {
  final rig = await MinimisedRig.pump(tester, SmallPlayer.card, 400);
  if (webFront) {
    await rig.minimiseChat();
    await rig.openMinimised();
  } else {
    await rig.openMinimised();
    await rig.minimiseChat();
  }
  return rig;
}

Future<MinimisedRig> _lone(WidgetTester tester) async {
  final rig = await MinimisedRig.pump(tester, SmallPlayer.card, 400);
  await rig.minimiseChat();
  return rig;
}

/// What a screen reader was told to announce.
List<String> _announced(WidgetTester tester) {
  final said = <String>[];
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockDecodedMessageHandler<Object?>(
    SystemChannels.accessibility,
    (message) async {
      final map = message as Map<Object?, Object?>?;
      if (map?['type'] == 'announce') {
        said.add(
          (map!['data']! as Map<Object?, Object?>)['message']! as String,
        );
      }
      return null;
    },
  );
  addTearDown(
    () => messenger.setMockDecodedMessageHandler<Object?>(
      SystemChannels.accessibility,
      null,
    ),
  );
  return said;
}

const _needsYou = 'AI chat needs your OK';

void main() {
  for (final motion in [true, false]) {
    for (final webFront in [false, true]) {
      final where = [
        if (webFront) 'the web page in front' else 'the chat in front',
        if (motion) 'with motion' else 'with animations off',
      ].join(', ');

      for (final (name, turns, word) in <(String, List<TurnState>, String?)>[
        ('streaming', [TurnState.streaming], 'Answering'),
        ('running tools', [TurnState.runningTools], 'Answering'),
        (
          'waiting for permission',
          [TurnState.awaitingConfirm],
          'Needs your OK',
        ),
        ('answered', [TurnState.streaming, TurnState.idle], 'Answered'),
        ('failed', [TurnState.streaming, TurnState.error], 'Failed'),
        ('idle', [TurnState.idle], null),
      ]) {
        testWidgets('$name, $where', (tester) async {
          if (!motion) _still(tester);
          final semantics = tester.ensureSemantics();
          final rig = await _both(tester, webFront: webFront);
          final c = rig.app.container;
          for (final turn in turns) {
            await _turn(tester, c, turn);
          }

          final needs = turns.last == TurnState.awaitingConfirm;
          final answering = word == 'Answering';
          // A chat that needs the user comes to the front.
          final chatFront = !webFront || needs;
          expect(
            rig.kinds.last,
            chatFront ? MinimisedKind.chat : MinimisedKind.web,
          );
          final ring = answering && motion && chatFront;
          expect(_ring, ring ? findsOneWidget : findsNothing);
          if (ring) {
            expect(
              tester.widget<KSpinner>(_ring).color,
              _scheme(tester).primary,
            );
          }
          expect(
            _dotColor(tester),
            word == null || ring
                ? null
                : needs
                ? _scheme(tester).error
                : _scheme(tester).primary,
          );
          if (_dot.evaluate().isNotEmpty) {
            final before = _dotOpacity(tester);
            await tester.pump(const Duration(milliseconds: 300));
            expect(
              _dotOpacity(tester),
              answering && motion ? isNot(before) : before,
            );
          }
          expect(
            find.bySemanticsLabel(
              word == null
                  ? '2 items minimised'
                  : 'AI chat, $word, 2 items minimised',
            ),
            findsOneWidget,
          );
          semantics.dispose();
          await rig.end();
        });
      }
    }
  }

  testWidgets('a lone chat says its status, and its card does', (tester) async {
    final semantics = tester.ensureSemantics();
    final rig = await _lone(tester);
    await _turn(tester, rig.app.container, TurnState.streaming);
    expect(
      find.bySemanticsLabel('AI chat, Answering, minimised'),
      findsOneWidget,
    );
    await tester.longPress(hitButton);
    await settleFrames(tester);
    expect(find.textContaining('Answering'), findsOneWidget);
    semantics.dispose();
    await rig.end();
  });

  for (final end in [TurnState.idle, TurnState.error]) {
    testWidgets('the dot of an unseen ${end.name} goes once the chat was '
        'opened', (tester) async {
      final rig = await _lone(tester);
      final c = rig.app.container;
      await _turn(tester, c, TurnState.streaming);
      await _turn(tester, c, end);
      expect(_dot, findsOneWidget);

      await tester.tap(hitButton);
      await settleFrames(tester);
      expect(find.byType(ChatPageMobile), findsOneWidget);
      await tester.tap(byIconButton('Minimise'));
      await settleFrames(tester);
      expect(hitButton, findsOneWidget);
      expect(_dot, findsNothing);
      await rig.end();
    });
  }

  testWidgets('an answer that ends while the shell sleeps under a page still '
      'shows its dot, and a permission is said from there', (tester) async {
    final said = _announced(tester);
    final rig = await _lone(tester);
    final c = rig.app.container;
    await _turn(tester, c, TurnState.streaming);
    final navigator = c
        .read(routerProvider)
        .routerDelegate
        .navigatorKey
        .currentState!;
    unawaited(
      navigator.push(MaterialPageRoute<void>(builder: (_) => const Scaffold())),
    );
    await settleFrames(tester);
    // The ring of a covered shell costs no frame.
    expect(tester.hasRunningAnimations, isFalse);

    await _turn(tester, c, TurnState.awaitingConfirm);
    expect(said, [_needsYou]);
    await _turn(tester, c, TurnState.idle);
    navigator.pop();
    await settleFrames(tester);
    expect(_dotColor(tester), _scheme(tester).primary);
    await rig.end();
  });

  testWidgets('a permission is announced once', (tester) async {
    final said = _announced(tester);
    final rig = await _both(tester, webFront: true);
    final c = rig.app.container;
    await _turn(tester, c, TurnState.streaming);
    expect(said, isEmpty);
    await _turn(tester, c, TurnState.awaitingConfirm);
    expect(said, [_needsYou]);
    // The web page brought back and minimised again changes the list.
    await tester.tap(hitButton);
    await settleFrames(tester);
    await tester.tap(find.textContaining('music.example.com').hitTestable());
    await settleFrames(tester);
    await rig.minimise();
    expect(said, [_needsYou]);
    await rig.end();
  });

  testWidgets('a permission the user left waiting is not announced', (
    tester,
  ) async {
    final said = _announced(tester);
    final rig = await _lone(tester);
    final c = rig.app.container;
    final place = c.read(chatPlaceProvider.notifier);
    place.opened();
    await _turn(tester, c, TurnState.awaitingConfirm);
    place.left();
    await settleFrames(tester);
    place.landed();
    await settleFrames(tester);
    expect(_dotColor(tester), _scheme(tester).error);
    expect(said, isEmpty);
    await rig.end();
  });

  testWidgets('the ring costs no frame while the button is not seen', (
    tester,
  ) async {
    final rig = await _lone(tester);
    final c = rig.app.container;
    await _turn(tester, c, TurnState.streaming);
    expect(tester.hasRunningAnimations, isTrue);

    // Under the keyboard.
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await settleFrames(tester);
    expect(tester.hasRunningAnimations, isFalse);
    tester.view.resetViewInsets();
    await settleFrames(tester);
    expect(tester.hasRunningAnimations, isTrue);

    // Under Now Playing.
    c.read(nowPlayingPanelProvider.notifier).open();
    await settleFrames(tester);
    expect(tester.hasRunningAnimations, isFalse);
    await rig.end();
  });

  testWidgets('a folded dock stops the ring', (tester) async {
    final c = await pumpHilodyApp(
      tester,
      width: 400,
      extensions: const [StatefulNav(), AiExtension()],
      overrides: [
        ...chatUiOverrides(session: FakeChatSession()),
        chatHostOverride,
        hasCurrentTrackProvider.overrideWith((ref) => true),
      ],
    );
    c.read(chatPlaceProvider.notifier).leaveBehind();
    _session(c).setTurn(TurnState.streaming);
    await settleFrames(tester);
    expect(tester.hasRunningAnimations, isTrue);

    await tester.dragFrom(const Offset(200, 300), const Offset(0, -200));
    await settleFrames(tester);
    expect(tester.hasRunningAnimations, isFalse);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('a name that timed out in a folded dock does not come back', (
    tester,
  ) async {
    final c = await pumpHilodyApp(
      tester,
      width: 400,
      extensions: const [StatefulNav(), AiExtension()],
      overrides: [
        ...chatUiOverrides(session: FakeChatSession()),
        chatHostOverride,
        hasCurrentTrackProvider.overrideWith((ref) => true),
      ],
    );
    final name = find.descendant(
      of: find.byType(MinimisedButton),
      matching: find.byType(Text),
    );
    // The name is for a landing the button sees: build the button first.
    final place = c.read(chatPlaceProvider.notifier)..opened();
    _session(c).setTurn(TurnState.streaming);
    await settleFrames(tester);
    place
      ..left()
      ..landed();
    await tester.pump();
    // All in before the fold: one still at the start of its fade would be
    // gone at once.
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    final fade = find.ancestor(of: name, matching: find.byType(FadeTransition));
    expect(tester.widget<FadeTransition>(fade.first).opacity.value, 1);

    final log = <String>[];
    void note(String at) {
      final button = tester.element(find.byType(MinimisedButton));
      final fades = [
        for (final f in find.ancestor(of: find.descendant(of: find.byType(MinimisedButton), matching: find.byType(Text), skipOffstage: false), matching: find.byType(FadeTransition), skipOffstage: false).evaluate())
          (f.widget as FadeTransition).opacity.value,
      ];
      log.add('$at: ticker ${TickerMode.valuesOf(button).enabled}, '
          'names ${name.evaluate().length}, fades $fades, '
          'running ${tester.hasRunningAnimations}');
    }

    bool folded() => tester
        .element(find.byType(MobileDock))
        .getInheritedWidgetOfExactType<KDockFold>()!
        .folded;
    await tester.dragFrom(const Offset(200, 300), const Offset(0, -200));
    await tester.pump();
    expect(folded(), isTrue);
    note('folded');
    await tester.pump(const Duration(milliseconds: 500));
    note('after 500');
    await tester.pump(const Duration(seconds: 3));
    note('after 3 s');
    await tester.dragFrom(const Offset(200, 300), const Offset(0, 200));
    await tester.pump();
    expect(folded(), isFalse);
    note('unfolded');
    fail(log.join('\n'));
    expect(name, findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('streaming rebuilds neither shell, dock nor button; a status '
      'only the button', (tester) async {
    final rig = await _lone(tester);
    final c = rig.app.container;
    await _turn(tester, c, TurnState.streaming);
    var shell = 0;
    var button = 0;
    debugOnRebuildDirtyWidget = (e, _) {
      if (e.widget is MobileShell || e.widget is MobileDock) shell++;
      if (e.widget is MinimisedButton) button++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    for (var i = 1; i <= 20; i++) {
      c.read(fakeLiveTextProvider.notifier).set('word ' * i);
      c.read(fakeChatMessagesProvider.notifier).set([chatMessage(i)]);
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect((shell, button), (0, 0));

    await _turn(tester, c, TurnState.awaitingConfirm);
    expect(shell, 0);
    expect(button, greaterThan(0));
    debugOnRebuildDirtyWidget = null;
    await rig.end();
  });
}
