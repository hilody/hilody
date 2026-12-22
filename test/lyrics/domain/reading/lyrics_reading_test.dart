import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/domain/lyrics_intro_gap.dart';
import 'package:hilody/src/lyrics/domain/reading/lyrics_reading.dart';
import 'package:hilody/src/text/domain/line_reading.dart';
import 'package:hilody/src/text/domain/reading_segment.dart';
import 'package:hilody/src/text/domain/ruby_span.dart';

void main() {
  const engineSrc = EngineReadingSource(
    engineVersion: '1.0.0',
    dictVersion: 'ja-ipadic-2026',
  );
  const pluginSrc = PluginReadingSource(
    installId: 'plugin-demo-1',
    pluginName: 'Demo Lyrics',
    pluginVersion: '2.1.0',
  );

  group('LyricsReading alignment by text', () {
    test('intro gap shifts line indices without breaking text lookup', () {
      const original = Lyrics(
        lines: [
          LyricLine(Duration(seconds: 10), '夜空の星'),
          LyricLine(Duration(seconds: 18), '風の歌'),
        ],
        synced: true,
        origin: LyricsOrigin.lrc,
      );
      final gapped = withIntroGap(original);
      expect(gapped.lines.length, 3);

      final reading = LyricsReading(
        source: engineSrc,
        language: 'ja',
        byText: {
          '夜空の星': LineReading(
            ruby: [
              RubySpan(start: 0, end: 2, text: 'よぞら'),
              RubySpan(start: 3, end: 4, text: 'ほし'),
            ],
            text: 'yozora no hoshi',
          ),
          '風の歌': LineReading(
            ruby: [
              RubySpan(start: 0, end: 1, text: 'かぜ'),
              RubySpan(start: 2, end: 3, text: 'うた'),
            ],
            text: 'kaze no uta',
          ),
        },
      );

      expect(reading.readingFor(gapped.lines[0]), isNull);
      expect(reading.readingFor(gapped.lines[1])?.text, 'yozora no hoshi');
      expect(reading.readingFor(gapped.lines[2])?.text, 'kaze no uta');
    });

    test('repeated chorus lines all resolve to the same reading', () {
      const chorus = '遠くの光';
      const lines = [
        LyricLine(Duration(seconds: 5), chorus),
        LyricLine(Duration(seconds: 12), '静かな夜'),
        LyricLine(Duration(seconds: 30), chorus),
      ];
      final reading = LyricsReading(
        source: engineSrc,
        language: 'ja',
        byText: {
          chorus: LineReading(
            ruby: [RubySpan(start: 3, end: 4, text: 'ひかり')],
            text: 'tooku no hikari',
          ),
        },
      );

      final first = reading.readingFor(lines[0]);
      final second = reading.readingFor(lines[2]);
      expect(first, isNotNull);
      expect(second, equals(first));
      expect(reading.readingFor(lines[1]), isNull);
    });

    test('normalizes outer whitespace keys on construction and shifts lookup offsets', () {
      const paddedLine = LyricLine(Duration(seconds: 5), '  夜空の星  ');

      // 1. Padded key passed to constructor is stored trimmed with rebased ruby.
      final fromPadded = LyricsReading(
        source: engineSrc,
        language: 'ja',
        byText: const {
          '  夜空の星  ': LineReading(
            ruby: [RubySpan(start: 2, end: 4, text: 'よぞら')],
            text: 'yozora no hoshi',
          ),
        },
      );
      expect(fromPadded.byText.keys, ['夜空の星']);
      expect(fromPadded.byText['夜空の星']!.ruby, const [
        RubySpan(start: 0, end: 2, text: 'よぞら'),
      ]);
      final exactHit = fromPadded.readingFor(paddedLine);
      expect(exactHit, isNotNull);
      expect(exactHit!.ruby, const [RubySpan(start: 2, end: 4, text: 'よぞら')]);
      expect(paddedLine.text.substring(2, 4), '夜空');

      // 2. Trimmed key in byText -> offsets shifted by leading spaces on lookup.
      final trimmedOnly = LyricsReading(
        source: engineSrc,
        language: 'ja',
        byText: const {
          '夜空の星': LineReading(
            ruby: [
              RubySpan(start: 0, end: 2, text: 'よぞら'),
              RubySpan(start: 3, end: 4, text: 'ほし'),
            ],
            text: 'yozora no hoshi',
            segments: [
              ReadingSegment(srcStart: 0, srcEnd: 2, readStart: 0, readEnd: 6),
            ],
          ),
        },
      );
      final shifted = trimmedOnly.readingFor(paddedLine);
      expect(shifted, isNotNull);
      expect(shifted!.ruby, const [
        RubySpan(start: 2, end: 4, text: 'よぞら'),
        RubySpan(start: 5, end: 6, text: 'ほし'),
      ]);
      expect(
        paddedLine.text.substring(shifted.ruby[0].start, shifted.ruby[0].end),
        '夜空',
      );
      expect(
        paddedLine.text.substring(shifted.ruby[1].start, shifted.ruby[1].end),
        '星',
      );
      expect(shifted.segments, const [
        ReadingSegment(srcStart: 2, srcEnd: 4, readStart: 0, readEnd: 6),
      ]);

      // Whitespace-only line returns null.
      expect(
        trimmedOnly.readingFor(const LyricLine(Duration.zero, '   ')),
        isNull,
      );
    });

    test('lines differing by internal whitespace do not borrow each others readings', () {
      final reading = LyricsReading(
        source: engineSrc,
        language: 'ja',
        byText: const {
          '夜空の星': LineReading(text: 'yozora no hoshi'),
          '夜空 の 星': LineReading(text: 'yozora / no / hoshi'),
        },
      );

      expect(reading.readingForText('夜空の星')?.text, 'yozora no hoshi');
      expect(reading.readingForText('夜空 の 星')?.text, 'yozora / no / hoshi');
      expect(reading.readingForText('夜空  の 星'), isNull);
    });
  });

  group('Part-by-part merge (T6)', () {
    test('plugin with text only + engine with ruby produces both and CombinedReadingSource', () {
      const line = '夜空の星';
      final pluginReading = LyricsReading(
        source: pluginSrc,
        language: 'ja',
        byText: {line: LineReading(text: 'yozora no hoshi (plugin)')},
      );
      final engineReading = LyricsReading(
        source: engineSrc,
        language: 'ja',
        byText: {
          line: LineReading(
            ruby: [
              RubySpan(start: 0, end: 2, text: 'よぞら'),
              RubySpan(start: 3, end: 4, text: 'ほし'),
            ],
            text: 'yozora no hoshi (engine)',
          ),
        },
      );

      final merged = mergeLyricsReadings(
        plugin: pluginReading,
        engine: engineReading,
      );

      expect(merged, isNotNull);
      expect(
        merged!.source,
        const CombinedReadingSource(plugin: pluginSrc, engine: engineSrc),
      );
      final out = merged.byText[line]!;
      expect(out.text, 'yozora no hoshi (plugin)');
      expect(out.ruby, const [
        RubySpan(start: 0, end: 2, text: 'よぞら'),
        RubySpan(start: 3, end: 4, text: 'ほし'),
      ]);
    });

    test('plugin wins both parts when it provides both ruby and text', () {
      const line = '夜空の星';
      final pluginReading = LyricsReading(
        source: pluginSrc,
        language: 'ja',
        byText: {
          line: LineReading(
            ruby: [RubySpan(start: 0, end: 2, text: 'よぞら')],
            text: 'plugin text',
          ),
        },
      );
      final engineReading = LyricsReading(
        source: engineSrc,
        language: 'ja',
        byText: {
          line: LineReading(
            ruby: [RubySpan(start: 0, end: 2, text: 'エンジン')],
            text: 'engine text',
          ),
        },
      );

      final merged = mergeLyricsReadings(
        plugin: pluginReading,
        engine: engineReading,
      );

      expect(merged!.source, pluginSrc);
      expect(merged.byText[line]!.ruby.single.text, 'よぞら');
      expect(merged.byText[line]!.text, 'plugin text');
    });

    test('plugin ruby only + engine text only combines both parts', () {
      const line = '夜空の星';
      final pluginReading = LyricsReading(
        source: pluginSrc,
        language: 'ja',
        byText: {
          line: LineReading(ruby: [RubySpan(start: 0, end: 2, text: 'よぞら')]),
        },
      );
      final engineReading = LyricsReading(
        source: engineSrc,
        language: 'ja',
        byText: {
          line: LineReading(
            text: 'yozora no hoshi',
            segments: [
              ReadingSegment(srcStart: 0, srcEnd: 2, readStart: 0, readEnd: 6),
            ],
          ),
        },
      );

      final merged = mergeLyricsReadings(
        plugin: pluginReading,
        engine: engineReading,
      );

      expect(
        merged!.source,
        const CombinedReadingSource(plugin: pluginSrc, engine: engineSrc),
      );
      expect(merged.byText[line]!.ruby, const [
        RubySpan(start: 0, end: 2, text: 'よぞら'),
      ]);
      expect(merged.byText[line]!.text, 'yozora no hoshi');
      expect(merged.byText[line]!.segments, hasLength(1));
    });

    test('invalid plugin ruby falls back to valid engine ruby', () {
      const line = '夜空の星';
      final merged = mergeLineReading(
        sourceText: line,
        plugin: const LineReading(
          ruby: [RubySpan(start: 0, end: 99, text: 'invalid')],
          text: 'plugin text',
        ),
        engine: const LineReading(
          ruby: [RubySpan(start: 0, end: 2, text: 'よぞら')],
          text: 'engine text',
        ),
      );

      expect(merged, isNotNull);
      expect(merged!.text, 'plugin text');
      expect(merged.ruby, const [RubySpan(start: 0, end: 2, text: 'よぞら')]);
    });

    test(
      'empty ja plugin + valid zh engine returns engine with zh language',
      () {
        final pluginReading = LyricsReading(
          source: pluginSrc,
          language: 'ja',
          byText: {},
        );
        final engineReading = LyricsReading(
          source: engineSrc,
          language: 'zh',
          byText: {'月光': LineReading(text: 'yuè guāng')},
        );

        final merged = mergeLyricsReadings(
          plugin: pluginReading,
          engine: engineReading,
        );

        expect(merged, isNotNull);
        expect(merged!.source, engineSrc);
        expect(merged.language, 'zh');
        expect(merged.byText['月光']?.text, 'yuè guāng');
      },
    );

    test('different languages do not mix parts and plugin wins completely', () {
      final pluginReading = LyricsReading(
        source: pluginSrc,
        language: 'ja',
        byText: {
          '星': LineReading(ruby: [RubySpan(start: 0, end: 1, text: 'ほし')]),
        },
      );
      final engineReading = LyricsReading(
        source: engineSrc,
        language: 'zh',
        byText: {
          '星': LineReading(text: 'xīng'),
          '月': LineReading(text: 'yuè'),
        },
      );

      final merged = mergeLyricsReadings(
        plugin: pluginReading,
        engine: engineReading,
      );

      expect(merged, isNotNull);
      expect(merged!.source, pluginSrc);
      expect(merged.language, 'ja');
      expect(merged.byText.keys, ['星']);
      expect(merged.byText['星']!.ruby, const [
        RubySpan(start: 0, end: 1, text: 'ほし'),
      ]);
      expect(merged.byText['星']!.text, isNull);
    });

    test('whitespace-only plugin parts are ignored and do not beat engine', () {
      final pluginWhitespace = LyricsReading(
        source: pluginSrc,
        language: 'ja',
        byText: {
          '星': LineReading(
            ruby: [RubySpan(start: 0, end: 1, text: '   ')],
            text: ' \t\n ',
          ),
        },
      );
      final engineReading = LyricsReading(
        source: engineSrc,
        language: 'ja',
        byText: {
          '星': LineReading(
            ruby: [RubySpan(start: 0, end: 1, text: 'ほし')],
            text: 'hoshi',
          ),
        },
      );

      expect(mergeLyricsReadings(plugin: pluginWhitespace), isNull);

      final merged = mergeLyricsReadings(
        plugin: pluginWhitespace,
        engine: engineReading,
      );
      expect(merged, isNotNull);
      expect(merged!.source, engineSrc);
      expect(merged.language, 'ja');
      expect(merged.byText['星']!.ruby, const [
        RubySpan(start: 0, end: 1, text: 'ほし'),
      ]);
      expect(merged.byText['星']!.text, 'hoshi');
    });

    test('single source with out-of-bounds ruby is sanitized and returns null when empty', () {
      final onlyBad = LyricsReading(
        source: pluginSrc,
        language: 'ja',
        byText: {
          '星': LineReading(ruby: [RubySpan(start: 0, end: 9, text: 'ほし')]),
        },
      );
      expect(mergeLyricsReadings(plugin: onlyBad), isNull);
      expect(mergeLyricsReadings(engine: onlyBad), isNull);

      final mixed = LyricsReading(
        source: engineSrc,
        language: 'ja',
        byText: {
          '星': LineReading(ruby: [RubySpan(start: 0, end: 9, text: 'bad')]),
          '月': LineReading(
            ruby: [RubySpan(start: 0, end: 9, text: 'bad')],
            text: 'tsuki',
          ),
        },
      );
      final filtered = mergeLyricsReadings(engine: mixed);
      expect(filtered, isNotNull);
      expect(filtered!.byText.keys, ['月']);
      expect(filtered.byText['月']!.ruby, isEmpty);
      expect(filtered.byText['月']!.text, 'tsuki');
    });

    test('plugin text at trimmed key merges with engine ruby at padded key and shifts on lookup', () {
      final pluginReading = LyricsReading(
        source: pluginSrc,
        language: 'ja',
        byText: const {'星': LineReading(text: 'hoshi')},
      );
      final engineReading = LyricsReading(
        source: engineSrc,
        language: 'ja',
        byText: const {
          ' 星 ': LineReading(ruby: [RubySpan(start: 1, end: 2, text: 'ほし')]),
        },
      );

      final merged = mergeLyricsReadings(
        plugin: pluginReading,
        engine: engineReading,
      );

      expect(merged, isNotNull);
      expect(
        merged!.source,
        const CombinedReadingSource(plugin: pluginSrc, engine: engineSrc),
      );
      expect(merged.byText.keys, ['星']);

      final lookedUp = merged.readingForText(' 星 ');
      expect(lookedUp, isNotNull);
      expect(lookedUp!.text, 'hoshi');
      expect(lookedUp.ruby, const [RubySpan(start: 1, end: 2, text: 'ほし')]);
      expect(
        ' 星 '.substring(lookedUp.ruby.single.start, lookedUp.ruby.single.end),
        '星',
      );

      // Different leading padding also gets its own exact shifted offset.
      final twoSpaces = merged.readingForText('  星');
      expect(twoSpaces, isNotNull);
      expect(twoSpaces!.text, 'hoshi');
      expect(twoSpaces.ruby, const [RubySpan(start: 2, end: 3, text: 'ほし')]);
      expect('  星'.substring(2, 3), '星');
    });
  });

  test('a three-letter tag merges with the engine language (L2)', () {
    for (final (long, short) in [('jpn', 'ja'), ('zho', 'zh'), ('kor', 'ko')]) {
      LyricsReading of(String language, LineReading line) => LyricsReading(
        source: const EngineReadingSource(engineVersion: '1'),
        language: language,
        byText: {'星': line},
      );
      final merged = mergeLyricsReadings(
        plugin: of(long, const LineReading(text: 'a')),
        engine: of(
          short,
          const LineReading(ruby: [RubySpan(start: 0, end: 1, text: 'b')]),
        ),
      )!;
      expect(merged.byText['星']!.hasRuby, isTrue, reason: long);
    }
  });
}
