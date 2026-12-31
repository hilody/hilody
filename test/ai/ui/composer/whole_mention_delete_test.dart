import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/state/chat_attachments.dart';
import 'package:hilody/src/ai/ui/composer/composer_text_controller.dart';
import 'package:material_ui/material_ui.dart';

import 'composer_harness.dart';

const _song = ChipPart(kind: ChipKind.song, ref: '1', label: 'Shape of You');
const _who = ChipPart(kind: ChipKind.song, ref: '2', label: 'Who?');

Future<ComposerSetup> _pump(WidgetTester t) async {
  final setup = await pumpComposer(t);
  setup.container.read(chatAttachmentsProvider.notifier)
    ..attach(_song)
    ..attach(_who);
  await t.tap(find.byType(TextField));
  await t.pump();
  return setup;
}

/// What an on-screen keyboard reports: the text and caret it now holds.
Future<void> _ime(
  WidgetTester t,
  String text, {
  int? caret,
  TextRange composing = TextRange.empty,
}) async {
  t.testTextInput.updateEditingValue(
    TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: caret ?? text.length),
      composing: composing,
    ),
  );
  await t.pump();
}

void main() {
  testWidgets('a keyboard backspace at the end takes the whole mention', (
    t,
  ) async {
    final setup = await _pump(t);
    await _ime(t, 'see @Shape of You');
    await _ime(t, 'see @Shape of Yo');
    expect(setup.controller.text, 'see ');
    expect(setup.controller.selection.baseOffset, 4);
  });

  testWidgets('so does the Backspace key', (t) async {
    final setup = await _pump(t);
    await _ime(t, 'see @Shape of You');
    await t.sendKeyEvent(LogicalKeyboardKey.backspace);
    await t.pump();
    expect(setup.controller.text, 'see ');
  });

  testWidgets('and a longer deletion that starts behind the mention', (
    t,
  ) async {
    final setup = await _pump(t);
    await _ime(t, 'see @Shape of You ');
    await _ime(t, 'see @Shape of You');
    expect(setup.controller.text, 'see @Shape of You');
    await _ime(t, 'see @Shape of You ');
    await _ime(t, 'see @Shape of ');
    expect(setup.controller.text, 'see ');
  });

  testWidgets('an undo of a chosen name gives back what was typed', (t) async {
    final setup = await _pump(t);
    setup.container.read(chatAttachmentsProvider.notifier).setSuggestions(
      const [_song],
    );
    await _ime(t, 'see @Sha');
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('@Shape of You'));
    await t.pump(const Duration(seconds: 1));
    expect(setup.controller.text, 'see @Shape of You ');
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pump();
    expect(setup.controller.text, 'see @Sha');
  });

  testWidgets('a backspace takes an emoji that ends the name as one letter', (
    t,
  ) async {
    final setup = await _pump(t);
    setup.container
        .read(chatAttachmentsProvider.notifier)
        .attach(const ChipPart(kind: ChipKind.song, ref: '4', label: 'Hey🎵'));
    await _ime(t, 'see @Hey🎵');
    await _ime(t, 'see @Hey');
    expect(setup.controller.text, 'see ');
  });

  testWidgets('and one over a composing last word', (t) async {
    final setup = await _pump(t);
    await _ime(
      t,
      'see @Shape of You',
      composing: const TextRange(start: 14, end: 17),
    );
    await _ime(
      t,
      'see @Shape of Yo',
      composing: const TextRange(start: 14, end: 16),
    );
    expect(setup.controller.text, 'see ');
  });

  testWidgets('a deletion inside a mention leaves words', (t) async {
    final setup = await _pump(t);
    await _ime(t, '@Shape of You', caret: 6);
    await _ime(t, '@Shap of You', caret: 5);
    expect(setup.controller.text, '@Shap of You');
  });

  testWidgets('the forward Delete key takes one character', (t) async {
    final setup = await _pump(t);
    await _ime(t, '@Who??', caret: 5);
    await t.sendKeyEvent(LogicalKeyboardKey.delete);
    await t.pump();
    expect(setup.controller.text, '@Who?');
  });

  testWidgets('a keyboard that rewrites the last letters while deleting '
      'leaves them', (t) async {
    final setup = await _pump(t);
    setup.container
        .read(chatAttachmentsProvider.notifier)
        .attach(const ChipPart(kind: ChipKind.song, ref: '3', label: 'toàn'));
    await _ime(t, '@toàn');
    await _ime(t, '@tòa');
    expect(setup.controller.text, '@tòa');
  });

  testWidgets('a mention is painted, a warned one apart', (t) async {
    final setup = await _pump(t);
    await _ime(t, '@Who? and @Shape of You');
    final controller = setup.controller as ComposerTextController
      ..warned = const {'@Who?'};
    final context = t.element(find.byType(TextField));
    final span = controller.buildTextSpan(
      context: context,
      withComposing: false,
    );
    final scheme = Theme.of(context).colorScheme;
    final pieces = {
      for (final piece in span.children!.cast<TextSpan>())
        piece.text: piece.style,
    };
    expect(pieces['@Who?']!.backgroundColor, scheme.tertiaryContainer);
    expect(pieces['@Shape of You']!.color, scheme.primary);
    expect(
      pieces['@Shape of You']!.backgroundColor,
      scheme.primary.withValues(alpha: 0.1),
    );
    expect(pieces[' and '], isNull);
  });
}
