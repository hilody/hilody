import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/text/domain/inline_readings.dart';
import 'package:hilody/src/text/domain/ruby_span.dart';

void main() {
  group('inlineReadings', () {
    test('extracts halfwidth () and fullwidth （） kana readings', () {
      const source = '夜空(よぞら)と星（ほし）';
      final result = inlineReadings(source);

      expect(result.hasInlineReadings, isTrue);
      expect(result.shown, '夜空と星');
      expect(result.ruby, const [
        RubySpan(start: 0, end: 2, text: 'よぞら'),
        RubySpan(start: 3, end: 4, text: 'ほし'),
      ]);

      // Verify bidirectional UTF-16 index maps on every kept code unit.
      expect(result.sourceToShown.length, source.length + 1);
      expect(result.shownToSource.length, result.shown.length + 1);
      for (var i = 0; i < result.shown.length; i++) {
        final srcIdx = result.shownToSource[i];
        expect(source.codeUnitAt(srcIdx), result.shown.codeUnitAt(i));
        expect(result.sourceToShown[srcIdx], i);
      }
      expect(result.sourceToShown[source.length], result.shown.length);
      expect(result.shownToSource[result.shown.length], source.length);
      // Stripped bracket positions map to the end of the preceding Han run.
      expect(result.sourceToShown[2], 2); // '('
      expect(result.sourceToShown[6], 2); // ')'
    });

    test('keeps nested brackets verbatim', () {
      for (final source in const ['夜空（よ（ぞ）ら）', '夜空((よぞら))', '夜空（星（ほし））']) {
        final result = inlineReadings(source);
        expect(result.shown, source, reason: source);
        expect(result.ruby, isEmpty, reason: source);
        expect(result.hasInlineReadings, isFalse, reason: source);
      }
    });

    test('keeps unclosed or mismatched brackets verbatim', () {
      for (final source in const ['夜空（よぞら', '夜空(よぞら', '夜空(よぞら）', '夜空（よぞら)']) {
        final result = inlineReadings(source);
        expect(result.shown, source, reason: source);
        expect(result.ruby, isEmpty, reason: source);
      }
    });

    test('keeps brackets whose content is empty or not all kana', () {
      for (final source in const [
        '夜空（）',
        '夜空()',
        '夜空（yozora）',
        '夜空（よぞら1）',
        '夜空（よ ぞら）',
        '夜空（星）',
      ]) {
        final result = inlineReadings(source);
        expect(result.shown, source, reason: source);
        expect(result.ruby, isEmpty, reason: source);
      }
    });

    test('keeps leading brackets at start of line and after non-Han', () {
      for (final source in const ['（よぞら）', '(よぞら)夜空', 'かな（よみ）', 'hello(はろー)']) {
        final result = inlineReadings(source);
        expect(result.shown, source, reason: source);
        expect(result.ruby, isEmpty, reason: source);
      }
    });

    test('long Han run covers the entire contiguous cluster', () {
      const source = '東京駅前（えきまえ）';
      final result = inlineReadings(source);

      expect(result.shown, '東京駅前');
      expect(result.ruby, const [RubySpan(start: 0, end: 4, text: 'えきまえ')]);
      expect(
        result.shown.substring(result.ruby.first.start, result.ruby.first.end),
        '東京駅前',
      );
    });

    test('handles UTF-16 surrogate pairs in Han runs and outside', () {
      // U+2000B is a 2-code-unit CJK Extension B ideograph; U+1F3B5 is a music note.
      const source = '\u{1F3B5}\u{2000B}星（ほし）の歌';
      final result = inlineReadings(source);

      expect(result.shown, '\u{1F3B5}\u{2000B}星の歌');
      // Music note: [0, 2); U+2000B: [2, 4); 星: [4, 5) -> Han run is [2, 5).
      expect(result.ruby, const [RubySpan(start: 2, end: 5, text: 'ほし')]);
      expect(result.shown.substring(2, 5), '\u{2000B}星');
      expect(sanitizeRubySpans(result.ruby, result.shown), result.ruby);

      for (var i = 0; i < result.shown.length; i++) {
        final srcIdx = result.shownToSource[i];
        expect(source.codeUnitAt(srcIdx), result.shown.codeUnitAt(i));
        expect(result.sourceToShown[srcIdx], i);
      }
    });

    test('handles leading non-reading bracket followed by a valid reading', () {
      const source = '（合唱）夜空（よぞら）';
      final result = inlineReadings(source);

      expect(result.shown, '（合唱）夜空');
      expect(result.ruby, const [RubySpan(start: 4, end: 6, text: 'よぞら')]);
    });

    test(
      'does not double-annotate consecutive brackets on the same Han run',
      () {
        const source = '夜空（よぞら）（テスト）';
        final result = inlineReadings(source);

        expect(result.shown, '夜空（テスト）');
        expect(result.ruby, const [RubySpan(start: 0, end: 2, text: 'よぞら')]);
      },
    );

    test('accepts decomposed combining dakuten/handakuten after kana with matching boundaries', () {
      const precomposed = '学(がく)の道';
      const decomposed = '学(か\u3099く)の道';

      final pre = inlineReadings(precomposed);
      final dec = inlineReadings(decomposed);

      expect(pre.shown, '学の道');
      expect(dec.shown, pre.shown);
      expect(pre.ruby, const [RubySpan(start: 0, end: 1, text: 'がく')]);
      expect(dec.ruby, const [RubySpan(start: 0, end: 1, text: 'か\u3099く')]);
      expect(dec.ruby.single.start, pre.ruby.single.start);
      expect(dec.ruby.single.end, pre.ruby.single.end);

      // Source indices remain exact for the unnormalized decomposed string.
      expect(dec.sourceToShown.length, decomposed.length + 1);
      expect(dec.shownToSource.length, dec.shown.length + 1);
      for (var i = 0; i < dec.shown.length; i++) {
        final srcIdx = dec.shownToSource[i];
        expect(decomposed.codeUnitAt(srcIdx), dec.shown.codeUnitAt(i));
        expect(dec.sourceToShown[srcIdx], i);
      }
      expect(dec.shownToSource[1], 6); // 'の' is at UTF-16 index 6 in decomposed
      expect(dec.sourceToShown[decomposed.length], dec.shown.length);
      expect(dec.shownToSource[dec.shown.length], decomposed.length);

      // Semi-voiced combining mark (U+309A) after kana is also accepted.
      final handakuten = inlineReadings('歩(ほ\u309A)');
      expect(handakuten.shown, '歩');
      expect(handakuten.ruby, const [
        RubySpan(start: 0, end: 1, text: 'ほ\u309A'),
      ]);

      // Leading or repeated combining marks without preceding kana are kept verbatim.
      for (final invalid in const [
        '学(\u3099く)',
        '学(\u3099)',
        '学(か\u3099\u3099く)',
      ]) {
        final res = inlineReadings(invalid);
        expect(res.shown, invalid, reason: invalid);
        expect(res.ruby, isEmpty, reason: invalid);
      }
    });

    test('known limitation (T10): intervening okurigana attaches ruby only to the trailing Han run', () {
      const source = '思い出（おもいで）';
      final result = inlineReadings(source);

      expect(result.shown, '思い出');
      expect(result.ruby, const [RubySpan(start: 2, end: 3, text: 'おもいで')]);
      expect(
        result.shown.substring(
          result.ruby.single.start,
          result.ruby.single.end,
        ),
        '出',
      );
    });
  });
}
