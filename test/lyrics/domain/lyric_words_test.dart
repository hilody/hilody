import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lrc_parser.dart';
import 'package:hilody/src/lyrics/domain/lyric_words.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/domain/lyrics_content_hash.dart';

Duration _ms(int ms) => Duration(milliseconds: ms);

LyricWord _word(int start, int end, int from, int to) =>
    LyricWord(_ms(start), _ms(end), from, to);

List<LyricLine> _lines(String lrc) =>
    parseLyricsText(lrc, LyricsOrigin.lrc)!.lines;

List<LyricWord> _words(String lrc) => _lines(lrc).first.words;

void main() {
  test('offsets point at each word of the shown text', () {
    final line = _lines(
      '[00:10.00]  <00:10.00>  Hi 😀 <00:11.00>  there  '
      '<00:12.00>you<00:13.00>  ',
    ).single;
    expect(line.text, 'Hi 😀   there  you');
    expect(
      [for (final w in line.words) line.text.substring(w.from, w.to)],
      ['Hi 😀', 'there', 'you'],
    );
  });

  test('text that was not trimmed keeps its leading blanks', () {
    final words = lyricWordsOf(
      [(_ms(1000), '  a '), (_ms(1500), 'b  ')],
      text: '  a b  ',
      lineTime: _ms(1000),
    );
    expect(words, [_word(1000, 1500, 2, 3), _word(1500, 2500, 4, 5)]);
  });

  test('a closing tag ends the last word', () {
    expect(_words('[00:01.00]<00:01.00>a<00:01.40>b<00:05.00>'), [
      _word(1000, 1400, 0, 1),
      _word(1400, 5000, 1, 2),
    ]);
  });

  test('a blank piece leaves a rest between two words', () {
    expect(_words('[00:01.00]<00:01.00>a<00:01.50> <00:02.00>b<00:02.20>'), [
      _word(1000, 1500, 0, 1),
      _word(2000, 2200, 2, 3),
    ]);
  });

  group('without a closing tag the last word ends', () {
    const two = '[00:01.00]<00:01.00>a<00:01.40>b';

    test('at the next line', () {
      expect(_words('$two\n[00:01.90]next').last.end, _ms(1900));
    });

    test('one second on when the next line is far', () {
      expect(_words('$two\n[00:21.00]next').last.end, _ms(2400));
    });

    test('one second on at the end of the song', () {
      expect(_words(two).last.end, _ms(2400));
    });

    test('one second on when it starts after the next line', () {
      expect(_words('$two\n[00:01.20]next').last.end, _ms(2400));
    });

    test('at the first later line, not one of the same time', () {
      final words = _words('$two\n[00:01.00]same time\n[00:01.90]next');
      expect(words.last.end, _ms(1900));
    });
  });

  test('a leading empty piece is not compared with the first tag', () {
    expect(_words('[00:10.50]<00:10.48>Hi <00:10.90>you'), [
      _word(10480, 10900, 0, 2),
      _word(10900, 11900, 3, 6),
    ]);
  });

  group('the line is followed as a whole when', () {
    void expectNoWords(String lrc, String text) {
      final line = _lines(lrc).first;
      expect(line.words, isEmpty);
      expect(line.text, text);
    }

    test('a word goes back in time', () {
      expectNoWords('[00:01.00]<00:02.00>a<00:01.50>b<00:03.00>', 'ab');
    });

    test('the closing tag goes back in time', () {
      expectNoWords('[00:01.00]<00:01.00>a<00:02.00>b<00:01.50>', 'ab');
    });

    test('the words start after the next line', () {
      expectNoWords('[00:01.00]<00:03.00>a<00:03.50>b\n[00:02.00]c', 'ab');
    });

    test('every tag is before the line', () {
      expectNoWords('[00:10.00]<00:01.00>a<00:02.00>b<00:03.00>', 'ab');
    });

    test('there is one word with no closing tag', () {
      expectNoWords('[00:01.00]<00:01.00>alone', 'alone');
    });

    test('there are more than $maxLyricWords words', () {
      String row(int n) =>
          '[00:01.00]${List.filled(n, '<00:01.00>a ').join()}<00:02.00>';
      expect(_words(row(maxLyricWords)), hasLength(maxLyricWords));
      expectNoWords(
        row(maxLyricWords + 1),
        List.filled(maxLyricWords + 1, 'a').join(' '),
      );
    });
  });

  test('one word with a closing tag is kept', () {
    expect(_words('[00:01.00]<00:01.00>alone<00:01.70>'), [
      _word(1000, 1700, 0, 5),
    ]);
  });

  test('equal tags and words running past the next line are kept', () {
    expect(
      _words(
        '[00:01.00]<00:01.00>a<00:01.00>b<00:01.80>c<00:04.00>\n'
        '[00:02.00]next',
      ),
      [
        _word(1000, 1000, 0, 1),
        _word(1000, 1800, 1, 2),
        _word(1800, 4000, 2, 3),
      ],
    );
  });

  test('[offset:] moves the ends too', () {
    expect(_words('[offset:500]\n[00:02.00]<00:02.00>a<00:02.50>b<00:03.00>'), [
      _word(1500, 2000, 0, 1),
      _word(2000, 2500, 1, 2),
    ]);
  });

  test('word tags do not change the content hash', () {
    expect(
      lyricsContentHash(
        _lines(
          '[00:01.00] <00:01.00> one <00:01.50> <00:02.00> two <00:02.50>',
        ),
      ),
      lyricsContentHash(_lines('[00:01.00]one   two')),
    );
  });
}
