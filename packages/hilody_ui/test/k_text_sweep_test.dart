import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

/// The test font draws every letter as a solid 20 × 20 square.
const _style = TextStyle(fontSize: 20, height: 1, color: Color(0xFF000000));
const _full = 255;

/// The test font has no Arabic letters: a background gives them ink.
final _inked = _style.copyWith(background: Paint());
const _dim = 128;
final _boundary = GlobalKey();

Duration _ms(int ms) => Duration(milliseconds: ms);

KSweepSpan _span(int from, int to, int start, int end) =>
    KSweepSpan(from: from, to: to, start: _ms(start), end: _ms(end));

/// Two words of four letters: one row each at 100 wide.
const _twoRows = 'aaaa bbbb';
final _twoWords = [_span(0, 4, 0, 1000), _span(5, 9, 1000, 2000)];

Widget _host(Widget child, {double width = 200, double scale = 1}) =>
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

Widget _sweep(
  Widget child,
  List<KSweepSpan> spans,
  ValueListenable<Duration>? position, {
  List<KRubySpan> ruby = const [],
  double unsung = 0.5,
}) => KTextSweep(
  spans: spans,
  position: position,
  unsung: unsung,
  ruby: ruby,
  child: child,
);

/// Reads the opacity of painted pixels.
Future<int Function(int x, int y)> _pixels(WidgetTester tester) async {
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
  return (x, y) => data!.getUint8((y * width + x) * 4 + 3);
}

Matcher get _lit => closeTo(_full, 3);
Matcher get _unlit => closeTo(_dim, 3);

void main() {
  testWidgets('a place on a word is told for a text never swept', (
    tester,
  ) async {
    KSweepPlace? place(int span, {bool pill = false}) => KTextSweep.placeOf(
      tester.renderObject(find.byType(RepaintBoundary).first),
      span,
      pill: pill,
    );
    await tester.pumpWidget(
      _host(
        _sweep(const Text(_twoRows, style: _style), _twoWords, null),
        width: 100,
      ),
    );
    final second = place(1)!;
    // The second word is on the second row.
    expect((second.box.left, second.box.top, second.box.width), (0, 20, 80));
    expect(second.size, 20);
    expect(second.baseline, inInclusiveRange(second.box.top, 40));
    expect(second.top, closeTo(second.baseline - .705 * 20, .01));
    expect(second.high, isFalse);
    // The ground behind a marked word is taller than its letters.
    expect(place(1, pill: true)!.top, closeTo(second.baseline - .86 * 20, .01));
    expect(place(2), isNull);

    await tester.pumpWidget(
      _host(
        _sweep(const Text('Đèn', style: _style), [_span(0, 3, 0, 0)], null),
      ),
    );
    final accented = place(0)!;
    expect(accented.high, isTrue);
    expect(accented.top, closeTo(accented.baseline - .93 * 20, .01));

    // Readings stand above the letters: the ball goes on them.
    await tester.pumpWidget(
      _host(
        _sweep(
          const KRubyText(
            'aabb',
            spans: [KRubySpan(start: 0, end: 2, text: 'x')],
            style: _style,
          ),
          [_span(0, 4, 0, 0)],
          null,
          ruby: const [KRubySpan(start: 0, end: 2, text: 'x')],
        ),
      ),
    );
    final read = place(0)!;
    expect(read.top, read.box.top);

    // A combining mark with a time of its own stands with its letter.
    await tester.pumpWidget(
      _host(
        _sweep(const Text('xa\u0301 b', style: _style), [
          _span(0, 1, 0, 0),
          _span(2, 3, 0, 0),
        ], null),
      ),
    );
    expect(place(1)!.box, place(0)!.box);
  });

  testWidgets('the caret stands after the last span reached', (tester) async {
    final position = ValueNotifier(_ms(-1));
    final on = ValueNotifier(true);
    final cells = <Rect>[];
    final caret = KSweepCaret(
      paint: (canvas, cell, direction) => canvas.drawRect(
        cell.topLeft & const Size(2, 20),
        Paint()..color = const Color(0xFF000000),
      ),
      on: on,
      moved: (sweep, cell) => cells.add(cell),
    );
    Widget host(ValueListenable<Duration>? position, String text) => _host(
      KTextSweep(
        spans: _twoWords,
        position: position,
        unsung: 0,
        caret: caret,
        child: Text(text, style: _style),
      ),
      width: 100,
    );
    Rect at(double x, double top) => Rect.fromLTRB(x, top, x, top + 20);

    // Before the first span.
    await tester.pumpWidget(host(position, _twoRows));
    expect(cells.last, at(0, 0));

    position.value = _ms(0);
    await tester.pump();
    expect(cells.last, at(80, 0));
    // Painted, over what is still hidden.
    var pixels = await _pixels(tester);
    expect(pixels(81, 10), _lit);
    expect(pixels(10, 30), 0);

    // On the second row.
    position.value = _ms(1000);
    await tester.pump();
    expect(cells.last, at(80, 20));

    // It blinks without moving.
    final told = cells.length;
    on.value = false;
    await tester.pump();
    pixels = await _pixels(tester);
    expect(pixels(81, 30), 0);
    expect(cells, hasLength(told));

    // Without a position it is after the last span, over the whole text.
    on.value = true;
    cells.clear();
    await tester.pumpWidget(host(null, _twoRows));
    await tester.pumpAndSettle();
    pixels = await _pixels(tester);
    expect(pixels(81, 30), _lit);
    expect(pixels(10, 10), _lit);
  });

  testWidgets('the caret stands left of right to left text', (tester) async {
    Rect? cell;
    await tester.pumpWidget(
      _host(
        KTextSweep(
          spans: [_span(0, 4, 0, 0)],
          position: null,
          unsung: 0,
          caret: KSweepCaret(
            paint: (_, _, _) {},
            on: ValueNotifier(true),
            moved: (_, at) => cell = at,
          ),
          child: Text(
            '\u0628\u0628\u0628\u0628',
            style: _inked,
            textDirection: TextDirection.rtl,
          ),
        ),
      ),
    );
    final paragraph = tester.renderObject<RenderParagraph>(
      find.byType(RichText),
    );
    final left = paragraph
        .getBoxesForSelection(
          const TextSelection(baseOffset: 0, extentOffset: 4),
        )
        .map((box) => box.left)
        .reduce((a, b) => a < b ? a : b);
    expect(cell!.left, left);
  });

  testWidgets('keeps the size and rows of the bare text', (tester) async {
    for (final scale in [1.0, 2.0]) {
      Future<(Size, List<TextBox>)> measure(Widget child) async {
        await tester.pumpWidget(_host(child, width: 100 * scale, scale: scale));
        final paragraph = tester.renderObject<RenderParagraph>(
          find.byType(RichText),
        );
        return (
          tester.getSize(find.byKey(_boundary)),
          paragraph.getBoxesForSelection(
            const TextSelection(baseOffset: 0, extentOffset: 9),
          ),
        );
      }

      const text = Text(_twoRows, style: _style);
      final bare = await measure(text);
      final wrapped = await measure(
        _sweep(text, _twoWords, ValueNotifier(_ms(500))),
      );
      expect(bare.$1.height, 40 * scale);
      expect(wrapped.$1, bare.$1);
      expect(wrapped.$2, bare.$2);
    }
  });

  testWidgets('sung letters are full, the rest dimmed, over two rows', (
    tester,
  ) async {
    final position = ValueNotifier(_ms(500));
    await tester.pumpWidget(
      _host(
        _sweep(const Text(_twoRows, style: _style), _twoWords, position),
        width: 100,
      ),
    );

    var at = await _pixels(tester);
    expect(at(10, 10), _lit);
    expect(at(70, 10), _unlit);
    expect(at(10, 30), _unlit);
    // The soft edge is between the two levels.
    expect(at(40, 10), inExclusiveRange(_dim + 20, _full - 20));

    position.value = _ms(1500);
    await tester.pump();
    at = await _pixels(tester);
    expect(at(70, 10), _lit);
    expect(at(10, 30), _lit);
    expect(at(70, 30), _unlit);

    position.value = _ms(2000);
    await tester.pump();
    at = await _pixels(tester);
    expect(at(70, 30), _lit);
  });

  testWidgets('a word over two rows is swept along both', (tester) async {
    await tester.pumpWidget(
      _host(
        _sweep(const Text(_twoRows, style: _style), [
          _span(0, 9, 0, 1000),
        ], ValueNotifier(_ms(250))),
        width: 100,
      ),
    );
    final at = await _pixels(tester);
    expect(at(10, 10), _lit);
    expect(at(70, 10), _unlit);
    expect(at(10, 30), _unlit);
  });

  testWidgets('the boundary of two unsung rows is dimmed once', (tester) async {
    await tester.pumpWidget(
      _host(
        _sweep(
          const Text(_twoRows, style: _style),
          _twoWords,
          ValueNotifier(Duration.zero),
        ),
        width: 100,
      ),
    );
    final at = await _pixels(tester);
    for (var y = 0; y < 40; y++) {
      expect(at(10, y), _unlit, reason: 'y $y');
    }
  });

  testWidgets('a right to left word is swept from the right', (tester) async {
    await tester.pumpWidget(
      _host(
        _sweep(Text('لالا', style: _inked, textDirection: TextDirection.rtl), [
          _span(0, 4, 0, 1000),
        ], ValueNotifier(_ms(500))),
        width: 80,
      ),
    );
    final at = await _pixels(tester);
    expect(at(70, 10), _lit);
    expect(at(10, 10), _unlit);
  });

  testWidgets('each run of a mixed line is swept its own way', (tester) async {
    // Drawn right to left: the first Arabic word, "bb", the second one.
    await tester.pumpWidget(
      _host(
        _sweep(
          Text('اا bb اا', style: _inked, textDirection: TextDirection.rtl),
          [_span(0, 2, 0, 100), _span(3, 5, 100, 200), _span(6, 8, 200, 300)],
          ValueNotifier(_ms(150)),
        ),
        width: 160,
      ),
    );
    final at = await _pixels(tester);
    expect(at(140, 10), _lit);
    expect(at(65, 10), _lit);
    expect(at(95, 10), _unlit);
    expect(at(20, 10), _unlit);
  });

  testWidgets('ruby clusters are swept with their annotation', (tester) async {
    const ruby = [
      KRubySpan(start: 0, end: 2, text: 'x'),
      KRubySpan(start: 2, end: 4, text: 'y'),
      KRubySpan(start: 4, end: 6, text: 'z'),
    ];
    const child = KRubyText('aabbcc dd', spans: ruby, style: _style);
    final position = ValueNotifier(_ms(200));
    final spans = [
      _span(0, 2, 0, 100),
      _span(2, 4, 100, 200),
      _span(4, 6, 200, 300),
      _span(7, 9, 300, 400),
    ];
    await tester.pumpWidget(
      _host(_sweep(child, spans, position, ruby: ruby), width: 300),
    );

    Offset centre(String text) => tester.getCenter(find.text(text));
    var at = await _pixels(tester);
    int alpha(Offset point) => at(point.dx.floor(), point.dy.floor());
    expect(alpha(centre('x')), _lit);
    expect(alpha(centre('y')), _lit);
    expect(alpha(centre('z')), _unlit);
    expect(alpha(centre('bb')), _lit);
    expect(alpha(centre('cc')), _unlit);
    final dd = centre('cc') + const Offset(60, 0);
    expect(alpha(dd), _unlit);

    position.value = _ms(400);
    await tester.pump();
    at = await _pixels(tester);
    expect(alpha(dd), _lit);
  });

  testWidgets('times inside a cluster share it by character', (tester) async {
    const ruby = [KRubySpan(start: 0, end: 4, text: 'x')];
    await tester.pumpWidget(
      _host(
        _sweep(
          const KRubyText('aaaa', spans: ruby, style: _style),
          [_span(0, 2, 0, 100), _span(2, 4, 100, 200)],
          ValueNotifier(_ms(100)),
          ruby: ruby,
        ),
      ),
    );
    final box = tester.getRect(find.text('aaaa'));
    final at = await _pixels(tester);
    expect(at(box.left.floor() + 10, box.center.dy.floor()), _lit);
    expect(at(box.left.floor() + 70, box.center.dy.floor()), _unlit);
  });

  testWidgets('follows a new alignment that needs no layout', (tester) async {
    final sweep = _sweep(const Text('aa', style: _style), [
      _span(0, 2, 0, 1000),
    ], ValueNotifier(_ms(500)));
    Widget aligned(TextAlign align) =>
        _host(DefaultTextStyle(style: _style, textAlign: align, child: sweep));

    await tester.pumpWidget(aligned(TextAlign.left));
    var at = await _pixels(tester);
    expect(at(5, 10), _lit);
    expect(at(35, 10), _unlit);
    await tester.pumpWidget(aligned(TextAlign.right));
    at = await _pixels(tester);
    expect(at(165, 10), _lit);
    expect(at(195, 10), _unlit);
  });

  testWidgets('follows the rows of a new width', (tester) async {
    final sweep = _sweep(
      const Text(_twoRows, style: _style),
      _twoWords,
      ValueNotifier(_ms(1000)),
    );
    await tester.pumpWidget(_host(sweep));
    expect((await _pixels(tester))(110, 10), _unlit);
    await tester.pumpWidget(_host(sweep, width: 100));
    final at = await _pixels(tester);
    expect(at(70, 10), _lit);
    expect(at(10, 30), _unlit);
  });

  for (final direction in TextDirection.values) {
    testWidgets('a long row that fades out is swept end to end, '
        '${direction.name}', (tester) async {
      final position = ValueNotifier(Duration.zero);
      await tester.pumpWidget(
        _host(
          _sweep(
            Text(
              'aaaa bbbb cccc',
              style: _style,
              softWrap: false,
              overflow: TextOverflow.fade,
              textDirection: direction,
            ),
            [
              _span(0, 4, 0, 1000),
              _span(5, 9, 1000, 2000),
              _span(10, 14, 2000, 3000),
            ],
            position,
          ),
          width: 100,
        ),
      );
      for (var ms = 0; ms <= 3000; ms += 250) {
        position.value = _ms(ms);
        await tester.pump();
        expect(tester.takeException(), isNull, reason: 'at $ms ms');
      }
    });
  }

  testWidgets('new spans replace the boxes of the old ones', (tester) async {
    final position = ValueNotifier(_ms(500));
    Widget built(List<KSweepSpan> spans) =>
        _host(_sweep(const Text('aaaa', style: _style), spans, position));

    await tester.pumpWidget(built([_span(0, 4, 1000, 2000)]));
    expect((await _pixels(tester))(10, 10), _unlit);
    await tester.pumpWidget(
      built([_span(0, 2, 0, 100), _span(2, 4, 1000, 2000)]),
    );
    final at = await _pixels(tester);
    expect(at(10, 10), _lit);
    expect(at(70, 10), _unlit);
  });

  testWidgets('a new position repaints without layout', (tester) async {
    final position = ValueNotifier(_ms(100));
    await tester.pumpWidget(
      _host(_sweep(const Text(_twoRows, style: _style), _twoWords, position)),
    );
    final render = tester.renderObject(find.byType(KTextSweep));
    expect(render.debugNeedsPaint, isFalse);

    position.value = _ms(200);
    expect(render.debugNeedsPaint, isTrue);
    expect(render.debugNeedsLayout, isFalse);
  });

  testWidgets('asks for a frame only when the edge moves', (tester) async {
    final position = ValueNotifier(Duration.zero);
    // 80 px and a 10 px edge a word, so a millisecond is under a tenth of one.
    await tester.pumpWidget(
      _host(
        _sweep(const Text(_twoRows, style: _style), [
          _span(0, 4, 1000, 2000),
          _span(5, 9, 3000, 4000),
        ], position),
      ),
    );
    final render = tester.renderObject(find.byType(KTextSweep));

    /// Whether moving to [ms] asks for a frame.
    Future<bool> asks(int ms) async {
      position.value = _ms(ms);
      final asked = render.debugNeedsPaint;
      await tester.pump();
      return asked;
    }

    // Before the first word.
    for (var ms = 0; ms <= 1000; ms += 33) {
      expect(await asks(ms), isFalse, reason: '$ms ms');
    }
    expect(await asks(1500), isTrue);
    // Under a pixel, then a pixel since the last frame.
    expect(await asks(1505), isFalse);
    expect(await asks(1520), isTrue);
    // The end of a word is painted, however little is left of it.
    expect(await asks(1999), isTrue);
    expect(await asks(2000), isTrue);
    // Between the two words.
    for (var ms = 2000; ms <= 3000; ms += 33) {
      expect(await asks(ms), isFalse, reason: '$ms ms');
    }
    expect(await asks(3100), isTrue);
    expect(await asks(4000), isTrue);
    // After the last word, and back into it.
    for (var ms = 4000; ms <= 5000; ms += 33) {
      expect(await asks(ms), isFalse, reason: '$ms ms');
    }
    expect(await asks(3500), isTrue);
  });

  testWidgets('dimming fades in when the position arrives', (tester) async {
    Widget built(ValueListenable<Duration>? position) => _host(
      _sweep(const Text('aaaa', style: _style), [
        _span(0, 4, 1000, 2000),
      ], position),
    );
    await tester.pumpWidget(built(null));
    expect((await _pixels(tester))(10, 10), _lit);

    await tester.pumpWidget(built(ValueNotifier(Duration.zero)));
    await tester.pump();
    await tester.pump(KMotion.lyricStep ~/ 4);
    expect((await _pixels(tester))(10, 10), inExclusiveRange(150, 230));
    await tester.pump(KMotion.lyricStep);
    expect((await _pixels(tester))(10, 10), _unlit);
  });

  testWidgets('at unsung 0 nothing shows while the position arrives', (
    tester,
  ) async {
    Widget built(ValueListenable<Duration>? position) => _host(
      _sweep(
        const Text('aaaa', style: _style),
        [_span(0, 4, 1000, 1000)],
        position,
        unsung: 0,
      ),
    );
    await tester.pumpWidget(built(null));
    expect((await _pixels(tester))(10, 10), _lit);

    await tester.pumpWidget(built(ValueNotifier(Duration.zero)));
    for (var i = 0; i < 12; i++) {
      expect((await _pixels(tester))(10, 10), 0, reason: 'frame $i');
      await tester.pump(const Duration(milliseconds: 30));
    }
  });

  testWidgets('a line starts and ends without a flash', (tester) async {
    final position = ValueNotifier(_ms(500));
    // As a lyric line does: the whole text changes colour with the sweep.
    Widget built({required bool current}) => _host(
      AnimatedDefaultTextStyle(
        duration: KMotion.lyricStep,
        curve: KMotion.lyricStepCurve,
        style: _style.copyWith(
          color: Color.fromRGBO(0, 0, 0, current ? 1 : 0.36),
        ),
        // 0.65 is the level of a lyric line.
        child: _sweep(
          const Text('aaaa'),
          [_span(0, 4, 0, 1000)],
          current ? position : null,
          unsung: 0.65,
        ),
      ),
    );
    await tester.pumpWidget(built(current: false));
    await tester.pumpWidget(built(current: true));
    for (var i = 0; i < 12; i++) {
      final at = await _pixels(tester);
      expect(at(70, 10), lessThanOrEqualTo(168), reason: 'frame $i');
      await tester.pump(const Duration(milliseconds: 30));
    }
    var at = await _pixels(tester);
    var sung = at(10, 10);
    var unsung = at(70, 10);
    expect(unsung, closeTo(166, 3));

    // The clock has moved on to the next line by the time this one lets go.
    position.value = _ms(5000);
    await tester.pumpWidget(built(current: false));
    for (var i = 0; i < 12; i++) {
      at = await _pixels(tester);
      expect(at(10, 10), lessThanOrEqualTo(sung + 1), reason: 'frame $i');
      expect(at(70, 10), lessThanOrEqualTo(unsung + 1), reason: 'frame $i');
      sung = at(10, 10);
      unsung = at(70, 10);
      await tester.pump(const Duration(milliseconds: 30));
    }
    expect(sung, closeTo(92, 3));
    expect(unsung, closeTo(92, 3));
  });

  testWidgets('without spans the text is left as it is', (tester) async {
    await tester.pumpWidget(
      _host(
        _sweep(
          const Text('aaaa', style: _style),
          const [],
          ValueNotifier(Duration.zero),
        ),
      ),
    );
    expect((await _pixels(tester))(10, 10), _lit);
  });

  testWidgets('a span that ends as it starts lights at once', (tester) async {
    await tester.pumpWidget(
      _host(
        _sweep(const Text(_twoRows, style: _style), [
          _span(0, 4, 500, 500),
          _span(5, 9, 1000, 2000),
        ], ValueNotifier(_ms(500))),
      ),
    );
    final at = await _pixels(tester);
    expect(at(10, 10), _lit);
    expect(at(70, 10), _lit);
    expect(at(110, 10), _unlit);
  });

  testWidgets('a child with no paragraph is drawn as it is', (tester) async {
    await tester.pumpWidget(
      _host(
        _sweep(
          const ColoredBox(
            color: Color(0xFF000000),
            child: SizedBox(height: 20),
          ),
          [_span(0, 1, 0, 1000)],
          ValueNotifier(Duration.zero),
        ),
      ),
    );
    expect((await _pixels(tester))(10, 10), _lit);
  });

  testWidgets('reads the same to a screen reader', (tester) async {
    final handle = tester.ensureSemantics();
    const ruby = [KRubySpan(start: 0, end: 2, text: 'x')];
    for (final child in const [
      Text(_twoRows, style: _style),
      KRubyText(_twoRows, spans: ruby, style: _style),
    ]) {
      await tester.pumpWidget(_host(child));
      final bare = tester.getSemantics(find.byKey(_boundary)).toStringDeep();
      await tester.pumpWidget(
        _host(_sweep(child, _twoWords, ValueNotifier(_ms(500)), ruby: ruby)),
      );
      final wrapped = tester.getSemantics(find.byKey(_boundary)).toStringDeep();
      String labels(String tree) =>
          RegExp(r'label: .*').allMatches(tree).map((m) => m[0]).join('|');
      expect(labels(bare), contains('aaaa'));
      expect(labels(wrapped), labels(bare));
    }
    handle.dispose();
  });

  testWidgets('the bar behind the text is as wide as each row, never dimmed, '
      'and there with and without spans and a position', (tester) async {
    final position = ValueNotifier(_ms(0));
    for (final (spans, at, text) in [
      (const <KSweepSpan>[], null, 'aaaa\nbb'),
      // Nothing sung yet, and long past the last span.
      ([_span(0, 4, 100, 1000)], position, 'aaaa\nbb'),
      ([_span(0, 4, 0, 0)], position, 'aaaa\nbb'),
      // A row that wraps by itself ends in a space.
      (const <KSweepSpan>[], null, 'aaaa bb'),
    ]) {
      await tester.pumpWidget(
        _host(
          KTextSweep(
            spans: spans,
            position: at,
            unsung: 0.5,
            behind: const Color(0xFFFF0000),
            // Its letters paint nothing: only the bar is read.
            child: Text(
              text,
              style: _style.copyWith(color: const Color(0x00000000)),
            ),
          ),
          width: 100,
        ),
      );
      final pixels = await _pixels(tester);
      expect(pixels(2, 10), _lit, reason: '$spans');
      expect(pixels(78, 10), _lit, reason: '$spans');
      expect(pixels(90, 10), 0, reason: '$spans');
      expect(pixels(38, 30), _lit, reason: '$spans');
      expect(pixels(60, 30), 0, reason: '$spans');
    }
  });

  group('the word being sung', () {
    const red = Color(0xFFFF0000);
    const blue = Color(0xFF0000FF);
    const green = Color(0xFF00FF00);
    const clear = Color(0x00000000);

    /// The words of [_twoRows] on one row, 80 wide each, 20 between them.
    Widget marked(
      ValueListenable<Duration> position,
      KSweepMark mark, {
      Widget child = const Text(_twoRows, style: _style),
      List<KSweepSpan>? spans,
      double unsung = 0.5,
      Color? behind,
    }) => _host(
      KTextSweep(
        spans: spans ?? _twoWords,
        position: position,
        unsung: unsung,
        behind: behind,
        mark: mark,
        child: child,
      ),
      width: 200,
    );

    Widget unseen([String text = _twoRows]) =>
        Text(text, style: _style.copyWith(color: clear));

    testWidgets('takes the colour of the mark, its neighbour as it was', (
      tester,
    ) async {
      final position = ValueNotifier(_ms(500));
      await tester.pumpWidget(
        marked(position, KSweepMark(words: _twoWords, ink: red, unsung: 0.5)),
      );
      var at = await _colours(tester);
      expect(at(10, 10), red);
      expect(at(110, 10).r, 0);
      expect(at(110, 10).a, closeTo(0.5, 0.01));

      // The very frame the next word starts in.
      position.value = _ms(1000);
      await tester.pump();
      at = await _colours(tester);
      expect(at(110, 10).r, 1);
      expect(at(10, 10), const Color(0xFF000000));

      // The last word lets go at its end.
      position.value = _ms(2000);
      await tester.pump();
      at = await _colours(tester);
      expect(at(110, 10), const Color(0xFF000000));
    });

    testWidgets('a pill lies behind it whole, its unsung part at the opacity '
        'of the mark', (tester) async {
      final mark = KSweepMark(words: _twoWords, fill: blue, unsung: 0.9);
      await tester.pumpWidget(
        marked(ValueNotifier(_ms(0)), mark, child: unseen()),
      );
      var at = await _colours(tester);
      // A tenth of an em past the word, not dimmed with what is unsung.
      expect(at(81, 10), blue);
      expect(at(84, 10).a, 0);
      expect(at(110, 10).a, 0);

      await tester.pumpWidget(marked(ValueNotifier(_ms(0)), mark));
      at = await _colours(tester);
      // Black at 90 % over the pill, not at the 50 % of the line.
      expect(at(70, 10).b, closeTo(0.1, 0.02));
    });

    testWidgets('a bar under it has no pill, and a mark of a colour alone '
        'draws nothing behind', (tester) async {
      await tester.pumpWidget(
        marked(
          ValueNotifier(_ms(500)),
          KSweepMark(
            words: _twoWords,
            fill: blue,
            underline: true,
            unsung: 0.5,
          ),
          child: unseen(),
        ),
      );
      var at = await _colours(tester);
      // The baseline of the test font is at 15, the bar a fifth of an em down.
      expect(at(40, 19), blue);
      expect(at(40, 10).a, 0);
      expect(at(81, 19).a, 0);

      await tester.pumpWidget(
        marked(
          ValueNotifier(_ms(500)),
          KSweepMark(words: _twoWords, ink: red, unsung: 0.5),
          child: unseen(),
        ),
      );
      at = await _colours(tester);
      expect(at(40, 19).a, 0);
    });

    testWidgets('spans of no length repaint only as the word changes', (
      tester,
    ) async {
      final position = ValueNotifier(_ms(100));
      await tester.pumpWidget(
        marked(
          position,
          KSweepMark(words: _twoWords, ink: red, unsung: 0.5),
          spans: [_span(0, 4, 0, 0), _span(5, 9, 1000, 1000)],
        ),
      );
      final sweep = tester.renderObject(find.byType(KTextSweep));
      position.value = _ms(700);
      expect(sweep.debugNeedsPaint, isFalse);
      position.value = _ms(1000);
      expect(sweep.debugNeedsPaint, isTrue);

      // Nothing is swept any further: the word alone asks for the frame.
      final whole = ValueNotifier(_ms(100));
      await tester.pumpWidget(
        marked(
          whole,
          KSweepMark(words: _twoWords, ink: red, unsung: 0.5),
          spans: [_span(0, 9, 0, 0)],
        ),
      );
      whole.value = _ms(1000);
      expect(
        tester.renderObject(find.byType(KTextSweep)).debugNeedsPaint,
        isTrue,
      );
    });

    testWidgets('a picture in it keeps its colour, readings above it take '
        'the word\'s', (tester) async {
      // A pictograph the test font draws as a letter.
      await tester.pumpWidget(
        marked(
          ValueNotifier(_ms(500)),
          KSweepMark(words: [_span(0, 3, 0, 1000)], ink: red, unsung: 1),
          child: const Text('a©b', style: _style),
          spans: [_span(0, 3, 0, 1000)],
          unsung: 1,
        ),
      );
      var at = await _colours(tester);
      expect(at(10, 10), red);
      expect(at(30, 10), const Color(0xFF000000));
      expect(at(50, 10), red);

      const ruby = [KRubySpan(start: 0, end: 2, text: 'x')];
      final word = [_span(0, 2, 0, 1000)];
      await tester.pumpWidget(
        _host(
          KTextSweep(
            spans: word,
            position: ValueNotifier(_ms(500)),
            unsung: 1,
            ruby: ruby,
            mark: KSweepMark(words: word, ink: red, unsung: 1),
            child: const KRubyText('aa', spans: ruby, style: _style),
          ),
        ),
      );
      at = await _colours(tester);
      // The reading, half as large, centred over the two letters.
      expect(at(20, 5), red);
    });

    testWidgets('the bar behind the line is not tinted with it', (
      tester,
    ) async {
      await tester.pumpWidget(
        marked(
          ValueNotifier(_ms(500)),
          KSweepMark(words: _twoWords, ink: red, unsung: 0.5),
          child: unseen(),
          behind: green,
        ),
      );
      final at = await _colours(tester);
      expect(at(40, 10), green);
    });

    testWidgets('a pill goes by the size of the words, set inside the root of '
        'the text', (tester) async {
      await tester.pumpWidget(
        marked(
          ValueNotifier(_ms(500)),
          KSweepMark(words: _twoWords, fill: blue, unsung: 0.9),
          child: Padding(
            padding: const EdgeInsets.only(top: 20),
            child: Text.rich(
              TextSpan(
                style: _style.copyWith(fontSize: 40, color: clear),
                text: _twoRows,
              ),
            ),
          ),
        ),
      );
      final at = await _colours(tester);
      // The baseline is 50 down: 0.8 em above it is inside the pill.
      expect(at(20, 18), blue);
    });

    testWidgets('a pill reaches as little past a cluster with a reading as '
        'past a Chinese letter', (tester) async {
      const ruby = [KRubySpan(start: 0, end: 1, text: 'x')];
      final word = [_span(0, 1, 0, 1000)];
      await tester.pumpWidget(
        _host(
          KTextSweep(
            spans: word,
            position: ValueNotifier(_ms(500)),
            unsung: 1,
            ruby: ruby,
            mark: KSweepMark(words: word, fill: blue, unsung: 1),
            child: KRubyText(
              '下 a',
              spans: ruby,
              style: _style.copyWith(color: clear),
              rubyColor: clear,
            ),
          ),
        ),
      );
      final at = await _colours(tester);
      final bottom = tester.getSize(find.byType(KTextSweep)).height.toInt();
      expect(at(19, bottom - 5), blue);
      // 0.04 em past the letter, not 0.11.
      expect(at(21, bottom - 5).a, 0);
    });

    testWidgets('the colour of the word fills the height of its row, past the '
        'box of its letters', (tester) async {
      await tester.pumpWidget(
        marked(
          ValueNotifier(_ms(500)),
          KSweepMark(words: _twoWords, ink: red, unsung: 0.5),
          child: Padding(
            padding: const EdgeInsets.only(top: 20),
            child: Text(_twoRows, style: _style.copyWith(height: 0.5)),
          ),
        ),
      );
      final at = await _colours(tester);
      // The letters are drawn taller than the row they are given.
      expect(at(10, 17), red);
    });

    testWidgets('a swept bar behind typed words reaches only as far as they '
        'are typed, and leaves the tail bare', (tester) async {
      final position = ValueNotifier(_ms(150));
      final letters = [
        for (var i = 0; i < 9; i++) _span(i, i + 1, i * 100, i * 100),
      ];
      Widget typed() => _host(
        KTextSweep(
          spans: letters,
          position: position,
          unsung: 0,
          behind: green,
          behindSwept: true,
          behindTail: 5,
          child: unseen(),
        ),
      );
      await tester.pumpWidget(typed());
      var at = await _colours(tester);
      expect(at(30, 10), green);
      expect(at(50, 10).a, 0);

      // All typed: the words after the first are the tail.
      position.value = _ms(900);
      await tester.pump();
      at = await _colours(tester);
      expect(at(70, 10), green);
      expect(at(110, 10).a, 0);
    });

    testWidgets('a swept bar behind typed words with readings leaves the '
        'readings bare', (tester) async {
      await tester.pumpWidget(
        _host(
          KTextSweep(
            spans: [_span(0, 2, 0, 0)],
            position: ValueNotifier(_ms(900)),
            unsung: 0,
            behind: green,
            behindSwept: true,
            ruby: const [KRubySpan(start: 0, end: 2, text: 'ab')],
            child: KRubyText(
              'XY',
              spans: const [KRubySpan(start: 0, end: 2, text: 'ab')],
              style: _style.copyWith(color: clear),
              rubyColor: clear,
            ),
          ),
        ),
      );
      final origin = tester.getTopLeft(find.byKey(_boundary));
      final reading = tester.getRect(find.text('ab')).shift(-origin);
      final base = tester.getRect(find.text('XY')).shift(-origin);
      final at = await _colours(tester);
      final x = base.center.dx.round();
      expect(at(x, reading.center.dy.round()).a, 0);
      expect(at(x, base.center.dy.round()), green);
    });

    testWidgets('over typed words a pill reaches only as far as they are '
        'typed', (tester) async {
      final letters = [
        for (var i = 0; i < 4; i++) _span(i, i + 1, i * 100, i * 100),
      ];
      await tester.pumpWidget(
        marked(
          ValueNotifier(_ms(150)),
          KSweepMark(words: [_span(0, 4, 0, 1000)], fill: blue, unsung: 0.9),
          child: unseen(),
          spans: letters,
          unsung: 0,
        ),
      );
      final at = await _colours(tester);
      expect(at(38, 10), blue);
      expect(at(46, 10).a, 0);
    });
  });
}

/// Reads the colour of painted pixels.
Future<Color Function(int x, int y)> _colours(WidgetTester tester) async {
  final render =
      _boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  late final int width;
  final data = await tester.runAsync(() async {
    final image = await render.toImage();
    width = image.width;
    final bytes = await image.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    );
    image.dispose();
    return bytes!;
  });
  return (x, y) {
    final at = (y * width + x) * 4;
    return Color.fromARGB(
      data!.getUint8(at + 3),
      data.getUint8(at),
      data.getUint8(at + 1),
      data.getUint8(at + 2),
    );
  };
}
