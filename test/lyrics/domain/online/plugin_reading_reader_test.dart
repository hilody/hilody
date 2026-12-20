import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/online/candidate_reader.dart';
import 'package:hilody/src/lyrics/domain/online/lyrics_candidate.dart';
import 'package:hilody/src/lyrics/domain/reading/lyrics_reading.dart';
import 'package:hilody/src/text/domain/ruby_span.dart';

LyricsBody? _read(Object? data, {String providerId = 'prov-1'}) =>
    readLyricsOutput(jsonEncode(data), providerId: providerId);

SearchRead _search(Object? data, {String providerId = 'prov-1'}) =>
    readLyricsSearchOutput(jsonEncode(data), providerId: providerId);

void main() {
  group('romanized alignment', () {
    test(
      'aligns synced LRC by timestamp, handles gaps and repeated chorus',
      () {
        final body = _read({
          'type': 'lrc',
          'data':
              '[00:01.00] 朝の空\n'
              '[00:03.00]\n'
              '[00:05.00] 風が吹く\n'
              '[00:10.00] 朝の空',
          'romanized': {
            'language': 'ja-Latn',
            'data':
                '[00:01.00] asa no sora\n'
                '[00:05.00] kaze ga fuku',
          },
        })!;

        expect(body.syncedLrc, isNotNull);
        expect(body.romanizedLanguage, 'ja-Latn');
        expect(body.romanizedText, isNotNull);

        final reading = body.reading!;
        expect(reading.source, const PluginReadingSource(installId: 'prov-1'));
        expect(reading.language, 'ja-Latn');
        expect(reading.readingForText('朝の空')?.text, 'asa no sora');
        expect(reading.readingForText('風が吹く')?.text, 'kaze ga fuku');
      },
    );

    test('aligns same-timestamp duet LRC lines in order', () {
      final body = _read({
        'type': 'lrc',
        'data': '[00:01.00] 夜の星\n[00:01.00] 静かな海',
        'romanized': {
          'language': 'ja-Latn',
          'data': '[00:01.00] yoru no hoshi\n[00:01.00] shizuka na umi',
        },
      })!;

      expect(body.reading!.readingForText('夜の星')?.text, 'yoru no hoshi');
      expect(body.reading!.readingForText('静かな海')?.text, 'shizuka na umi');
    });

    test('drops plain romanized when lyrics are synced LRC', () {
      final body = _read({
        'type': 'lrc',
        'data': '[00:01.00] 朝の空\n[00:05.00] 風が吹く',
        'romanized': {
          'language': 'ja-Latn',
          'data': 'asa no sora\nkaze ga fuku',
        },
      })!;

      expect(body.syncedLrc, isNotNull);
      expect(body.reading, isNull);
      expect(body.romanizedText, isNull);
      expect(body.romanizedLanguage, isNull);
    });

    test('aligns plain txt only when non-empty line counts match exactly', () {
      final ok = _read({
        'type': 'txt',
        'data': '朝の空\n\n風が吹く\n',
        'romanized': {
          'language': 'ja-Latn',
          'data': '\nasa no sora\n\n\nkaze ga fuku',
        },
      })!;

      expect(ok.plain, isNotNull);
      expect(ok.reading!.readingForText('朝の空')?.text, 'asa no sora');
      expect(ok.reading!.readingForText('風が吹く')?.text, 'kaze ga fuku');

      final tooFew = _read({
        'type': 'txt',
        'data': '朝の空\n風が吹く\n白い雲',
        'romanized': {
          'language': 'ja-Latn',
          'data': 'asa no sora\nkaze ga fuku',
        },
      })!;
      expect(tooFew.plain, isNotNull);
      expect(tooFew.reading, isNull);
      expect(tooFew.romanizedText, isNull);

      final tooMany = _read({
        'type': 'txt',
        'data': '朝の空\n風が吹く',
        'romanized': {
          'language': 'ja-Latn',
          'data': 'asa no sora\nkaze ga fuku\nshiroi kumo',
        },
      })!;
      expect(tooMany.plain, isNotNull);
      expect(tooMany.reading, isNull);
      expect(tooMany.romanizedText, isNull);
    });

    test('normalizes lone CR inside romanized data', () {
      final body = _read({
        'type': 'txt',
        'data': '朝の空\r風が吹く',
        'romanized': {
          'language': 'ja-Latn',
          'data': 'asa no sora\rkaze ga fuku',
        },
      })!;

      expect(body.plain, '朝の空\n風が吹く');
      expect(body.romanizedText, 'asa no sora\nkaze ga fuku');
      expect(body.reading!.readingForText('朝の空')?.text, 'asa no sora');
      expect(body.reading!.readingForText('風が吹く')?.text, 'kaze ga fuku');
    });
  });

  group('ruby alignment and combining', () {
    test('aligns ruby by joined segments text across repeated lines', () {
      final body = _read({
        'type': 'lrc',
        'data':
            '[00:01.00] 朝の空\n'
            '[00:04.00] 風が吹く\n'
            '[00:09.00] 朝の空',
        'ruby': [
          {
            'text': '朝の空',
            'segments': [
              {'text': '朝', 'ruby': 'あさ'},
              {'text': 'の'},
              {'text': '空', 'ruby': 'そら'},
            ],
          },
        ],
      })!;

      final reading = body.reading!;
      expect(reading.source, const PluginReadingSource(installId: 'prov-1'));
      expect(reading.language, 'ja');
      expect(body.romanizedLanguage, 'ja');
      expect(body.romanizedText, isNull);
      expect(reading.readingForText('朝の空')?.ruby, const [
        RubySpan(start: 0, end: 1, text: 'あさ'),
        RubySpan(start: 2, end: 3, text: 'そら'),
      ]);
      expect(reading.readingForText('風が吹く'), isNull);
    });

    test('combines romanized and ruby into one sanitized LyricsReading', () {
      final body = _read({
        'type': 'txt',
        'data': '朝の空\n風が吹く',
        'romanized': {
          'language': 'ja-Latn',
          'data': 'asa no sora\nkaze ga fuku',
        },
        'ruby': [
          {
            'text': '朝の空',
            'segments': [
              {'text': '朝', 'ruby': 'あさ'},
              {'text': 'の'},
              {'text': '空', 'ruby': 'そら'},
            ],
          },
        ],
      })!;

      final reading = body.reading!;
      final line1 = reading.readingForText('朝の空')!;
      expect(line1.text, 'asa no sora');
      expect(line1.ruby, const [
        RubySpan(start: 0, end: 1, text: 'あさ'),
        RubySpan(start: 2, end: 3, text: 'そら'),
      ]);
      final line2 = reading.readingForText('風が吹く')!;
      expect(line2.text, 'kaze ga fuku');
      expect(line2.ruby, isEmpty);
    });

    test('handles UTF-16 surrogate pairs before ruby spans', () {
      final body = _read({
        'type': 'txt',
        'data': '🎵朝の空',
        'ruby': [
          {
            'text': '🎵朝の空',
            'segments': [
              {'text': '🎵'},
              {'text': '朝', 'ruby': 'あさ'},
              {'text': 'の空'},
            ],
          },
        ],
      })!;

      // '🎵' is 2 UTF-16 code units.
      expect(body.reading!.readingForText('🎵朝の空')?.ruby, const [
        RubySpan(start: 2, end: 3, text: 'あさ'),
      ]);
    });

    test('inline search lyrics accept romanized and ruby', () {
      final out = _search([
        {
          'id': 's1',
          'title': 'Asa',
          'artist': 'Singer',
          'lyrics': '[00:01.00] 朝の空',
          'romanized': {
            'language': 'ja-Latn',
            'data': '[00:01.00] asa no sora',
          },
          'ruby': [
            {
              'text': '朝の空',
              'segments': [
                {'text': '朝', 'ruby': 'あさ'},
                {'text': 'の'},
                {'text': '空', 'ruby': 'そら'},
              ],
            },
          ],
        },
      ], providerId: 'p-inline');

      final body = out.candidates.single.body!;
      final reading = body.reading!;
      expect(reading.source, const PluginReadingSource(installId: 'p-inline'));
      expect(reading.language, 'ja-Latn');
      expect(reading.readingForText('朝の空')?.text, 'asa no sora');
      expect(reading.readingForText('朝の空')?.ruby, hasLength(2));
    });
  });

  group('language fallback via T7', () {
    test('detects ja, zh, and ko when plugin omits romanized.language', () {
      final ja = _read({
        'type': 'txt',
        'data': '朝の空',
        'romanized': {'data': 'asa no sora'},
      })!;
      expect(ja.reading!.language, 'ja');
      expect(ja.romanizedLanguage, 'ja');

      final zh = _read({
        'type': 'txt',
        'data': '明月照青天',
        'romanized': {'language': '   ', 'data': 'ming yue zhao qing tian'},
      })!;
      expect(zh.reading!.language, 'zh');
      expect(zh.romanizedLanguage, 'zh');

      final ko = _read({
        'type': 'txt',
        'data': '푸른 하늘 아래',
        'romanized': {'data': 'pureun haneul arae'},
      })!;
      expect(ko.reading!.language, 'ko');
      expect(ko.romanizedLanguage, 'ko');
    });

    test('accepts readings even without manifest romanized declaration', () {
      // Reader accepts romanized/ruby unconditionally; manifest flag is
      // advisory only.
      final body = _read({
        'data': '朝の空',
        'romanized': {'data': 'asa no sora'},
      })!;
      expect(body.reading, isNotNull);
      expect(body.reading!.readingForText('朝の空')?.text, 'asa no sora');
    });
  });

  group('malformed shapes drop reading and keep lyrics', () {
    for (final (label, romanized) in <(String, Object?)>[
      ('non-object string', 'asa no sora'),
      ('non-object list', ['asa no sora']),
      ('non-object int', 123),
      ('missing data', {'language': 'ja-Latn'}),
      ('non-string data', {'language': 'ja-Latn', 'data': 42}),
      ('blank data', {'language': 'ja-Latn', 'data': '   \n '}),
      ('non-string language', {'language': 42, 'data': 'asa no sora'}),
      (
        'invalid language tag',
        {'language': 'not a valid tag!', 'data': 'asa no sora'},
      ),
      ('overlong language tag', {'language': 'a' * 40, 'data': 'asa no sora'}),
    ]) {
      test('bad romanized ($label) keeps lyrics', () {
        final body = _read({'data': '朝の空', 'romanized': romanized})!;
        expect(body.plain, '朝の空');
        expect(body.reading, isNull);
        expect(body.romanizedText, isNull);
      });
    }

    for (final (label, ruby) in <(String, Object?)>[
      ('non-list object', <String, Object?>{}),
      ('non-list string', 'ruby'),
      ('non-map item', ['bad']),
      (
        'non-string item text',
        [
          {
            'text': 123,
            'segments': [
              {'text': '朝', 'ruby': 'あさ'},
            ],
          },
        ],
      ),
      (
        'mismatched item text',
        [
          {
            'text': '別の行',
            'segments': [
              {'text': '朝', 'ruby': 'あさ'},
              {'text': 'の空'},
            ],
          },
        ],
      ),
      (
        'missing segments',
        [
          {'text': '朝の空'},
        ],
      ),
      (
        'empty segments',
        [
          {'text': '朝の空', 'segments': <Object>[]},
        ],
      ),
      (
        'non-list segments',
        [
          {'text': '朝の空', 'segments': 'bad'},
        ],
      ),
      (
        'non-map segment',
        [
          {
            'text': '朝の空',
            'segments': ['朝'],
          },
        ],
      ),
      (
        'non-string segment text',
        [
          {
            'text': '朝の空',
            'segments': [
              {'text': 1, 'ruby': 'あさ'},
            ],
          },
        ],
      ),
      (
        'non-string segment ruby',
        [
          {
            'text': '朝の空',
            'segments': [
              {'text': '朝の空', 'ruby': 9},
            ],
          },
        ],
      ),
      (
        'ruby on empty segment text',
        [
          {
            'text': '朝の空',
            'segments': [
              {'text': '', 'ruby': 'あさ'},
              {'text': '朝の空'},
            ],
          },
        ],
      ),
    ]) {
      test('bad ruby ($label) keeps lyrics', () {
        final body = _read({'data': '朝の空', 'ruby': ruby})!;
        expect(body.plain, '朝の空');
        expect(body.reading, isNull);
      });
    }

    test('bad romanized still keeps valid ruby, and vice versa', () {
      final keptRuby = _read({
        'data': '朝の空',
        'romanized': 'broken',
        'ruby': [
          {
            'text': '朝の空',
            'segments': [
              {'text': '朝', 'ruby': 'あさ'},
              {'text': 'の空'},
            ],
          },
        ],
      })!;
      expect(keptRuby.romanizedText, isNull);
      expect(keptRuby.reading!.readingForText('朝の空')?.hasRuby, isTrue);

      final keptRom = _read({
        'data': '朝の空',
        'romanized': {'language': 'ja-Latn', 'data': 'asa no sora'},
        'ruby': 'broken',
      })!;
      expect(keptRom.romanizedText, 'asa no sora');
      expect(keptRom.reading!.readingForText('朝の空')?.text, 'asa no sora');
      expect(keptRom.reading!.readingForText('朝の空')?.hasRuby, isFalse);
    });

    test('instrumental true ignores romanized and ruby', () {
      final body = _read({
        'instrumental': true,
        'data': '朝の空',
        'romanized': {'language': 'ja-Latn', 'data': 'asa no sora'},
        'ruby': [
          {
            'text': '朝の空',
            'segments': [
              {'text': '朝', 'ruby': 'あさ'},
              {'text': 'の空'},
            ],
          },
        ],
      })!;
      expect(body.instrumental, isTrue);
      expect(body.reading, isNull);
      expect(body.romanizedText, isNull);
    });
  });

  group('size limits (1 MiB data, 512 KiB romanized, 512 KiB ruby)', () {
    test('unified byte limit helpers enforce exact UTF-8 byte caps', () {
      expect(lyricsTextTooLarge(null), isFalse);
      expect(romanizedTextTooLarge(null), isFalse);
      expect(rubyPayloadTooLarge(null), isFalse);

      expect(romanizedTextTooLarge('a' * maxRomanizedBytes), isFalse);
      expect(romanizedTextTooLarge('a' * (maxRomanizedBytes + 1)), isTrue);
      // 174763 three-byte characters = 524289 bytes (> 512 KiB).
      expect(romanizedTextTooLarge('あ' * 174762), isFalse);
      expect(romanizedTextTooLarge('あ' * 174763), isTrue);

      expect(rubyPayloadTooLarge('a' * maxRubyBytes), isFalse);
      expect(rubyPayloadTooLarge('a' * (maxRubyBytes + 1)), isTrue);
    });

    test('romanized over 512 KiB is dropped while lyrics stay', () {
      final exact = 'a' * maxRomanizedBytes;
      final ok = _read({
        'data': '朝の空',
        'romanized': {'language': 'ja-Latn', 'data': exact},
      })!;
      expect(ok.reading, isNotNull);

      final over = _read({
        'data': '朝の空',
        'romanized': {'language': 'ja-Latn', 'data': '${exact}a'},
      })!;
      expect(over.plain, '朝の空');
      expect(over.reading, isNull);
      expect(over.romanizedText, isNull);
    });

    test('ruby over 512 KiB is dropped while lyrics stay', () {
      final bigRuby = [
        for (var i = 0; i < 6000; i++)
          {
            'text': '朝の空$i',
            'segments': [
              {'text': '朝', 'ruby': 'あさ'},
              {'text': 'の空$i'},
            ],
          },
      ];
      expect(rubyPayloadTooLarge(jsonEncode(bigRuby)), isTrue);
      final body = _read({'data': '朝の空0', 'ruby': bigRuby})!;
      expect(body.plain, '朝の空0');
      expect(body.reading, isNull);
    });

    test('combined payload near 2 MiB within per-part caps passes', () {
      // ~900 KiB lyrics (900 lines x ~1000 ASCII chars),
      // ~480 KiB romanized (900 lines x ~540 ASCII chars),
      // ~450 KiB ruby JSON (within 512 KiB).
      final lyricLines = [for (var i = 0; i < 900; i++) '朝の空_$i ${'x' * 980}'];
      final romLines = [for (var i = 0; i < 900; i++) 'asa_$i ${'y' * 520}'];
      final rubyEntries = [
        for (var i = 0; i < 240; i++)
          {
            'text': lyricLines[i],
            'segments': [
              {'text': '朝', 'ruby': 'あさ'},
              {'text': lyricLines[i].substring(1)},
            ],
          },
      ];

      final payload = jsonEncode({
        'type': 'txt',
        'data': lyricLines.join('\n'),
        'romanized': {'language': 'ja-Latn', 'data': romLines.join('\n')},
        'ruby': rubyEntries,
      });

      final totalBytes = utf8.encode(payload).length;
      expect(totalBytes, greaterThan(1800 * 1024));
      expect(totalBytes, lessThan(2 * 1024 * 1024));
      expect(rubyPayloadTooLarge(jsonEncode(rubyEntries)), isFalse);

      final body = readLyricsOutput(payload, providerId: 'prov-big')!;
      expect(body.plain, isNotNull);
      expect(body.romanizedText, isNotNull);
      expect(body.reading!.byText.length, 900);
      expect(body.reading!.readingForText(lyricLines.first)?.hasRuby, isTrue);
      expect(body.reading!.readingForText(lyricLines.first)?.hasText, isTrue);
    });
  });
}
