import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/reading/romanize_script_io.dart';
import 'package:hilody/src/lyrics/domain/translation/translation_lines.dart';
import 'package:hilody/src/text/domain/line_reading.dart';
import 'package:hilody/src/text/domain/ruby_span.dart';

/// Reads [items] as the answer for [sent].
RomanizeOutput _read(
  List<Object?> items,
  List<String> sent, [
  String from = 'ja',
]) => readRomanizeOutput(jsonEncode(items), sent, from);

/// The reading of the single line [source] answered with [item].
LineReading? _line(String source, Object? item, [String from = 'ja']) =>
    (_read([item], [source], from) as RomanizeLines).lines[source];

Map<String, Object?> _item(String text, [List<(String, String?)>? segments]) =>
    {
      'text': text,
      if (segments != null)
        'segments': [
          for (final (t, ruby) in segments) {'text': t, 'ruby': ?ruby},
        ],
    };

/// The ruby kept for [source] cut into [segments].
List<RubySpan> _ruby(
  String source,
  List<(String, String?)> segments, [
  String from = 'ja',
]) => _line(source, _item('a', segments), from)!.ruby;

void main() {
  group('the input', () {
    test('carries the lines, the language and the whole song, no title', () {
      expect(buildRomanizeInput(['夜'], 'ja', allLines: ['夜', '空']), {
        'lines': ['夜'],
        'from': 'ja',
        'ruby': true,
        'song': {'lyrics': '夜\n空'},
      });
    });

    test('asks for no ruby in Korean and caps the context', () {
      final input = buildRomanizeInput(
        ['밤'],
        'ko',
        allLines: ['밤' * (maxTranslatedChars + 5)],
      );
      expect(input['ruby'], false);
      expect((input['song']! as Map)['lyrics'], '밤' * maxTranslatedChars);
    });
  });

  group('rule 1, the whole chunk', () {
    for (final (json, reason) in [
      ('nope', 'not valid JSON'),
      ('{"a":1}', 'not an array'),
      ('[]', 'wrong item count'),
    ]) {
      test(reason, () {
        final out = readRomanizeOutput(json, ['夜'], 'ja');
        expect((out as RomanizeRejected).reason, reason);
      });
    }
  });

  group('rule 2, the text', () {
    test('breaks become spaces, controls and bidi marks are dropped', () {
      expect(_line('夜空', _item(' yo\nzo\u202Era\u0007 '))!.text, 'yo zora');
    });

    test('a lone surrogate, nothing, or no Latin letter is unusable', () {
      for (final text in ['yo\uD800', '', ' \u202E ', '123', '♪']) {
        expect(_line('夜', _item(text)), isNull, reason: text);
      }
    });

    test('longer than 8 x source + 200 is unusable', () {
      expect(_line('夜', _item('a' * 208)), isNotNull);
      expect(_line('夜', _item('a' * 209)), isNull);
    });

    test('letters outside Latin are unusable, the modifiers ʻ ʼ are not', () {
      expect(_line('夜', _item('yoру')), isNull);
      expect(_line('밤', _item('bam ʼa ʻo'), 'ko'), isNotNull);
    });

    test('a letter the line itself holds is kept, never Han or kana', () {
      expect(_line('夜 Ω', _item('yè Ω'), 'zh')!.text, 'yè Ω');
      expect(_line('夜 の', _item('yo の')), isNull);
      expect(_line('夜', _item('yo 夜')), isNull);
      expect(_line('밤', _item('bam 밤'), 'ko'), isNull);
    });

    test('a digit the line does not hold is unusable', () {
      expect(_line('夜', _item('ye4'), 'zh'), isNull);
      expect(_line('夜', _item('ye⁴'), 'zh'), isNull);
      expect(_line('１人', _item('1 ren'), 'zh'), isNotNull);
    });
  });

  group('the edges of rules 2 and 4', () {
    test('〆 and 〇 in the text are unusable', () {
      expect(_line('〆切は明日', _item('〆kiri wa ashita')), isNull);
      expect(_line('二〇年', _item('èr〇 nián'), 'zh'), isNull);
    });

    test('a letter of the line is kept in either case', () {
      expect(_line('夜 Ω', _item('yè ω'), 'zh'), isNotNull);
      expect(_line('夜 ω', _item('yè Ω'), 'zh'), isNotNull);
    });

    test('々 is no base by itself', () {
      expect(_ruby('時々', [('時', 'とき'), ('々', 'どき')]), isEmpty);
    });

    test('a combining mark sits on a kana', () {
      for (final ruby in ['゙', 'が゙', '゙か']) {
        expect(_ruby('夜', [('夜', ruby)]), isEmpty, reason: ruby);
      }
    });

    test('lone surrogates a removed character would join are refused', () {
      const split = r'\ud83d\u202e\ude00';
      expect(_line('夜', _item('a')), isNotNull);
      final text = readRomanizeOutput('[{"text":"a$split"}]', ['夜'], 'ja');
      expect((text as RomanizeLines).lines['夜'], isNull);
      // U+1B000, a kana, once joined.
      final ruby = readRomanizeOutput(
        r'[{"text":"a","segments":[{"text":"夜",'
            r'"ruby":"\ud82c\u202e\udc00"}]}]',
        ['夜'],
        'ja',
      );
      expect((ruby as RomanizeLines).lines['夜']!.ruby, isEmpty);
    });
  });

  group('rule 3, segments', () {
    test('that do not join back to the line drop the whole line', () {
      expect(_line('夜空', _item('yozora', [('夜', 'よ'), ('星', null)])), isNull);
    });

    test('of a wrong shape drop the whole line', () {
      for (final segments in <Object>[
        'x',
        <Object?>[],
        [1],
        [
          {'ruby': 'よ'},
        ],
        [
          {'text': '夜', 'ruby': 4},
        ],
        [
          {'text': '', 'ruby': 'よ'},
          {'text': '夜'},
        ],
      ]) {
        final item = {'text': 'yo', 'segments': segments};
        expect(_line('夜', item), isNull, reason: '$segments');
      }
    });
  });

  group('rule 4, ruby', () {
    test('lands on the Han of each segment', () {
      expect(_ruby('夜に星', [('夜', 'よる'), ('に', null), ('星', 'ほし')]), const [
        RubySpan(start: 0, end: 1, text: 'よる'),
        RubySpan(start: 2, end: 3, text: 'ほし'),
      ]);
    });

    test('over okurigana drops the ruby, keeps the text', () {
      final line = _line('光る', _item('hikaru', [('光る', 'ひかる')]))!;
      expect(line.ruby, isEmpty);
      expect(line.text, 'hikaru');
    });

    test('a base is Han, 々〇〆ヶヵ and digits, with one Han, 〇 or 〆', () {
      for (final base in ['一ヶ月', '1人', '〆切', '二〇', '時々']) {
        expect(_ruby(base, [(base, 'かな')]), hasLength(1), reason: base);
      }
      for (final base in ['光る星', '夜 A 星']) {
        expect(_ruby(base, [(base, 'かな')]), isEmpty, reason: base);
      }
      // A base with no Han at all, next to a good one.
      expect(_ruby('夜1', [('夜', 'よ'), ('1', 'いち')]), isEmpty);
    });

    test('Japanese ruby is kana, combining marks and ー included', () {
      expect(_ruby('夜', [('夜', 'か\u3099ー')]), hasLength(1));
      expect(_ruby('夜', [('夜', 'yoru')]), isEmpty);
    });

    test('Chinese ruby is Latin', () {
      expect(_ruby('夜', [('夜', 'yè')], 'zh'), hasLength(1));
      expect(_ruby('夜', [('夜', 'よ')], 'zh'), isEmpty);
    });

    test('ruby longer than 8 x base + 8 is dropped', () {
      expect(_ruby('夜', [('夜', 'よ' * 16)]), hasLength(1));
      expect(_ruby('夜', [('夜', 'よ' * 17)]), isEmpty);
    });

    test('one Han left without ruby drops the ruby of the line', () {
      expect(_ruby('夜空', [('夜', 'よ'), ('空', null)]), isEmpty);
    });

    test('Korean ignores the segments', () {
      final line = _line('밤', _item('bam', [('별', 'x')]), 'ko')!;
      expect(line.text, 'bam');
      expect(line.ruby, isEmpty);
    });
  });

  test('rule 5: without segments the text stays, the ruby is left out', () {
    final line = _line('夜', _item('yoru'))!;
    expect(line.text, 'yoru');
    expect(line.ruby, isEmpty);
  });

  group('rule 6, too many unusable lines', () {
    const sent = ['一', '二', '三', '四'];
    List<Object?> answer(int bad) => [
      for (var i = 0; i < sent.length; i++) i < bad ? null : _item('a'),
    ];

    test('exactly half is accepted, more than half is refused', () {
      final half = _read(answer(2), sent) as RomanizeLines;
      expect(half.lines.values.where((l) => l == null), hasLength(2));
      expect(
        (_read(answer(3), sent) as RomanizeRejected).reason,
        'mostly unusable',
      );
    });

    test('a chunk under 4 lines is never refused for its bad lines', () {
      expect((_read([null], ['夜']) as RomanizeLines).lines, {'夜': null});
      expect(_read([null, null, null], ['一', '二', '三']), isA<RomanizeLines>());
    });
  });

  test('odd or deeply nested JSON never throws', () {
    final deep = '[' * 5000 + ']' * 5000;
    for (final json in [
      deep,
      '[$deep]',
      '[{"text":"a","segments":$deep}]',
      '[{"text":{"text":"a"}}]',
      '[[1]]',
      '[1.5e999]',
    ]) {
      expect(() => readRomanizeOutput(json, ['夜'], 'ja'), returnsNormally);
    }
  });
}
