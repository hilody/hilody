import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/text/domain/dict_status.dart';
import 'package:hilody/src/text/domain/line_reading.dart';
import 'package:hilody/src/text/domain/reading_segment.dart';
import 'package:hilody/src/text/domain/romanizer.dart';
import 'package:hilody/src/text/domain/ruby_span.dart';

void main() {
  group('RubySpan and sanitizeRubySpans', () {
    test('accepts sorted, adjacent, non-overlapping spans within bounds', () {
      const text = '夜空の星';
      const spans = [
        RubySpan(start: 0, end: 2, text: 'よぞら'),
        RubySpan(start: 3, end: 4, text: 'ほし'),
      ];
      expect(sanitizeRubySpans(spans, text), equals(spans));
    });

    test('accepts immediately adjacent spans', () {
      const text = '東京駅前';
      const spans = [
        RubySpan(start: 0, end: 2, text: 'とうきょう'),
        RubySpan(start: 2, end: 4, text: 'えきまえ'),
      ];
      expect(sanitizeRubySpans(spans, text), equals(spans));
    });

    test('drops ruby on overlapping spans without throwing', () {
      const text = '東京駅前';
      const spans = [
        RubySpan(start: 0, end: 3, text: 'とうきょうえき'),
        RubySpan(start: 2, end: 4, text: 'えきまえ'),
      ];
      expect(sanitizeRubySpans(spans, text), isEmpty);
    });

    test('drops ruby on unsorted spans without throwing', () {
      const text = '夜空の星';
      const spans = [
        RubySpan(start: 3, end: 4, text: 'ほし'),
        RubySpan(start: 0, end: 2, text: 'よぞら'),
      ];
      expect(sanitizeRubySpans(spans, text), isEmpty);
    });

    test('drops ruby on out-of-bounds, negative, or empty ranges', () {
      const text = '星';
      expect(
        sanitizeRubySpans(const [
          RubySpan(start: -1, end: 1, text: 'ほし'),
        ], text),
        isEmpty,
      );
      expect(
        sanitizeRubySpans(const [RubySpan(start: 0, end: 2, text: 'ほし')], text),
        isEmpty,
      );
      expect(
        sanitizeRubySpans(const [RubySpan(start: 1, end: 1, text: 'ほし')], text),
        isEmpty,
      );
      expect(
        sanitizeRubySpans(const [RubySpan(start: 1, end: 0, text: 'ほし')], text),
        isEmpty,
      );
      expect(
        sanitizeRubySpans(const [RubySpan(start: 0, end: 1, text: '')], text),
        isEmpty,
      );
    });

    test('handles UTF-16 surrogate pairs and rejects splitting them', () {
      // U+2000B (CJK Ext B) takes 2 UTF-16 code units: indices [0, 2).
      const text = '\u{2000B}星';
      expect(text.length, 3);
      expect(isUtf16Boundary(text, 0), isTrue);
      expect(isUtf16Boundary(text, 1), isFalse);
      expect(isUtf16Boundary(text, 2), isTrue);
      expect(isUtf16Boundary(text, 3), isTrue);

      const valid = [
        RubySpan(start: 0, end: 2, text: 'かず'),
        RubySpan(start: 2, end: 3, text: 'ほし'),
      ];
      expect(sanitizeRubySpans(valid, text), equals(valid));

      // Splitting the surrogate pair at start or end drops the line's ruby.
      expect(
        sanitizeRubySpans(const [RubySpan(start: 0, end: 1, text: 'x')], text),
        isEmpty,
      );
      expect(
        sanitizeRubySpans(const [RubySpan(start: 1, end: 3, text: 'x')], text),
        isEmpty,
      );
    });
  });

  group('LineReading', () {
    test(
      'validates ruby against displayText when present, else sourceText',
      () {
        const source = '夜空（よぞら）の星';
        const display = '夜空の星';
        final reading = LineReading.sanitized(
          sourceText: source,
          displayText: display,
          ruby: const [
            RubySpan(start: 0, end: 2, text: 'よぞら'),
            RubySpan(start: 3, end: 4, text: 'ほし'),
          ],
          text: 'yozora no hoshi',
          segments: const [
            ReadingSegment(srcStart: 0, srcEnd: 2, readStart: 0, readEnd: 6),
          ],
        );

        expect(reading.shownText(source), display);
        expect(reading.hasRuby, isTrue);
        expect(reading.hasText, isTrue);
        expect(reading.isEmpty, isFalse);
        expect(reading.ruby.length, 2);
        expect(reading.segments.length, 1);

        // Span valid for source.length (9) but out of bounds for display.length (4).
        // Dropping ruby also clears displayText so original brackets remain shown.
        final outOfBoundsForDisplay = const LineReading(
          displayText: display,
          ruby: [RubySpan(start: 0, end: 6, text: 'bad')],
          text: 'yozora no hoshi',
        ).validatedFor(source);

        expect(outOfBoundsForDisplay.ruby, isEmpty);
        expect(outOfBoundsForDisplay.text, 'yozora no hoshi');
        expect(outOfBoundsForDisplay.displayText, isNull);
        expect(outOfBoundsForDisplay.shownText(source), source);
      },
    );

    test('drops displayText when ruby is empty and sanitizes segments against sourceText', () {
      const source = '夜空（よぞら）の星';
      const display = '夜空の星';

      // Segment covering source range [0, 9) would be out-of-bounds for
      // display (length 4) but is valid against sourceText once displayText
      // is dropped.
      final reading = LineReading.sanitized(
        sourceText: source,
        displayText: display,
        ruby: const [RubySpan(start: 0, end: 99, text: 'invalid')],
        text: 'yozora no hoshi',
        segments: const [
          ReadingSegment(srcStart: 0, srcEnd: 9, readStart: 0, readEnd: 15),
        ],
      );

      expect(reading.ruby, isEmpty);
      expect(reading.displayText, isNull);
      expect(reading.shownText(source), source);
      expect(reading.segments, const [
        ReadingSegment(srcStart: 0, srcEnd: 9, readStart: 0, readEnd: 15),
      ]);

      // Also drops displayText when no ruby was provided at all.
      final noRuby = LineReading.sanitized(
        sourceText: source,
        displayText: display,
        text: 'yozora no hoshi',
      );
      expect(noRuby.displayText, isNull);
      expect(noRuby.shownText(source), source);
    });

    test('drops invalid segments independently of ruby', () {
      final reading = LineReading.sanitized(
        sourceText: '星',
        ruby: const [RubySpan(start: 0, end: 1, text: 'ほし')],
        text: 'hoshi',
        segments: const [
          ReadingSegment(srcStart: 0, srcEnd: 1, readStart: 0, readEnd: 99),
        ],
      );
      expect(reading.ruby, hasLength(1));
      expect(reading.segments, isEmpty);
    });

    test('value equality compares all fields', () {
      const a = LineReading(
        ruby: [RubySpan(start: 0, end: 1, text: 'a')],
        text: 'a',
        segments: [
          ReadingSegment(srcStart: 0, srcEnd: 1, readStart: 0, readEnd: 1),
        ],
      );
      const b = LineReading(
        ruby: [RubySpan(start: 0, end: 1, text: 'a')],
        text: 'a',
        segments: [
          ReadingSegment(srcStart: 0, srcEnd: 1, readStart: 0, readEnd: 1),
        ],
      );
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
    });
  });

  group('ReadingLang and DictStatus', () {
    test('ReadingLang exposes BCP47 tags and dictionary needs', () {
      expect(ReadingLang.ja.bcp47, 'ja');
      expect(ReadingLang.zh.bcp47, 'zh');
      expect(ReadingLang.ko.bcp47, 'ko');
      expect(ReadingLang.ja.needsDictionary, isTrue);
      expect(ReadingLang.zh.needsDictionary, isTrue);
      expect(ReadingLang.ko.needsDictionary, isFalse);
    });

    test(
      'DictStatus sealed variants support equality and exhaustive switch',
      () {
        const statuses = <DictStatus>[
          DictNotDownloaded(estimatedSizeBytes: 10000),
          DictDownloading(progress: 0.4),
          DictDownloaded(sizeBytes: 12345, version: 'v1'),
          DictError(DictErrorKind.checksum),
        ];
        final labels = [
          for (final s in statuses)
            switch (s) {
              DictNotDownloaded(:final estimatedSizeBytes) =>
                'none:$estimatedSizeBytes',
              DictDownloading(:final progress) => 'dl:$progress',
              DictDownloaded(:final sizeBytes, :final version) =>
                'ok:$sizeBytes:$version',
              DictError(:final kind) => 'err:${kind.name}',
            },
        ];
        expect(labels, ['none:10000', 'dl:0.4', 'ok:12345:v1', 'err:checksum']);
        expect(
          const DictDownloaded(sizeBytes: 10, version: 'a'),
          equals(const DictDownloaded(sizeBytes: 10, version: 'a')),
        );
        expect(
          const DictError(DictErrorKind.network),
          equals(const DictError(DictErrorKind.network)),
        );
      },
    );
  });
}
