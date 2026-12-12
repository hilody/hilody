import 'dart:math' as math;

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';
import '../support/nunito.dart';

const _full = 'FLAC · 44.1 kHz · 1114 kbps';
const _noRate = 'FLAC · 44.1 kHz';
const _only = 'FLAC';
const _lines = [_full, _noRate, _only];

/// Width of [text] in the row's style (the test font is as wide as it is
/// tall, so widths are measured, never guessed).
double _textWidth(String text) {
  final style = buildKanaruTheme(brightness: Brightness.light)
      .textTheme
      .labelSmall!
      .copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

/// Row width that leaves exactly [text]'s width between the two times.
double _widthFor(String text) =>
    _textWidth('0:12') +
    _textWidth('3:45') +
    2 * KTimeRow.gap +
    _textWidth(text) +
    1;

Widget _row({
  List<String> details = _lines,
  String total = '3:45',
  double width = 700,
  double scale = 1,
}) => host(
  Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: width,
      child: KTimeRow(
        start: const Text('0:12', key: Key('start')),
        end: Text(total, key: const Key('end')),
        details: details,
      ),
    ),
  ),
  textScale: scale,
);

String? _drawn(WidgetTester tester) {
  for (final t in _lines) {
    if (find.text(t).evaluate().isNotEmpty) return t;
  }
  return null;
}

void main() {
  tappableTests();
  testWidgets('draws the longest candidate when all fits', (tester) async {
    await tester.pumpWidget(_row());
    expect(_drawn(tester), _full);
  });

  testWidgets('drops kbps, then kHz, then ellipsizes', (tester) async {
    await tester.pumpWidget(_row(width: _widthFor(_noRate)));
    expect(_drawn(tester), _noRate);
    await tester.pumpWidget(_row(width: _widthFor(_only)));
    expect(_drawn(tester), _only);
    await tester.pumpWidget(_row(width: _widthFor(_only) - 20));
    // Still the shortest, cut by the ellipsis, never overflowing.
    expect(_drawn(tester), _only);
    expect(tester.takeException(), isNull);
    final box = tester.getRect(find.text(_only));
    final end = tester.getRect(find.byKey(const Key('end')));
    expect(box.right, lessThanOrEqualTo(end.left));
  });

  testWidgets('the full format is the accessible text', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_row(width: _widthFor(_only)));
    expect(_drawn(tester), _only);
    expect(find.bySemanticsLabel(_full), findsOneWidget);
    handle.dispose();
  });

  testWidgets('height is equal with and without a format', (tester) async {
    await tester.pumpWidget(_row());
    final withFormat = tester.getSize(find.byType(KTimeRow)).height;
    await tester.pumpWidget(_row(details: const []));
    expect(tester.getSize(find.byType(KTimeRow)).height, withFormat);
    expect(withFormat, 16);
  });

  testWidgets('height is 32 at 200 % text', (tester) async {
    await tester.pumpWidget(_row(scale: 2));
    expect(tester.getSize(find.byType(KTimeRow)).height, 32);
  });

  testWidgets('both times stay whole at 320 dp, 200 % text, 1:02:33', (
    tester,
  ) async {
    await tester.pumpWidget(_row(width: 320, scale: 2, total: '1:02:33'));
    expect(tester.takeException(), isNull);
    final start = tester.getRect(find.byKey(const Key('start')));
    final end = tester.getRect(find.byKey(const Key('end')));
    expect(start.left, 0);
    expect(end.right, closeTo(320, 0.01));
    expect(start.width, greaterThanOrEqualTo(32));
    expect(end.left, greaterThanOrEqualTo(start.right + KTimeRow.gap));
  });

  testWidgets('format is centred in the space left', (tester) async {
    await tester.pumpWidget(_row(details: const [_only]));
    final start = tester.getRect(find.byKey(const Key('start')));
    final end = tester.getRect(find.byKey(const Key('end')));
    final fmt = tester.getRect(find.text(_only));
    final left = start.right + KTimeRow.gap;
    final right = end.left - KTimeRow.gap;
    expect(fmt.center.dx, closeTo((left + right) / 2, 0.01));
  });

  testWidgets('heightFor matches the drawn height', (tester) async {
    late double reserve;
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) {
            reserve = KTimeRow.heightFor(context);
            return const SizedBox();
          },
        ),
        textScale: 2,
      ),
    );
    expect(reserve, 32);
  });

  group('system bold text, with the real Nunito Bold', () {
    setUpAll(loadBundledNunito);

    Widget row({required double width, bool bold = false}) => host(
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: width,
          child: KTimeRow(
            start: const Text('0:12', key: Key('start')),
            end: const Text('3:45', key: Key('end')),
            details: const [_full, _noRate, _only],
          ),
        ),
      ),
      boldText: bold,
    );

    testWidgets('measures bold: the line that fits regular is not chosen '
        'when it would be cut in bold', (tester) async {
      // Room: what the full line needs in regular, minus a hair, plus the
      // gap bold adds is not enough. Found by drawing, not by guessing.
      await tester.pumpWidget(row(width: 2000));
      final regular = tester.getSize(find.text(_full)).width;
      await tester.pumpWidget(row(width: 2000, bold: true));
      final bold = tester.getSize(find.text(_full)).width;
      expect(bold, greaterThan(regular + 0.5));
      // Each time sits in a slot of at least its minimum width.
      double slot(String key) => math.max(
        tester.getSize(find.byKey(Key(key))).width,
        KTimeRow.minTimeWidth,
      );
      final times = slot('start') + slot('end');
      final width = times + 2 * KTimeRow.gap + (regular + bold) / 2;
      await tester.pumpWidget(row(width: width));
      expect(find.text(_full), findsOneWidget);
      await tester.pumpWidget(row(width: width, bold: true));
      expect(find.text(_full), findsNothing);
      expect(find.text(_noRate), findsOneWidget);
    });
  });
}

Widget _tappable({
  List<String> details = _lines,
  VoidCallback? onDetails,
  double tail = 8,
  double scale = 1,
}) => host(
  Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: 700,
      child: KTimeRow(
        start: const Text('0:12', key: Key('start')),
        end: const Text('3:45', key: Key('end')),
        details: details,
        onDetails: onDetails,
        detailsActionLabel: 'Open song info',
        tail: tail,
      ),
    ),
  ),
  textScale: scale,
);

void tappableTests() {
  group('tappable middle', () {
    testWidgets('tail is reserved with or without a format or a tap', (
      tester,
    ) async {
      double heightOf(Widget w) {
        return tester.getSize(find.byType(KTimeRow)).height;
      }

      await tester.pumpWidget(_tappable(onDetails: () {}));
      final tappable = heightOf(const SizedBox());
      expect(tappable, 24);
      await tester.pumpWidget(_tappable());
      expect(heightOf(const SizedBox()), tappable);
      await tester.pumpWidget(_tappable(details: const [], onDetails: () {}));
      expect(heightOf(const SizedBox()), tappable);
      await tester.pumpWidget(_tappable(scale: 2, onDetails: () {}));
      expect(heightOf(const SizedBox()), 40);
    });

    testWidgets('a tap on the middle, also in the tail, acts; times do not', (
      tester,
    ) async {
      var taps = 0;
      await tester.pumpWidget(_tappable(onDetails: () => taps++));
      final fmt = tester.getRect(find.text(_full));
      await tester.tapAt(fmt.center);
      expect(taps, 1);
      await tester.tapAt(Offset(fmt.center.dx, fmt.bottom + 6));
      expect(taps, 2);
      await tester.tap(find.byKey(const Key('start')));
      await tester.tap(find.byKey(const Key('end')));
      expect(taps, 2);
    });

    testWidgets('an empty format is not tappable', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        _tappable(details: const [], onDetails: () => taps++),
      );
      await tester.tapAt(
        tester.getTopLeft(find.byType(KTimeRow)) + const Offset(350, 8),
      );
      expect(taps, 0);
    });

    testWidgets('one button named with the format and the action', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_tappable(onDetails: () {}));
      expect(find.bySemanticsLabel('$_full Open song info'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('pressing shows 60 % opacity', (tester) async {
      await tester.pumpWidget(_tappable(onDetails: () {}));
      final gesture = await tester.startGesture(
        tester.getCenter(find.text(_full)),
      );
      await tester.pump();
      final opacity = tester.widget<Opacity>(
        find.ancestor(of: find.text(_full), matching: find.byType(Opacity)),
      );
      expect(opacity.opacity, 0.6);
      await gesture.up();
    });

    testWidgets('Enter on the focused middle acts', (tester) async {
      var taps = 0;
      await tester.pumpWidget(_tappable(onDetails: () => taps++));
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(taps, 1);
    });
  });
}
