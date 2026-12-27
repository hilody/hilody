import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/loop/loop_state.dart';
import 'package:hilody/src/ai/domain/settings/prompt_template.dart';
import 'package:hilody/src/ai/state/chat_attachments.dart';
import 'package:hilody/src/ai/state/chat_view/composer_draft.dart';
import 'package:hilody/src/ai/state/chat_view/composer_inputs.dart';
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

  testWidgets('a draft or an attached chip keeps the box whole', (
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
    _expectFolded(false);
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
    await tester.pumpAndSettle();
    expect(half, greaterThan(folded));
    expect(half, lessThan(_height(tester)));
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
