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

  group('the skill in the draft', () {
    late ProviderContainer c;
    late ComposerDraft draft;

    setUp(() {
      c = ProviderContainer();
      addTearDown(c.dispose);
      draft = c.read(composerDraftProvider.notifier);
    });

    TextEditingValue value() => c.read(composerDraftProvider);

    void write(String text, {int? caret}) => draft.set(
      TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: caret ?? text.length),
      ),
    );

    test('leads the words, the caret keeping its place', () {
      for (final (text, caret, want) in [
        ('abc', 0, '/DJ |abc'),
        ('abc', 2, '/DJ ab|c'),
        ('', 0, '/DJ |'),
      ]) {
        draft.seatSkill(null);
        write(text, caret: caret);
        draft.seatSkill('/DJ');
        expect(at(value()), want, reason: '$text $caret');
      }
    });

    test('is swapped or taken away, the words staying', () {
      write('abc');
      draft.seatSkill('/DJ');
      draft.seatSkill('/Mood mix');
      expect(at(value()), '/Mood mix abc|');
      write('/Mood mix abc', caret: 2);
      draft.seatSkill('/DJ');
      expect(at(value()), '/DJ| abc');
      draft.seatSkill(null);
      expect(at(value()), '|abc');
      draft.seatSkill('/DJ');
      write('/DJ', caret: 3);
      draft.seatSkill(null);
      expect(value().text, isEmpty);
    });

    test('is not written twice over one already there', () {
      write('/DJ abc', caret: 1);
      draft.seatSkill('/DJ');
      expect(at(value()), '/|DJ abc');
      expect(c.read(composerSkillTokenProvider), '/DJ');
    });

    test('words that only begin like it are not it', () {
      draft.seatSkill('/DJ');
      write('/DJs abc');
      draft.seatSkill(null);
      expect(value().text, '/DJs abc');
    });

    test('is left out of the rest of the draft', () {
      for (final (text, caret, want) in [
        ('/DJ abc', 7, 'abc|'),
        ('/DJ\nabc', 2, '|abc'),
        ('/DJ', 3, '|'),
        ('/DJabc', 6, '/DJabc|'),
        ('a /DJ', 5, 'a /DJ|'),
      ]) {
        final rest = restOf(
          TextEditingValue(
            text: text,
            selection: TextSelection.collapsed(offset: caret),
          ),
          '/DJ',
        );
        expect(at(rest), want, reason: text);
      }
    });

    test('alone it is a blank draft', () {
      bool blank() => c.read(composerBlankProvider);
      write('/DJ ');
      expect(blank(), isFalse);
      draft.seatSkill('/DJ');
      expect(blank(), isTrue);
      write('/DJ a');
      expect(blank(), isFalse);
    });

    test('stays after a send, unless more was typed', () {
      write('abc');
      draft.seatSkill('/DJ');
      draft.clearIfSent('abc');
      expect(at(value()), '/DJ |');
      write('/DJ abc and more');
      draft.clearIfSent('abc');
      expect(value().text, '/DJ abc and more');
      draft.seatSkill(null);
      draft.clearIfSent('abc and more');
      expect(value(), TextEditingValue.empty);
    });

    test('words are put back behind the skill that leads now', () {
      draft.seatSkill('/DJ');
      draft.seatSkill('/Mood');
      draft.setWords(const TextEditingValue(text: 'Say hi'));
      expect(value().text, '/Mood Say hi');
      draft.seatSkill(null);
      draft.setWords(const TextEditingValue(text: 'Say hi'));
      expect(value().text, 'Say hi');
    });

    test('a name inside its own is no mention of the message', () {
      draft.seatSkill('/About @nowplaying');
      draft.insertMention('@nowplaying');
      expect(at(value()), '/About @nowplaying @nowplaying |');
    });

    test('a mention never goes in front of it', () {
      final name = c.read(chatAttachmentsProvider.notifier).attach(_divide);
      write('abc');
      draft.seatSkill('/DJ');
      write('/DJ abc', caret: 0);
      draft.insertMention(name);
      expect(value().text, '/DJ @Divide abc');
    });
  });
}
