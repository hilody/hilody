import 'package:flutter/widgets.dart' show TextEditingValue, TextSelection;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/state/chat_attachments.dart';
import 'package:hilody/src/ai/state/chat_view/composer_draft.dart';

const _divide = ChipPart(kind: ChipKind.album, ref: 'd', label: 'Divide');

void main() {
  /// [text] after `@Divide` is inserted at [caret] (none: no selection yet).
  TextEditingValue inserted(String text, {int? caret, int times = 1}) {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final name = c.read(chatAttachmentsProvider.notifier).attach(_divide);
    final draft = c.read(composerDraftProvider.notifier)
      ..set(
        TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: caret ?? -1),
        ),
      );
    for (var i = 0; i < times; i++) {
      draft.insertMention(name);
    }
    return c.read(composerDraftProvider);
  }

  String at(TextEditingValue v) =>
      v.text.replaceRange(v.selection.baseOffset, v.selection.baseOffset, '|');

  test('a mention is written at the caret, apart from the words', () {
    expect(at(inserted('')), '@Divide |');
    expect(at(inserted('so với ')), 'so với @Divide |');
    expect(at(inserted('so với')), 'so với @Divide |');
    expect(at(inserted('a b', caret: 1)), 'a @Divide| b');
  });

  test('a mention takes the place of an @ just typed', () {
    expect(at(inserted('so với @')), 'so với @Divide |');
    expect(at(inserted('(@)', caret: 2)), '(@Divide |)');
    expect(at(inserted('a@')), 'a@ @Divide |');
  });

  test('a caret inside another mention goes past it', () {
    expect(at(inserted('@nowplaying!', caret: 3)), '@nowplaying @Divide |!');
  });

  test('asking twice writes it once', () {
    expect(inserted('so với ', times: 2).text, 'so với @Divide ');
  });
}
