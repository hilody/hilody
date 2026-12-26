import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

const _row = 20.0;

Key _key(KRollKind kind) => ValueKey(kind);
const _rule = ValueKey('rule');

/// Every kind of text, five rows of words, three of translation and of the
/// reading, two of the original; a rule of 6 before the translation.
Widget _rows(
  double limit, {
  ValueNotifier<int>? sung,
  Map<KRollKind, int> most = const {},
  ValueChanged<bool>? onRolls,
  bool still = false,
}) {
  Widget text(KRollKind kind, int rows) => KRollText(
    kind: kind,
    row: _row,
    most: most[kind],
    sung: (_) => sung?.value ?? 0,
    child: SizedBox(key: _key(kind), height: rows * _row),
  );
  return MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: still),
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 100,
          child: KRollRows(
            limit: limit,
            moves: sung,
            onRolls: onRolls,
            children: [
              text(KRollKind.original, 2),
              text(KRollKind.reading, 3),
              text(KRollKind.words, 5),
              const SizedBox(key: _rule, height: 6),
              text(KRollKind.translation, 3),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The rows each kind shows: from the top of the next one, in child order.
Map<KRollKind, int> _shown(WidgetTester tester) {
  final box = tester.renderObject<RenderBox>(find.byType(KRollRows));
  final seen = <RenderObject>[];
  box.visitChildrenForSemantics(seen.add);
  bool drawn(Key key) =>
      seen.contains(tester.renderObject(find.byKey(key, skipOffstage: false)));
  final order = [
    KRollKind.original,
    KRollKind.reading,
    KRollKind.words,
    KRollKind.translation,
  ].where((k) => drawn(_key(k))).toList();
  double top(Key key) => tester.getTopLeft(find.byKey(key)).dy;
  return {
    for (var i = 0; i < order.length; i++)
      order[i]:
          ((i + 1 == order.length
                      ? box.size.height
                      : top(_key(order[i + 1])) -
                            (order[i + 1] == KRollKind.translation ? 6 : 0)) -
                  top(_key(order[i]))) ~/
              _row,
  };
}

void main() {
  testWidgets('rows are handed out in turn, whole ones, the rule with the '
      'translation', (tester) async {
    const o = KRollKind.original;
    const r = KRollKind.reading;
    const w = KRollKind.words;
    const t = KRollKind.translation;
    for (final (limit, shown) in <(double, Map<KRollKind, int>)>[
      (19, {}),
      (20, {w: 1}),
      // The translation costs its rule too.
      (45, {w: 2}),
      (46, {w: 1, t: 1}),
      (66, {w: 2, t: 1}),
      (86, {r: 1, w: 2, t: 1}),
      (106, {o: 1, r: 1, w: 2, t: 1}),
      (126, {o: 1, r: 1, w: 2, t: 2}),
      (186, {o: 1, r: 1, w: 5, t: 2}),
      (206, {o: 1, r: 1, w: 5, t: 3}),
      // The original stays at the one row it was given.
      (500, {o: 1, r: 3, w: 5, t: 3}),
    ]) {
      await tester.pumpWidget(_rows(limit));
      // Offsets are those of the start: nothing is sung past the first row.
      expect(_shown(tester), shown, reason: '$limit');
      final height = tester.getSize(find.byType(KRollRows)).height;
      final rule = shown.containsKey(t) ? 6 : 0;
      expect((height - rule) % _row, 0, reason: '$limit');
      expect(height, lessThanOrEqualTo(limit));
    }
  });

  testWidgets('a kind takes no more rows than it may', (tester) async {
    await tester.pumpWidget(
      _rows(500, most: {KRollKind.words: 2, KRollKind.original: 1}),
    );
    expect(_shown(tester)[KRollKind.words], 2);
    expect(_shown(tester)[KRollKind.original], 1);
  });

  testWidgets('the sung row stays in sight, a whole row at a time, without a '
      'new layout', (tester) async {
    final sung = ValueNotifier(0);
    var rolls = <bool>[];
    // Words: three rows of five in sight.
    await tester.pumpWidget(
      _rows(
        60,
        sung: sung,
        onRolls: rolls.add,
        most: {
          KRollKind.translation: 0,
          KRollKind.reading: 0,
          KRollKind.original: 0,
        },
      ),
    );
    expect(rolls, [true]);
    final words = find.byKey(_key(KRollKind.words));
    final window = tester.getTopLeft(find.byType(KRollRows)).dy;
    double offset() => window - tester.getTopLeft(words).dy;
    final box = tester.renderObject(find.byType(KRollRows));
    expect(offset(), 0);
    for (final (row, at) in [(0, 0), (1, 0), (2, 1), (3, 2), (4, 2), (1, 0)]) {
      sung.value = row;
      expect(box.debugNeedsLayout, isFalse);
      await tester.pumpAndSettle();
      expect(offset(), at * _row, reason: 'row $row');
    }
  });

  testWidgets('a new row glides there, and jumps with animations off', (
    tester,
  ) async {
    for (final still in [false, true]) {
      final sung = ValueNotifier(0);
      await tester.pumpWidget(Container());
      await tester.pumpWidget(_rows(20, sung: sung, still: still));
      final words = find.byKey(_key(KRollKind.words));
      final start = tester.getTopLeft(words).dy;
      sung.value = 3;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      final gone = start - tester.getTopLeft(words).dy;
      expect(
        tester.renderObject(find.byType(KRollRows)).debugNeedsLayout,
        isFalse,
      );
      if (still) {
        expect(gone, 3 * _row);
      } else {
        expect(gone, greaterThan(0));
        expect(gone, lessThan(3 * _row));
      }
      await tester.pumpAndSettle();
      expect(start - tester.getTopLeft(words).dy, 3 * _row);
    }
  });

  testWidgets('its width is that of its widest text, for a bubble', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: IntrinsicWidth(
            child: KRollRows(
              limit: 100,
              children: [
                KRollText(
                  kind: KRollKind.words,
                  row: _row,
                  sung: (_) => 0,
                  child: const SizedBox(width: 40, height: _row),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(tester.getSize(find.byType(KRollRows)).width, 40);
  });
}
