import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/ui/lyric_pages.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Ten glyphs of the test font to a row: two four-letter words.
const _style = TextStyle(fontSize: 20);
const _width = 200.0;

/// [rows] rows of two words each, numbered so a cut shows where it fell.
String _words(int rows) =>
    [for (var i = 1; i <= rows * 2; i++) 'w${i.toString().padLeft(3, '0')}']
        .join(' ');

Future<BuildContext> _context(WidgetTester tester) async {
  await tester.pumpWidget(
    const MaterialApp(home: Material(child: SizedBox.expand())),
  );
  return tester.element(find.byType(SizedBox).last);
}

List<String> _cut(BuildContext context, KRubyText line, {int rows = 3}) => [
  for (final page in lyricPages(
    context,
    line,
    width: _width,
    maxRows: rows,
  ).pages)
    line.text.substring(page.from, page.to),
];

void main() {
  testWidgets('a line that fits is one page, as it is', (tester) async {
    final context = await _context(tester);
    for (final rows in [1, 3]) {
      final line = KRubyText(_words(rows), style: _style);
      final cut = lyricPages(context, line, width: _width, maxRows: 3);
      expect(cut.pages, [(from: 0, to: line.text.length)]);
    }
  });

  testWidgets('shares the rows evenly and cuts where the text wraps', (
    tester,
  ) async {
    final context = await _context(tester);
    final four = KRubyText(_words(4), style: _style);
    expect(lyricPages(context, four, width: _width, maxRows: 3).rows, 4);
    expect(_cut(context, four), ['w001 w002 w003 w004', 'w005 w006 w007 w008']);
    final seven = KRubyText(_words(7), style: _style);
    expect(_cut(context, seven), [
      'w001 w002 w003 w004 w005 w006',
      'w007 w008 w009 w010',
      'w011 w012 w013 w014',
    ]);
    // Only the spaces at the cuts are left out.
    expect(_cut(context, seven).join(' '), seven.text);
  });

  testWidgets('counts a ruby cluster as the text it covers', (tester) async {
    final context = await _context(tester);
    final line = KRubyText(
      _words(4),
      style: _style,
      spans: const [
        KRubySpan(start: 5, end: 9, text: 'a'),
        KRubySpan(start: 20, end: 24, text: 'b'),
      ],
    );
    expect(_cut(context, line), ['w001 w002 w003 w004', 'w005 w006 w007 w008']);
  });

  testWidgets('never cuts inside a ruby cluster', (tester) async {
    final context = await _context(tester);
    // No spaces: a row could end after any glyph but inside a cluster.
    const line = KRubyText(
      '一二三四五六七八九十甲乙丙丁戊己庚辛壬癸天地玄黄宇宙洪荒日月盈昃辰宿列張',
      style: _style,
      spans: [
        KRubySpan(start: 8, end: 12, text: 'a'),
        KRubySpan(start: 18, end: 22, text: 'b'),
      ],
    );
    final pages = lyricPages(context, line, width: _width, maxRows: 2).pages;
    expect(pages.length, greaterThan(1));
    expect(_cut(context, line, rows: 2).join(), line.text);
    for (final page in pages) {
      for (final span in line.spans) {
        expect(page.from > span.start && page.from < span.end, isFalse);
      }
    }
  });
}
