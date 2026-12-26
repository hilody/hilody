import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics.dart';
import 'package:hilody/src/lyrics/ui/lyric_typing.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

/// The test font draws every letter as a solid 20 × 20 square.
const _style = TextStyle(fontSize: 20, height: 1, color: Color(0xFF000000));
final _boundary = GlobalKey();

Duration _ms(int ms) => Duration(milliseconds: ms);

LyricWord _word(int from, int to, [int start = 1000, int end = 2000]) =>
    LyricWord(_ms(start), _ms(end), from, to);

List<String> _pieces(String text, List<KSweepSpan> spans) => [
  for (final span in spans) text.substring(span.from, span.to),
];

List<int> _times(List<KSweepSpan> spans) => [
  for (final span in spans) span.start.inMilliseconds,
];

Widget _host(Widget child, {double width = 400, double scale = 1}) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: Align(
          alignment: Alignment.topLeft,
          child: RepaintBoundary(
            key: _boundary,
            child: SizedBox(width: width, child: child),
          ),
        ),
      ),
    );

Widget _typed(
  Widget child,
  List<KSweepSpan> spans,
  ValueListenable<Duration>? position, {
  List<KRubySpan> ruby = const [],
}) => KTextSweep(
  spans: spans,
  position: position,
  unsung: 0,
  ruby: ruby,
  child: child,
);

/// Reads the opacity of painted pixels.
Future<int Function(Offset at)> _pixels(WidgetTester tester) async {
  final render =
      _boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  late final int width;
  final data = await tester.runAsync(() async {
    final image = await render.toImage();
    width = image.width;
    final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    return bytes!;
  });
  return (Offset at) =>
      data!.getUint8((at.dy.floor() * width + at.dx.floor()) * 4 + 3);
}

void main() {
  test('one unit is one character as displayed', () {
    // Precomposed, the same letters with separate marks, a joined emoji and a
    // flag.
    const text = 'ừẫỗe\u0302\u0301👨‍👩‍👧🇻🇳';
    final spans = lyricTypedSpans(text, [_word(0, text.length)]);
    expect(_pieces(text, spans), [
      'ừ',
      'ẫ',
      'ỗ',
      'e\u0302\u0301',
      '👨‍👩‍👧',
      '🇻🇳',
    ]);
  });

  test('the characters of a word share its time evenly', () {
    const text = 'abcd ef';
    final spans = lyricTypedSpans(text, [
      _word(0, 4, 1000, 2000),
      _word(5, 7, 3000, 3500),
    ]);
    expect(_pieces(text, spans), ['a', 'b', 'c', 'd ', 'e', 'f']);
    expect(_times(spans), [1000, 1250, 1500, 1750, 3000, 3250]);
    expect(spans.every((s) => s.start == s.end), isTrue);
  });

  for (final word in ['مرحبا', 'नमस्ते', 'ᠮᠣᠩᠭᠣᠯ', '\uFEFB']) {
    test('a joining script word lights whole: $word', () {
      final spans = lyricTypedSpans(word, [_word(0, word.length)]);
      expect(_pieces(word, spans), [word]);
      expect(_times(spans), [1000]);
    });
  }

  test('a mixed line still types its Latin words', () {
    const text = 'hi مرحبا';
    final spans = lyricTypedSpans(text, [_word(0, 2), _word(3, text.length)]);
    expect(_pieces(text, spans), ['h', 'i ', 'مرحبا']);
  });

  testWidgets('a reading over two words shows at once', (tester) async {
    const ruby = [KRubySpan(start: 0, end: 4, text: 'x')];
    final spans = lyricTypedSpans('aabb', [
      _word(0, 2, 1000, 2000),
      _word(2, 4, 3000, 4000),
    ], ruby: ruby);
    expect(spans, hasLength(1));
    final position = ValueNotifier(_ms(999));
    await tester.pumpWidget(
      _host(
        _typed(
          const KRubyText('aabb', spans: ruby, style: _style),
          spans,
          position,
          ruby: ruby,
        ),
      ),
    );
    final box = tester.getRect(find.text('aabb'));
    final reading = tester.getCenter(find.text('x'));
    final ends = [
      reading,
      Offset(box.left + 10, box.center.dy),
      Offset(box.right - 10, box.center.dy),
    ];
    var alpha = await _pixels(tester);
    expect([for (final at in ends) alpha(at)], [0, 0, 0]);
    position.value = _ms(1000);
    await tester.pump();
    alpha = await _pixels(tester);
    expect([for (final at in ends) alpha(at)], [255, 255, 255]);
  });

  testWidgets('text added before the first word is never hidden', (
    tester,
  ) async {
    const text = 'say("ab");';
    final spans = lyricTypedSpans(text, [_word(5, 7)]);
    expect(_pieces(text, spans), ['say("', 'a', 'b', '");']);
    expect(_times(spans), [0, 1000, 1500, 2000]);
    await tester.pumpWidget(
      _host(
        _typed(
          const Text(text, style: _style),
          spans,
          ValueNotifier(Duration.zero),
        ),
      ),
    );
    final alpha = await _pixels(tester);
    for (var letter = 0; letter < 10; letter++) {
      expect(
        alpha(Offset(letter * 20 + 10, 10)),
        letter < 5 ? 255 : 0,
        reason: 'letter $letter',
      );
    }
  });

  test('without word times everything shows from the start', () {
    const text = 'no times here';
    final spans = lyricTypedSpans(text, const []);
    expect(_pieces(text, spans), [text]);
    expect(_times(spans), [0]);
  });

  testWidgets('typing keeps the height and rows of the bare text', (
    tester,
  ) async {
    const text = 'aaaa bbbb cccc';
    final spans = lyricTypedSpans(text, [
      _word(0, 4, 0, 400),
      _word(5, 9, 400, 800),
      _word(10, 14, 800, 1200),
    ]);
    for (final (width, scale) in [(600.0, 1.0), (200.0, 1.0), (200.0, 2.0)]) {
      await tester.pumpWidget(
        _host(
          const Text(text, style: _style),
          width: width,
          scale: scale,
        ),
      );
      final size = tester.getSize(find.text(text));
      final rows = tester
          .renderObject<RenderParagraph>(find.byType(RichText))
          .getBoxesForSelection(
            const TextSelection(baseOffset: 0, extentOffset: text.length),
          );
      final position = ValueNotifier(Duration.zero);
      await tester.pumpWidget(
        _host(
          _typed(const Text(text, style: _style), spans, position),
          width: width,
          scale: scale,
        ),
      );
      for (var ms = 0; ms <= 1200; ms += 100) {
        position.value = _ms(ms);
        await tester.pump();
        expect(tester.getSize(find.text(text)), size);
        expect(
          tester
              .renderObject<RenderParagraph>(find.byType(RichText))
              .getBoxesForSelection(
                const TextSelection(baseOffset: 0, extentOffset: text.length),
              ),
          rows,
        );
      }
    }
  });

  testWidgets('without a position the text is shown whole', (tester) async {
    final spans = lyricTypedSpans('ab', [_word(0, 2)]);
    await tester.pumpWidget(
      _host(_typed(const Text('ab', style: _style), spans, null)),
    );
    final alpha = await _pixels(tester);
    expect(alpha(const Offset(10, 10)), 255);
    expect(alpha(const Offset(30, 10)), 255);
  });

  testWidgets('only a new character repaints, and nothing rebuilds', (
    tester,
  ) async {
    final spans = lyricTypedSpans('abcd', [_word(0, 4, 0, 4000)]);
    final position = ValueNotifier(Duration.zero);
    await tester.pumpWidget(
      _host(_typed(const Text('abcd', style: _style), spans, position)),
    );
    final render = tester.renderObject(find.byType(KTextSweep));
    var rebuilds = 0;
    debugOnRebuildDirtyWidget = (_, _) => rebuilds++;
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    var repaints = 0;
    for (var i = 1; i <= 100; i++) {
      position.value = _ms(i * 9);
      if (render.debugNeedsPaint) repaints++;
      await tester.pump();
    }
    expect(repaints, 0);
    position.value = _ms(1000);
    expect(render.debugNeedsPaint, isTrue);
    await tester.pump();
    debugOnRebuildDirtyWidget = null;
    expect(rebuilds, 0);
  });

  testWidgets('the hidden line is still read whole', (tester) async {
    final handle = tester.ensureSemantics();
    final spans = lyricTypedSpans('ab cd', [_word(0, 2), _word(3, 5)]);
    await tester.pumpWidget(
      _host(
        _typed(
          const Text('ab cd', style: _style),
          spans,
          ValueNotifier(Duration.zero),
        ),
      ),
    );
    expect(find.bySemanticsLabel('ab cd'), findsOneWidget);
    handle.dispose();
  });
}
