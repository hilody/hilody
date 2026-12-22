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

  test('names of an edited credit find their plugin artists', () {
    for (final (shows, plugin, wanted) in [
      (['Ed'], ['Ed Sheeran'], [0]),
      (['Binz', 'Karik VN'], ['Binz', 'Karik'], [0, 1]),
      (['Binz', 'Touliver'], ['Binz'], [0, null]),
      (['Touliver'], ['Binz', 'Karik'], [null]),
      (['Binz'], ['Binz', 'Karik'], [0]),
      (['karik', 'Binz'], ['Binz', 'Karik'], [1, 0]),
      (['A', 'B'], <String>[], [null, null]),
    ]) {
      expect(matchEditedArtists(shows, plugin), wanted, reason: '$shows');
    }
  });
}
