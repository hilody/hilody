import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/text/domain/reading_script.dart';
import 'package:hilody/src/text/domain/romanizer.dart';

void main() {
  group('detectReadingScript', () {
    test('counts a radical as Han, so its line is read', () {
      // Kangxi "two" and "man", then a kana line.
      final detected = detectReadingScript(const ['\u2F06\u2F08', 'そら']);

      expect(detected.languageFor('\u2F06\u2F08'), ReadingLang.ja);
    });

    test('Korean song with an English section romanizes Korean lines only', () {
      const lines = [
        '밤하늘 아래서 노래해',
        'Every night I walk alone',
        '바람이 불어오는 길',
        'Holding on to yesterday',
      ];
      final result = detectReadingScript(lines);

      expect(result.songLanguage, ReadingLang.ko);
      expect(result.languageFor('밤하늘 아래서 노래해'), ReadingLang.ko);
      expect(result.languageFor('바람이 불어오는 길'), ReadingLang.ko);
      expect(result.languageFor('Every night I walk alone'), isNull);
      expect(result.languageFor('Holding on to yesterday'), isNull);
    });

    test(
      'Japanese song of all kanji except one kana detects ja for every line',
      () {
        const lines = ['夜空星光', '遠山白雲', '静寂の海', '明日世界'];
        final result = detectReadingScript(lines);

        expect(result.songLanguage, ReadingLang.ja);
        for (final line in lines) {
          expect(result.languageFor(line), ReadingLang.ja, reason: line);
        }
      },
    );

    test('Han-only song uses explicit ISO 639-3 tag when languageDetected is false', () {
      const lines = ['月光如水', '山河依旧'];

      final jpn = detectReadingScript(
        lines,
        trackLanguage: 'jpn',
        languageDetected: false,
      );
      expect(jpn.songLanguage, ReadingLang.ja);
      expect(jpn.languageFor('月光如水'), ReadingLang.ja);

      final zho = detectReadingScript(
        lines,
        trackLanguage: 'zho',
        languageDetected: false,
      );
      expect(zho.songLanguage, ReadingLang.zh);
      expect(zho.languageFor('月光如水'), ReadingLang.zh);
    });

    test('ignores trackLanguage when languageDetected is true', () {
      const lines = ['月光如水', '山河依旧'];

      final guessedJpn = detectReadingScript(
        lines,
        trackLanguage: 'jpn',
        languageDetected: true,
      );
      expect(guessedJpn.songLanguage, ReadingLang.zh);
      expect(guessedJpn.languageFor('月光如水'), ReadingLang.zh);

      final guessedYue = detectReadingScript(
        lines,
        trackLanguage: 'yue',
        languageDetected: true,
      );
      expect(guessedYue.songLanguage, ReadingLang.zh);
    });

    test(
      'Cantonese tag yue disables on-device transliteration when explicit',
      () {
        const lines = ['月光如水', '山河依旧'];

        final yue = detectReadingScript(
          lines,
          trackLanguage: 'yue',
          languageDetected: false,
        );
        expect(yue.songLanguage, isNull);
        expect(yue.lineLanguages, isEmpty);
      },
    );

    test(
      'fewer than 10% Han/kana/Hangul among Unicode letters returns null',
      () {
        // 91 Latin + 9 kana = 9% -> null.
        final under = ['a' * 91, 'あ' * 9];
        expect(detectSongReadingLang(under), isNull);
        expect(detectReadingScript(under).lineLanguages, isEmpty);

        // 90 Latin + 10 kana = 10% -> ja.
        final exact = ['a' * 90, 'あ' * 10];
        expect(detectSongReadingLang(exact), ReadingLang.ja);

        // 1 Han + 10 Cyrillic letters = 1/11 (< 10%) -> null.
        expect(detectSongReadingLang(const ['星абвгдежзий']), isNull);

        // 1 Han + 9 Cyrillic letters = 1/10 (exact 10% boundary) -> zh.
        expect(detectSongReadingLang(const ['星абвгдежзи']), ReadingLang.zh);
      },
    );

    test('digits, punctuation, and whitespace are excluded from the letter denominator', () {
      // 1 Han + 10 Thai digits (U+0E50..U+0E59) = 1/1 letter -> zh.
      expect(detectSongReadingLang(const ['星๐๑๒๓๔๕๖๗๘๙']), ReadingLang.zh);

      // 1 Han + 10 ASCII digits + punctuation/whitespace = 1/1 letter -> zh.
      expect(
        detectSongReadingLang(const ['星 0123456789 !?.,;:()—♪']),
        ReadingLang.zh,
      );

      // Thai digits + Thai currency/punctuation do not dilute, while Thai
      // letters do count in the denominator.
      expect(detectSongReadingLang(const ['星กขคฆงจฉชซฌ']), isNull);
      expect(detectSongReadingLang(const ['星กขคฆงจฉชซ']), ReadingLang.zh);
    });

    test('empty, punctuation-only, or Latin-only lyrics return null', () {
      expect(detectSongReadingLang(const []), isNull);
      expect(detectSongReadingLang(const ['', '   ', '♪ 12345 !?']), isNull);
      expect(
        detectSongReadingLang(const ['Walking down the rainy road']),
        isNull,
      );
    });

    test('non-CJK scripts like Cyrillic are not transliterated', () {
      expect(detectSongReadingLang(const ['Тихая ночь над рекой']), isNull);
    });

    test('supports CJK Extension B surrogate pairs as Han', () {
      const lines = ['\u{2000B}\u{2000B}'];
      final result = detectReadingScript(lines);
      expect(result.songLanguage, ReadingLang.zh);
      expect(result.languageFor('\u{2000B}\u{2000B}'), ReadingLang.zh);
    });
  });
}
