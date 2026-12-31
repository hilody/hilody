import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/skills/ai_skill.dart';
import 'package:hilody/src/ai/domain/variables/mention.dart';
import 'package:hilody/src/ai/domain/variables/template_analysis.dart';

ChipPart _album(String label) =>
    ChipPart(kind: ChipKind.album, ref: label, label: label);

const _divide = ChipPart(kind: ChipKind.album, ref: 'd', label: 'Divide');
const _playing = ChipPart(kind: ChipKind.nowPlaying, label: 'Shape of You');
const _divideData = DataPart(source: DataSource.album, text: 'tracks of D');
const _playingData = DataPart(source: DataSource.nowPlaying, text: 'playing');

List<String> _found(String text, List<String> names) => [
  for (final s in findMentions(text, names)) text.substring(s.start, s.end),
];

void main() {
  test('a mention needs a boundary before and after it', () {
    const names = ['@Divide', '@nowplaying'];
    expect(_found('a@nowplaying @nowplayingx @Divided @Divide_', names), []);
    expect(_found('@Divideộ', names), []);
    expect(_found('(@Divide), "@nowplaying"', names), [
      '@Divide',
      '@nowplaying',
    ]);
    expect(_found('x\n@Divide', names), ['@Divide']);
    expect(findMentions('any text', const []), isEmpty);
  });

  test('the longest name wins', () {
    const names = ['@Road', '@Road Trip'];
    expect(_found('@Road Trip then @Road', names), ['@Road Trip', '@Road']);
    expect(_found('only @Road Trip', names), ['@Road Trip']);
  });

  test('a name with regex and odd characters is found as written', () {
    for (final label in [
      r'a.(b)[c]*+?$\/-d',
      '🎵 Đêm mưa',
      'x|y^z{1}',
      'a' * 200,
      'two\nlines',
    ]) {
      final name = mentionBase(_album(label));
      expect(name, isNot(contains('\n')), reason: label);
      expect(_found('see $name now', [name]), [name], reason: label);
    }
  });

  test('a name is the cleaned label, cut at the limit', () {
    expect(mentionBase(_album('two\n  lines')), '@two lines');
    expect(mentionBase(_album('a' * 200)), '@${'a' * mentionMaxChars}…');
    expect(mentionBase(_album('a' * mentionMaxChars)).runes.length, 81);
    expect(mentionBase(_album('')), '@album');
    expect(mentionBase(_playing), '@nowplaying');
    expect(
      mentionBase(const ChipPart(kind: ChipKind.songs, label: '900')),
      '@selected',
    );
  });

  test('braces in a label never make a variable', () {
    for (final label in ['{{title}}', '{{{title}}}']) {
      final name = mentionBase(_album(label));
      final switches = (Object _) => true;
      expect(analyzeTemplate('see $name', switches).spans, isEmpty);
    }
  });

  test('a taken name gets a number', () {
    final taken = {'@a', '@a (2)'};
    expect(freeMention('@a', taken.contains), '@a (3)');
    expect(freeMention('@b', taken.contains), '@b');
  });

  test('place puts each chip and its data where the text names it', () {
    final marked = MarkedText('So sánh @Divide với @nowplaying', [
      '@Divide',
      '@nowplaying',
    ]);
    expect(marked.text, 'So sánh {{@1}} với {{@2}}');

    final parts = marked.place([
      _divide,
      _divideData,
      _playing,
      _playingData,
      TextPart(marked.text),
    ]);

    expect(parts, [
      const TextPart('So sánh '),
      _divide,
      const DataPart(
        source: DataSource.album,
        text: 'tracks of D',
        display: '@Divide',
      ),
      const TextPart(' với '),
      _playing,
      const DataPart(
        source: DataSource.nowPlaying,
        text: 'playing',
        display: '@nowplaying',
      ),
    ]);
    expect(marked.restore(marked.text), 'So sánh @Divide với @nowplaying');
  });

  test('a marker the user typed stays their text', () {
    final marked = MarkedText('{{@1}} and @Divide {@Divide}', ['@Divide']);
    expect(marked.text, '{{@1}} and {{@@1}} {{{@@1}}}');
    final parts = marked.place([_divide, _divideData, TextPart(marked.text)]);
    expect(parts.first, const TextPart('{{@1}} and '));
    expect(marked.restore(marked.text), '{{@1}} and @Divide {@Divide}');
    expect(marked.restore('{{@@9}}'), '{{@@9}}');
  });

  test('a later mention of the same chip points at its data block', () {
    final marked = MarkedText('{{title}} @Divide@ @Divide, @Divide', [
      '@Divide',
    ]);
    const title = DataPart(
      source: DataSource.track,
      text: 't',
      variable: 'title',
    );
    final before = marked.text.substring('{{title}}'.length);

    final parts = marked.place([_divide, _divideData, title, TextPart(before)]);

    expect(parts.whereType<ChipPart>(), [_divide]);
    final data = parts.whereType<DataPart>().toList();
    expect(data.map((d) => d.display), [null, '@Divide', '@Divide', '@Divide']);
    expect(data[1].text, 'tracks of D');
    // The variable is block 1, so the album is block 2.
    for (final repeat in data.skip(2)) {
      expect(repeat.source, DataSource.album);
      expect(
        repeat.text,
        'note: the same album data as data block 2 of this message',
      );
    }
  });

  test('only top level words are cut; the skill stays first and whole', () {
    final marked = MarkedText('@Divide', ['@Divide']);
    const skill = SkillPart(
      source: SkillSource.user,
      id: 's',
      name: 'S',
      tools: null,
      content: [TextPart('keep {{@1}}')],
    );
    const queue = DataPart(
      source: DataSource.queue,
      text: 'q {{@1}}',
      variable: 'queue',
    );

    final parts = marked.place([
      skill,
      _divide,
      _divideData,
      TextPart(marked.text),
      queue,
    ]);

    expect(parts, [
      skill,
      _divide,
      const DataPart(
        source: DataSource.album,
        text: 'tracks of D',
        display: '@Divide',
      ),
      queue,
    ]);
  });

  test('a missing pair or a mention with no place stops the send', () {
    final marked = MarkedText('@Divide', ['@Divide']);
    expect(
      () => marked.place([_divide, TextPart(marked.text)]),
      throwsStateError,
    );
    // A variable's data is not the chip's.
    expect(
      () => marked.place([
        _divide,
        const DataPart(source: DataSource.track, text: 't', variable: 'title'),
        TextPart(marked.text),
      ]),
      throwsStateError,
    );
    expect(
      () => marked.place([_divide, _divideData, const TextPart('gone')]),
      throwsStateError,
    );
  });
}
