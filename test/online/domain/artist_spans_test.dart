import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/domain/tracks/artist_spans.dart';

/// The spans as `text` or `[text]#ref` for a linked one, easy to compare.
List<String> shape(String text, List<String> names) => [
  for (final s in splitArtistText(text, names))
    s.ref == null ? s.text : '[${s.text}]#${s.ref}',
];

void main() {
  test('every name is linked, separators stay as they are', () {
    expect(
      shape('Drake, The Weeknd & Rihanna', ['Drake', 'The Weeknd', 'Rihanna']),
      ['[Drake]#0', ', ', '[The Weeknd]#1', ' & ', '[Rihanna]#2'],
    );
  });

  test('the spans always join back to the text', () {
    const text = 'Ed Sheeran feat. Justin Bieber; Anne-Marie';
    for (final names in [
      <String>[],
      ['Ed Sheeran'],
      ['Ed Sheeran', 'Justin Bieber'],
      ['Justin Bieber', 'Anne-Marie'],
      ['Nobody'],
    ]) {
      expect(splitArtistText(text, names).map((s) => s.text).join(), text);
    }
  });

  test('a name is linked only as a whole name', () {
    // Not inside a longer name, nor a longer name of several words.
    expect(shape('Queensrÿche', ['Queen']), ['Queensrÿche']);
    expect(shape('Queen Latifah', ['Queen']), ['Queen Latifah']);
    expect(shape('The Queen', ['Queen']), ['The Queen']);
    expect(shape('Jay-Z', ['Jay']), ['Jay-Z']);
    expect(shape('AC/DC', ['DC']), ['AC/DC']);
    // The same text with the whole name linked.
    expect(shape('Queen & David Bowie', ['Queen', 'David Bowie']), [
      '[Queen]#0',
      ' & ',
      '[David Bowie]#1',
    ]);
  });

  test('a later whole name wins over an earlier part of a longer one', () {
    expect(shape('Queen Latifah & Queen', ['Queen']), [
      'Queen Latifah & ',
      '[Queen]#0',
    ]);
  });

  test('two artists with one name are linked once each, in order', () {
    expect(shape('John Smith & John Smith', ['John Smith', 'John Smith']), [
      '[John Smith]#0',
      ' & ',
      '[John Smith]#1',
    ]);
    // One ref only: the first stretch is used, the second stays plain.
    expect(shape('John Smith & John Smith', ['John Smith']), [
      '[John Smith]#0',
      ' & John Smith',
    ]);
  });

  test('names that hold the separators are found whole', () {
    expect(
      shape('Tyler, The Creator & Earth, Wind & Fire', [
        'Tyler, The Creator',
        'Earth, Wind & Fire',
      ]),
      ['[Tyler, The Creator]#0', ' & ', '[Earth, Wind & Fire]#1'],
    );
    expect(shape('Simon & Garfunkel', ['Simon & Garfunkel']), [
      '[Simon & Garfunkel]#0',
    ]);
  });

  test('artists without an id stay plain between the linked ones', () {
    expect(shape('Drake, Future & Rihanna', ['Drake', 'Rihanna']), [
      '[Drake]#0',
      ', Future & ',
      '[Rihanna]#1',
    ]);
  });

  test('joiner words and brackets are separators too', () {
    expect(shape('Ed Sheeran feat. Beyoncé', ['Ed Sheeran', 'Beyoncé']), [
      '[Ed Sheeran]#0',
      ' feat. ',
      '[Beyoncé]#1',
    ]);
    expect(shape('Song (ft. Drake)', ['Drake']), [
      'Song (ft. ',
      '[Drake]#0',
      ')',
    ]);
    expect(shape('A x B', ['A', 'B']), ['[A]#0', ' x ', '[B]#1']);
  });

  test('refs that do not fit make the whole text plain', () {
    // A name that is not in the text.
    expect(shape('Drake & Future', ['Drake', 'Rihanna']), ['Drake & Future']);
    // Out of order: the second name stands before the first.
    expect(shape('Future & Drake', ['Drake', 'Future']), ['Future & Drake']);
    // Names are case sensitive.
    expect(shape('drake', ['Drake']), ['drake']);
    // An empty name cannot be found.
    expect(shape('Drake', ['']), ['Drake']);
  });

  test('no names or no text', () {
    expect(shape('Drake', const []), ['Drake']);
    expect(splitArtistText('', ['Drake']), isEmpty);
  });

  test('signs of other scripts separate names like a comma', () {
    for (final sep in ['、', '،', '·', '•', '，', '；', '＆']) {
      expect(shape('YOASOBI${sep}Ado', ['YOASOBI', 'Ado']), [
        '[YOASOBI]#0',
        sep,
        '[Ado]#1',
      ], reason: sep);
      expect(shape('YOASOBI $sep Ado', ['YOASOBI', 'Ado']), [
        '[YOASOBI]#0',
        ' $sep ',
        '[Ado]#1',
      ], reason: sep);
    }
  });

  test('a name holding such a sign is found whole', () {
    expect(shape('Mr.Children、Ado', ['Mr.Children', 'Ado']), [
      '[Mr.Children]#0',
      '、',
      '[Ado]#1',
    ]);
    expect(shape('Mid·Night, Ado', ['Mid·Night', 'Ado']), [
      '[Mid·Night]#0',
      ', ',
      '[Ado]#1',
    ]);
    expect(shape('Mid·Night', ['Mid·Night']), ['[Mid·Night]#0']);
    const text = 'A•B、C';
    expect(splitArtistText(text, ['A', 'B']).map((s) => s.text).join(), text);
  });

  test('a long run of spaces in an edited credit is cut at once', () {
    final text = 'Binz, a${' ' * 3000}y';
    final watch = Stopwatch()..start();
    final spans = splitEditedArtists(text, [text], ['Binz', 'Karik']);
    expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
    expect(spans.map((s) => s.ref), [0, null, 1]);
  });

  group('an edited credit', () {
    const ewf = ['Earth, Wind & Fire', 'AC/DC'];
    const two = ['Binz', 'Karik'];
    // Text, the library's split of it, the plugin names, the expected spans.
    for (final (text, shows, plugin, wanted) in [
      (
        'Earth, Wind & Fire, AC/DC feat. X',
        ['Earth, Wind & Fire, AC/DC', 'X'],
        ewf,
        ['[Earth, Wind & Fire]#0', ', ', '[AC/DC]#1', ' feat. X'],
      ),
      (
        'Earth, Wind & Fire, AC/DC, X',
        ['Earth, Wind & Fire, AC/DC, X'],
        ewf,
        ['[Earth, Wind & Fire]#0', ', ', '[AC/DC]#1', ', X'],
      ),
      (
        'Earth, Wind & Fire, AC/DC',
        ['Earth, Wind & Fire, AC/DC'],
        ewf,
        ['[Earth, Wind & Fire]#0', ', ', '[AC/DC]#1'],
      ),
      (
        'Earth, Wind & Fire, ACDC',
        ['Earth, Wind & Fire, ACDC'],
        ewf,
        ['[Earth, Wind & Fire]#0', ', ', '[ACDC]#1'],
      ),
      ('Ed', ['Ed'], ['Ed Sheeran'], ['[Ed]#0']),
      (
        'Binz, Karik VN',
        ['Binz, Karik VN'],
        two,
        ['[Binz]#0', ', ', '[Karik VN]#1'],
      ),
      (
        'Binz, Touliver',
        ['Binz, Touliver'],
        ['Binz'],
        ['[Binz]#0', ', Touliver'],
      ),
      ('Touliver', ['Touliver'], two, ['Touliver']),
      ('Binz', ['Binz'], two, ['[Binz]#0']),
      ('Karik, Binz', ['Karik, Binz'], two, ['[Karik]#1', ', ', '[Binz]#0']),
      (
        'Simon & Garfunkel',
        ['Simon & Garfunkel'],
        ['Binz'],
        ['[Simon & Garfunkel]#0'],
      ),
      // Two new names for two artists, cut at the comma.
      ('A, B', ['A, B'], two, ['[A]#0', ', ', '[B]#1']),
      // The longer name is not broken by the shorter one.
      (
        'Earth, Wind & Fire',
        ['Earth, Wind & Fire'],
        ['Earth', 'Earth, Wind & Fire'],
        ['[Earth, Wind & Fire]#1'],
      ),
      // A joiner letter that starts a new name stays in it.
      (
        'Binz, X Japan',
        ['Binz, X Japan'],
        two,
        ['[Binz]#0', ', ', '[X Japan]#1'],
      ),
      ('binz', ['binz'], two, ['[binz]#0']),
      // A bracket after a plugin name.
      (
        'Binz (feat. X)',
        ['Binz (feat. X)'],
        ['Binz'],
        ['[Binz]#0', ' (feat. X)'],
      ),
      (
        'Binz, Karik [X]',
        ['Binz, Karik [X]'],
        two,
        ['[Binz]#0', ', ', '[Karik]#1', ' [X]'],
      ),
      (
        'Binz (feat. Karik VN)',
        ['Binz (feat. Karik VN)'],
        two,
        ['[Binz]#0', ' (feat. ', '[Karik VN]#1', ')'],
      ),
      (
        'Binz, Rik (Live)',
        ['Binz, Rik (Live)'],
        two,
        ['[Binz]#0', ', ', '[Rik (Live)]#1'],
      ),
      ('A & Karik', ['A & Karik'], two, ['[A]#0', ' & ', '[Karik]#1']),
      ('A; B', ['A', 'B'], <String>[], ['A; B']),
    ]) {
      test(text, () {
        final spans = splitEditedArtists(text, shows, plugin);
        expect([
          for (final s in spans)
            s.ref == null ? s.text : '[${s.text}]#${s.ref}',
        ], wanted);
        expect(spans.map((s) => s.text).join(), text);
      });
    }
  });
}
