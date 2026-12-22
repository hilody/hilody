import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

/// A fixed box standing in for a button, found by key.
Widget _box(String key, double w, double h) =>
    SizedBox(key: Key(key), width: w, height: h);

/// Page controls: Previous 32 + 8 padding, Play 72, Next 32 + 8 padding,
/// gap 12; Shuffle / Repeat 24 + 8 padding.
Widget _row({double width = 412}) => host(
  Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: width,
      child: KTransportRow(
        start: _box('start', 40, 40),
        cluster: [
          _box('prev', 48, 48),
          _box('play', 72, 72),
          _box('next', 48, 48),
        ],
        end: _box('end', 40, 40),
      ),
    ),
  ),
);

Rect _rect(WidgetTester tester, String key) =>
    tester.getRect(find.byKey(Key(key)));

void main() {
  testWidgets('the cluster is centred and the sides sit between the edge and '
      'the outer glyph', (tester) async {
    await tester.pumpWidget(_row());
    final row = tester.getRect(find.byType(KTransportRow));
    final prev = _rect(tester, 'prev');
    final next = _rect(tester, 'next');
    expect(row.height, 72);
    expect(
      (prev.left + next.right) / 2,
      closeTo(row.center.dx, 0.01),
      reason: 'cluster centred in the row',
    );
    // 412 wide, cluster 48 + 12 + 72 + 12 + 48 = 192: the glyph of Previous
    // starts 8 in, at 110 + 8 = 118.
    final glyphLeft = prev.left + KSpace.x2;
    expect(
      _rect(tester, 'start').center.dx,
      closeTo((row.left + glyphLeft) / 2, 0.01),
    );
    final glyphRight = next.right - KSpace.x2;
    expect(
      _rect(tester, 'end').center.dx,
      closeTo((glyphRight + row.right) / 2, 0.01),
    );
    expect(prev.right + 12, closeTo(_rect(tester, 'play').left, 0.01));
  });

  testWidgets('tap areas of the sides stay clear of the cluster at 360', (
    tester,
  ) async {
    await tester.pumpWidget(_row(width: 312));
    expect(
      _rect(tester, 'start').right,
      lessThanOrEqualTo(_rect(tester, 'prev').left),
    );
    expect(
      _rect(tester, 'end').left,
      greaterThanOrEqualTo(_rect(tester, 'next').right),
    );
    expect(_rect(tester, 'start').left, greaterThanOrEqualTo(0));
  });

  testWidgets('the whole row scales down when too narrow', (tester) async {
    await tester.pumpWidget(_row(width: 160));
    final row = tester.getRect(find.byType(KTransportRow));
    expect(row.width, 160);
    expect(row.height, lessThan(72));
    for (final key in ['start', 'prev', 'play', 'next', 'end']) {
      final r = _rect(tester, key);
      expect(r.left, greaterThanOrEqualTo(row.left - 0.01), reason: key);
      expect(r.right, lessThanOrEqualTo(row.right + 0.01), reason: key);
    }
    expect(
      _rect(tester, 'start').right,
      lessThanOrEqualTo(_rect(tester, 'prev').left + 0.01),
      reason: 'tap areas of start and the cluster never overlap',
    );
    expect(
      _rect(tester, 'end').left,
      greaterThanOrEqualTo(_rect(tester, 'next').right - 0.01),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a tap on a scaled part still reaches it', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      host(
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 160,
            child: KTransportRow(
              start: _box('start', 40, 40),
              cluster: [
                _box('prev', 48, 48),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => taps++,
                  child: _box('play', 72, 72),
                ),
                _box('next', 48, 48),
              ],
              end: _box('end', 40, 40),
            ),
          ),
        ),
      ),
    );
    await tester.tapAt(_rect(tester, 'play').center);
    expect(taps, 1);
  });

  testWidgets('no width at all paints nothing and keeps finite places', (
    tester,
  ) async {
    await tester.pumpWidget(_row(width: 0));
    expect(tester.takeException(), isNull);
    for (final key in ['start', 'prev', 'play', 'next', 'end']) {
      expect(_rect(tester, key).isFinite, isTrue, reason: key);
    }
    expect(find.byType(KTransportRow), paintsNothing);
  });
}
