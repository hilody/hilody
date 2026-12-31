import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/loop/loop_state.dart';
import 'package:hilody/src/ai/domain/output/chat_readiness.dart';
import 'package:hilody/src/ai/domain/settings/prompt_template.dart';
import 'package:hilody/src/ai/state/chat_session.dart';
import 'package:hilody/src/ai/state/chat_attachments.dart';
import 'package:hilody/src/ai/state/chat_view/composer_draft.dart';
import 'package:hilody/src/ai/state/chat_view/composer_inputs.dart';
import 'package:hilody/src/ai/ui/composer/composer.dart';
import 'package:hilody/src/ai/ui/composer/composer_buttons.dart';
import 'package:hilody/src/ai/ui/composer/fold_size.dart';
import 'package:material_ui/material_ui.dart';

import '../support/chat_ui_support.dart';
import 'composer_harness.dart';

const _phone = Size(400, 800);

/// The form on screen: the options button is only in the whole box.
void _expectFolded(bool folded) =>
    expect(optionsButton, folded ? findsNothing : findsOneWidget);

State<EditableText> _editable(WidgetTester tester) =>
    tester.state<EditableTextState>(find.byType(EditableText));

double _height(WidgetTester tester) =>
    tester.getSize(find.byType(FoldSize)).height;

void main() {
  group('leaving the field', () {
    FocusNode focusOf(WidgetTester tester) =>
        tester.widget<TextField>(find.byType(TextField)).focusNode!;

    /// A message list above the box, with a button in it.
    Future<(ComposerSetup, List<String>)> pump(WidgetTester tester) async {
      final taps = <String>[];
      final setup = await pumpComposer(
        tester,
        size: _phone,
        above: ListView(
          children: [
            for (var i = 0; i < 30; i++)
              TextButton(
                onPressed: () => taps.add('allow $i'),
                child: Text('Allow $i'),
              ),
          ],
        ),
      );
      await focusComposer(tester);
      return (setup, taps);
    }

    testWidgets('a tap outside folds an empty box, and reaches its target', (
      tester,
    ) async {
      final (_, taps) = await pump(tester);
      await tester.tap(find.text('Allow 1'));
      await tester.pumpAndSettle();
      expect(taps, ['allow 1']);
      expect(focusOf(tester).hasFocus, isFalse);
      _expectFolded(true);
    });

    testWidgets('a mouse click outside does the same', (tester) async {
      final (_, taps) = await pump(tester);
      await tester.tap(find.text('Allow 1'), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(taps, ['allow 1']);
      _expectFolded(true);
    });

    testWidgets('a tap outside keeps a box with a draft whole', (tester) async {
      await pump(tester);
      await typeInComposer(tester, 'abc');
      await tester.tap(find.text('Allow 1'));
      await tester.pumpAndSettle();
      expect(focusOf(tester).hasFocus, isFalse);
      _expectFolded(false);
    });

    testWidgets('the keyboard closed by Back folds an empty box only', (
      tester,
    ) async {
      Future<void> keyboard(double height) async {
        tester.view.viewInsets = FakeViewPadding(bottom: height);
        await tester.pumpAndSettle();
      }

      await pump(tester);
      await typeInComposer(tester, 'abc');
      await keyboard(300);
      await keyboard(0);
      expect(focusOf(tester).hasFocus, isTrue);
      await typeInComposer(tester, '');
      await keyboard(300);
      // Still on its way down.
      await keyboard(100);
      expect(focusOf(tester).hasFocus, isTrue);
      await keyboard(0);
      expect(focusOf(tester).hasFocus, isFalse);
      _expectFolded(true);
    });

    testWidgets('a sent message folds the box; a refused one keeps the focus', (
      tester,
    ) async {
      final setup = await pumpComposer(tester, size: _phone);
      await focusComposer(tester);
      setup.session.sendResult = const SendFailed();
      await typeInComposer(tester, 'hello');
      await tester.tap(find.byTooltip('Send'));
      await tester.pumpAndSettle();
      expect(focusOf(tester).hasFocus, isTrue);

      setup.session.sendResult = null;
      await tester.tap(find.byTooltip('Send'));
      await tester.pumpAndSettle();
      expect(focusOf(tester).hasFocus, isFalse);
      _expectFolded(true);
      // The turn that send started is stopped from the one line.
      setup.session.setTurn(TurnState.streaming);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Stop'));
      await tester.pump();
      expect(setup.session.calls, contains('stop'));
    });

    testWidgets('typing on while a message is sent keeps the focus', (
      tester,
    ) async {
      final setup = await pumpComposer(tester, size: _phone);
      setup.session.sendGate = Completer<void>();
      await focusComposer(tester);
      await typeInComposer(tester, 'hello');
      await tester.tap(find.byTooltip('Send'));
      await tester.pump();
      await typeInComposer(tester, 'and one more');
      setup.session.sendGate!.complete();
      await tester.pumpAndSettle();
      expect(setup.sends, ['send hello']);
      expect(setup.controller.text, 'and one more');
      expect(focusOf(tester).hasFocus, isTrue);
      _expectFolded(false);
    });

    testWidgets('a sent prompt chip folds the box', (tester) async {
      final setup = await pumpComposer(tester, size: _phone, promptChips: true);
      setup.container
          .read(fakeComposerSettingsProvider.notifier)
          .set(
            ComposerSettings(
              prompts: const [PromptTemplate(label: 'Say hi', body: 'Say hi')],
            ),
          );
      await focusComposer(tester);
      await tester.tap(find.text('Say hi'));
      await tester.pumpAndSettle();
      expect(setup.sends, ['send Say hi']);
      _expectFolded(true);
    });

    testWidgets('the desktop shell keeps its focus after a send', (
      tester,
    ) async {
      final setup = await pumpComposer(tester);
      await typeInComposer(tester, 'hello');
      await tester.tap(find.byTooltip('Send'));
      await tester.pumpAndSettle();
      expect(setup.sends, ['send hello']);
      expect(focusOf(tester).hasFocus, isTrue);
    });
  });

  group('sheets and pickers', () {
    FocusNode focusOf(WidgetTester tester) =>
        tester.widget<TextField>(find.byType(TextField)).focusNode!;

    testWidgets('the box stays whole behind the options panel and a picker on '
        'it, and the focus comes back', (tester) async {
      final setup = await pumpComposer(tester, size: _phone);
      await focusComposer(tester);
      await openOptions(tester);
      expect(focusOf(tester).hasFocus, isFalse);
      _expectFolded(false);

      await tester.tap(find.text('Model'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Model 2'));
      await tester.pumpAndSettle();
      expect(setup.session.calls, contains('switchModel m2'));
      expect(tester.takeException(), isNull);
      _expectFolded(false);

      await tester.tapAt(const Offset(200, 20));
      await tester.pumpAndSettle();
      expect(focusOf(tester).hasFocus, isTrue);
      _expectFolded(false);
    });

    testWidgets('"Đổi model" on a folded box opens the picker at once, and '
        'not again', (tester) async {
      final setup = await pumpComposer(tester, size: _phone);
      _expectFolded(true);
      setup.container.read(modelPickerRequestProvider.notifier).request();
      await tester.pumpAndSettle();
      expect(find.text('Model 2'), findsOneWidget);
      expect(setup.container.read(modelPickerRequestProvider), isFalse);

      await tester.tapAt(const Offset(200, 20));
      await tester.pumpAndSettle();
      // It had no focus before: it does not raise the keyboard now.
      expect(focusOf(tester).hasFocus, isFalse);
      _expectFolded(true);
      await focusComposer(tester);
      expect(find.text('Model 2'), findsNothing);
    });
  });

  testWidgets('idle and empty on the phone is one line; a tap opens the same '
      'field with the focus', (tester) async {
    final setup = await pumpComposer(tester, size: _phone, promptChips: true);
    setup.container
        .read(fakeComposerSettingsProvider.notifier)
        .set(
          ComposerSettings(
            prompts: const [PromptTemplate(label: 'Say hi', body: 'Say hi')],
          ),
        );
    setup.container.read(chatAttachmentsProvider.notifier).setSuggestions(
      const [ChipPart(kind: ChipKind.nowPlaying)],
    );
    await tester.pumpAndSettle();
    _expectFolded(true);
    expect(find.text('Say hi'), findsNothing);
    expect(find.text('+ Now playing'), findsNothing);
    // One line, Send beside the field and off.
    final send = find.byTooltip('Send');
    expect(
      tester.getCenter(send).dy,
      moreOrLessEquals(tester.getCenter(find.byType(TextField)).dy),
    );
    expect(
      tester.widget<IconButton>(find.byType(IconButton)).onPressed,
      isNull,
    );
    final before = _editable(tester);

    // The padding of the line, left of the text.
    await tester.tapAt(
      tester.getTopLeft(find.byType(TextField)) - const Offset(8, 0),
    );
    await tester.pumpAndSettle();

    _expectFolded(false);
    expect(find.text('Say hi'), findsOneWidget);
    expect(find.text('+ Now playing'), findsOneWidget);
    expect(identical(_editable(tester), before), isTrue);
    expect(before.widget.focusNode.hasFocus, isTrue);
  });

  testWidgets('while the model answers, the folded line stops it', (
    tester,
  ) async {
    final setup = await pumpComposer(tester, size: _phone);
    setup.session.setTurn(TurnState.streaming);
    await tester.pumpAndSettle();
    _expectFolded(true);
    await tester.tap(find.byTooltip('Stop'));
    await tester.pump();
    expect(setup.session.calls, contains('stop'));
  });

  testWidgets('a draft keeps the box whole, a kept name alone does not', (
    tester,
  ) async {
    final setup = await pumpComposer(tester, size: _phone);
    _expectFolded(true);
    setup.container
        .read(composerDraftProvider.notifier)
        .set(const TextEditingValue(text: 'abc'));
    await tester.pumpAndSettle();
    _expectFolded(false);
    setup.container
        .read(composerDraftProvider.notifier)
        .set(TextEditingValue.empty);
    await tester.pumpAndSettle();
    _expectFolded(true);
    setup.container
        .read(chatAttachmentsProvider.notifier)
        .attach(const ChipPart(kind: ChipKind.nowPlaying));
    await tester.pumpAndSettle();
    _expectFolded(true);
  });

  testWidgets('an empty box folds with a notice card up, and the prompt chips '
      'make way for the card', (tester) async {
    final setup = await pumpComposer(
      tester,
      size: _phone,
      promptChips: true,
      readiness: const ChatNeedsKey(),
    );
    setup.container
        .read(fakeComposerSettingsProvider.notifier)
        .set(
          ComposerSettings(
            prompts: const [PromptTemplate(label: 'Say hi', body: 'Say hi')],
          ),
        );
    await tester.pumpAndSettle();
    expect(find.text('Claude needs an API key'), findsOneWidget);
    _expectFolded(true);
    await focusComposer(tester);
    expect(find.text('Say hi'), findsNothing);
    setup.container
        .read(fakeChatReadinessProvider.notifier)
        .set(const ChatReady());
    await tester.pumpAndSettle();
    expect(find.text('Say hi'), findsOneWidget);
  });

  testWidgets('a focus request (Ask AI, a new conversation) opens the box', (
    tester,
  ) async {
    final setup = await pumpComposer(tester, size: _phone);
    setup.container.read(composerFocusRequestProvider.notifier).request();
    await tester.pumpAndSettle();
    _expectFolded(false);
    expect(
      tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus,
      isTrue,
    );
  });

  testWidgets('the desktop shell never folds', (tester) async {
    await pumpComposer(tester);
    _expectFolded(false);
  });

  testWidgets('a window taken past 1200 keeps the draft and the caret', (
    tester,
  ) async {
    final setup = await pumpComposer(tester, size: _phone);
    await focusComposer(tester);
    await typeInComposer(tester, 'abc');
    setup.controller.selection = const TextSelection.collapsed(offset: 1);
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();
    expect(setup.controller.text, 'abc');
    expect(setup.controller.selection.baseOffset, 1);
  });

  testWidgets('Tab moves from the empty field to the buttons, which stay', (
    tester,
  ) async {
    await pumpComposer(tester, size: _phone);
    await focusComposer(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    _expectFolded(false);
    final focused = FocusManager.instance.primaryFocus!.context!;
    expect(focused.findAncestorWidgetOfExactType<ComposerButtons>(), isNotNull);
  });

  testWidgets('folded, Send is a node of its own size', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpComposer(tester, size: _phone);
    final send = tester.getSemantics(find.bySemanticsLabel('Send'));
    expect(send.rect.width, lessThan(100));
    semantics.dispose();
  });

  testWidgets('the change of form animates, with its bottom edge still', (
    tester,
  ) async {
    await pumpComposer(tester, size: _phone);
    final folded = _height(tester);
    final bottom = tester.getRect(find.byType(FoldSize)).bottom;
    await tester.tap(find.byType(TextField));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final half = _height(tester);
    expect(tester.getRect(find.byType(FoldSize)).bottom, bottom);
    // The content too: the buttons stay while the box grows above them.
    final buttons = tester.getRect(optionsButton);
    await tester.pumpAndSettle();
    expect(tester.getRect(optionsButton), buttons);
    expect(half, greaterThan(folded));
    expect(half, lessThan(_height(tester)));
  });

  testWidgets('the background and the prompt chips change with the box, '
      'without a jump', (tester) async {
    final setup = await pumpComposer(tester, size: _phone, promptChips: true);
    setup.container
        .read(fakeComposerSettingsProvider.notifier)
        .set(
          ComposerSettings(
            prompts: const [PromptTemplate(label: 'Say hi', body: 'Say hi')],
          ),
        );
    await tester.pumpAndSettle();
    double background() => tester
        .getSize(
          find
              .ancestor(
                of: find.byType(TextField),
                matching: find.byType(DecoratedBox),
              )
              .first,
        )
        .height;
    double whole() => tester.getSize(find.byType(Composer)).height;

    final folded = (background(), whole());
    // The focus moves in the first pump, the form changes in the second.
    await tester.tap(find.byType(TextField));
    await tester.pump();
    await tester.pump();
    _expectFolded(false);
    expect((background(), whole()), folded);
    await tester.pumpAndSettle();
    final open = (background(), whole());
    expect(open.$1, greaterThan(folded.$1));

    FocusManager.instance.primaryFocus!.unfocus();
    await tester.pump();
    await tester.pump();
    _expectFolded(true);
    expect((background(), whole()), open);
    await tester.pumpAndSettle();
    expect((background(), whole()), folded);
  });

  testWidgets('Send works with the caret right above it', (tester) async {
    final setup = await pumpComposer(tester, size: _phone);
    await focusComposer(tester);
    final send = tester.getCenter(find.byTooltip('Send'));
    double caret() {
      final field = tester.state<EditableTextState>(find.byType(EditableText));
      final end = TextPosition(offset: setup.controller.text.length);
      return field.renderEditable
          .localToGlobal(field.renderEditable.getLocalRectForCaret(end).center)
          .dx;
    }

    var text = 'a';
    await typeInComposer(tester, text);
    while (caret() < send.dx - 8) {
      await typeInComposer(tester, text += 'a');
    }
    expect(caret(), moreOrLessEquals(send.dx, epsilon: 16));
    await tester.pumpAndSettle();
    // The top of the button, where the hidden handle of the caret hangs.
    await tester.tapAt(send - const Offset(0, 10));
    await tester.pumpAndSettle();
    expect(setup.sends, ['send $text']);
  });

  testWidgets('another line of text changes the height at once', (
    tester,
  ) async {
    await pumpComposer(tester, size: _phone);
    await focusComposer(tester);
    final one = _height(tester);
    await typeInComposer(tester, 'a\nb\nc');
    final three = _height(tester);
    await tester.pumpAndSettle();
    expect(three, greaterThan(one));
    expect(three, _height(tester));
  });

  testWidgets('with animations off the form changes at once', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await pumpComposer(tester, size: _phone);
    await tester.tap(find.byType(TextField));
    await tester.pump();
    final first = _height(tester);
    await tester.pumpAndSettle();
    expect(first, _height(tester));
    expect(tester.takeException(), isNull);
  });
}
