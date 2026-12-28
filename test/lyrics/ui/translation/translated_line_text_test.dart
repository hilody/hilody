import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/ui/lyric_sweep.dart';
import 'package:hilody/src/lyrics/ui/translation/line_translation.dart';
import 'package:hilody/src/lyrics/ui/translation/translated_line_text.dart';
import 'package:hilody/src/lyrics/ui/translation/translation_placeholder.dart';
import 'package:hilody/src/text/domain/line_reading.dart';
import 'package:hilody/src/text/domain/reading_segment.dart';
import 'package:hilody/src/text/domain/ruby_span.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

const _main = TextStyle(fontSize: 20, height: 1.2);
const _under = TextStyle(fontSize: 12, height: 1.2);
const _small = TextStyle(fontSize: 10, height: 1.2);

Future<void> _pump(
  WidgetTester tester,
  LineTranslation translation, {
  TextAlign align = TextAlign.start,
  double width = 300,
}) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: width,
          child: DefaultTextStyle(
            style: _main,
            textAlign: align,
            child: TranslatedLineText(
              original: 'Original',
              translation: translation,
              translationStyle: _under,
              originalStyle: _small,
              textAlign: align,
              duration: Duration.zero,
            ),
          ),
        ),
      ),
    ),
  ),
);

const _sung = Color(0xFF00FF00);

/// A sung line with its reading and a replacing translation.
Future<void> _pumpSwept(
  WidgetTester tester, {
  required bool current,
  bool replace = true,
  List<ReadingSegment> segments = const [
    ReadingSegment(srcStart: 0, srcEnd: 2, readStart: 0, readEnd: 5),
  ],
  List<RubySpan> ruby = const [],
}) {
  final position = ValueNotifier(Duration.zero);
  addTearDown(position.dispose);
  return tester.pumpWidget(
    MaterialApp(
      home: DefaultTextStyle(
        style: _main,
        child: TranslatedLineText(
          original: '夜空',
          translation: LineTranslation(text: 'Bản dịch', replace: replace),
          translationStyle: _under,
          originalStyle: _small,
          readingStyle: _small,
          reading: LineReading(text: 'yozora', ruby: ruby, segments: segments),
          sweep: (
            words: const [LyricWord(Duration.zero, Duration(seconds: 1), 0, 2)],
            position: current ? position : null,
            unsung: lyricUnsung,
            sung: _sung,
            atOnce: false,
            mark: null,
          ),
          textAlign: TextAlign.start,
          duration: Duration.zero,
        ),
      ),
    ),
  );
}

Color? _colorOf(WidgetTester tester, String text) =>
    DefaultTextStyle.of(tester.element(find.text(text))).style.color;

Finder _sweepOf(String text) =>
    find.ancestor(of: find.text(text), matching: find.byType(KTextSweep));

void main() {
  for (final replace in [true, false]) {
    testWidgets('the reading row is swept, replace $replace', (tester) async {
      await _pumpSwept(tester, current: true, replace: replace);
      final spans = tester.widget<KTextSweep>(_sweepOf('yozora')).spans;
      expect(spans.single.to, 5);
      expect(spans.single.end, const Duration(seconds: 1));
      expect(_colorOf(tester, 'yozora'), _sung);
      expect(_sweepOf('夜空'), findsOneWidget);
      expect(_sweepOf('Bản dịch'), findsNothing);
      if (replace) expect(_colorOf(tester, '夜空'), _sung);
    });
  }

  testWidgets('a line that is not sung keeps its colours', (tester) async {
    await _pumpSwept(tester, current: false);
    expect(_colorOf(tester, 'yozora'), _small.color);
    expect(_colorOf(tester, '夜空'), _small.color);
    expect(_sweepOf('yozora'), findsOneWidget);
  });

  testWidgets('furigana is swept with its base text', (tester) async {
    await _pumpSwept(
      tester,
      current: true,
      // A replaced original shows no furigana.
      replace: false,
      ruby: const [RubySpan(start: 0, end: 2, text: 'よぞら')],
    );
    await tester.pumpAndSettle();
    final sweep = find.ancestor(
      of: find.byType(KRubyText),
      matching: find.byType(KTextSweep),
    );
    expect(tester.widget<KTextSweep>(sweep).ruby, hasLength(1));
    expect(tester.widget<KRubyText>(find.byType(KRubyText)).rubyColor, _sung);
  });

  testWidgets('a reading without segments is left as it is', (tester) async {
    await _pumpSwept(tester, current: true, segments: const []);
    expect(_sweepOf('yozora'), findsNothing);
    expect(_colorOf(tester, 'yozora'), _small.color);
  });

  testWidgets('under: the translation sits below the original', (tester) async {
    await _pump(tester, const LineTranslation(text: 'Bản dịch'));
    expect(
      tester.getTopLeft(find.text('Bản dịch')).dy,
      greaterThan(tester.getBottomLeft(find.text('Original')).dy),
    );
  });

  testWidgets('replace: the small original sits above the translation', (
    tester,
  ) async {
    await _pump(tester, const LineTranslation(text: 'Bản dịch', replace: true));
    expect(
      tester.getTopLeft(find.text('Bản dịch')).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(find.text('Original')).dy),
    );
    expect(tester.getSize(find.text('Original')).height, lessThan(15));
  });

  testWidgets('pending: a bar of about 55 % of the width stands under the '
      'original', (tester) async {
    await _pump(tester, const LineTranslation(pending: true));
    final bar = find.byKey(translationPlaceholderKey);
    expect(tester.getSize(bar).width, 300);
    expect(
      tester.getTopLeft(bar).dy,
      greaterThan(tester.getBottomLeft(find.text('Original')).dy),
    );
    final fill = tester.getSize(
      find.descendant(of: bar, matching: find.byType(DecoratedBox)),
    );
    expect(fill.width, closeTo(300 * 0.55, 0.5));
    expect(
      tester
          .getTopLeft(
            find.descendant(of: bar, matching: find.byType(DecoratedBox)),
          )
          .dx,
      0,
    );
  });

  testWidgets('pending with centred text: the bar is centred', (tester) async {
    await _pump(
      tester,
      const LineTranslation(pending: true),
      align: TextAlign.center,
    );
    final fill = find.descendant(
      of: find.byKey(translationPlaceholderKey),
      matching: find.byType(DecoratedBox),
    );
    expect(tester.getCenter(fill).dx, closeTo(150, 0.5));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('nothing to show: the original alone', (tester) async {
    await _pump(tester, const LineTranslation());
    expect(find.byType(Column), findsNothing);
    expect(find.text('Original'), findsOneWidget);
  });

  testWidgets('a blank original gets no bar', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: DefaultTextStyle(
          style: _main,
          child: TranslatedLineText(
            original: '  ',
            translation: const LineTranslation(pending: true),
            translationStyle: _under,
            originalStyle: _small,
            textAlign: TextAlign.start,
            duration: Duration.zero,
          ),
        ),
      ),
    );
    expect(find.byKey(translationPlaceholderKey), findsNothing);
  });
}
