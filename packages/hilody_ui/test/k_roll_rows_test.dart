import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/nunito.dart';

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

  group('pixels', () {
    setUpAll(() async {
      await loadBundledNunito();
      for (final (family, files) in [
        ('Inter', ['Inter-Bold']),
        ('HilodyMono', ['JetBrainsMono-Regular', 'JetBrainsMono-Bold']),
        ('HilodyTerm', ['VT323-Regular']),
        ('HilodyXanh', ['XanhMono-Regular']),
        ('HilodySlab', ['HilodySlabMono-Regular', 'HilodySlabMono-Bold']),
        ('HilodyRound', ['MPLUS1Code-Regular', 'MPLUS1Code-Bold']),
        ('HilodyAlegreya', ['Alegreya-Regular', 'Alegreya-SemiBold']),
        ('HilodyItim', ['Itim-Regular']),
      ]) {
        final loader = FontLoader(family);
        for (final file in files) {
          final bytes = File('../../assets/fonts/$file.ttf').readAsBytesSync();
          loader.addFont(Future.value(ByteData.sublistView(bytes)));
        }
        await loader.load();
      }
    });

    const above = 40;
    const width = 360;
    // Accents over, a tail and a dot under.
    const word = 'ẤẴỖgypjụị';
    const oneWeight = {'HilodyTerm', 'HilodyXanh', 'HilodyItim'};

    /// [count] rows of [word] at [size] in rows of [row], [limit] of them in
    /// sight with row [sung] sung, as alpha values with [above] rows of pixels
    /// over the window.
    Future<List<int>> draw(
      WidgetTester tester,
      String family,
      double size,
      double row, {
      required int count,
      int sung = 0,
    }) async {
      final key = GlobalKey();
      final style = TextStyle(
        fontFamily: family,
        fontWeight: oneWeight.contains(family)
            ? FontWeight.w400
            : FontWeight.w700,
        fontSize: size,
        height: 1,
        color: const Color(0xFF000000),
        decoration: TextDecoration.none,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(
              key: key,
              child: SizedBox(
                width: width.toDouble(),
                height: above + row + above,
                child: Padding(
                  padding: const EdgeInsets.only(top: above + 0.0),
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: KRollRows(
                      limit: row,
                      children: [
                        KRollText(
                          kind: KRollKind.words,
                          row: row,
                          size: size,
                          family: family,
                          sung: (_) => sung,
                          child: Text(
                            List.filled(count, word).join('\n'),
                            style: style,
                            strutStyle: kRollStrut(
                              style,
                              row,
                              TextScaler.noScaling,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final bytes = await tester.runAsync(() async {
        final ui.Image image = await boundary.toImage();
        final data = await image.toByteData();
        image.dispose();
        return data!;
      });
      return [
        for (var i = 3; i < bytes!.lengthInBytes; i += 4) bytes.getUint8(i),
      ];
    }

    // Last: rows of pixels the ink of the word may stand over and under its
    // row, where a face is taller than the row whatever the drop.
    for (final (family, size, row, over, under) in [
      ('Nunito', 23.0, 30.0, 0, 0),
      ('Nunito', 34.0, 39.0, 2, 2),
      ('Inter', 23.0, 30.0, 2, 0),
      ('Inter', 34.0, 39.0, 3, 4),
      // The faces of the skins at the size of the deck: whole tails and dots.
      ('HilodyMono', 23 * .88, 30.0, 0, 0),
      ('HilodyTerm', 23 * 1.28, 30.0, 7, 0),
      ('HilodyXanh', 23.0, 30.0, 1, 0),
      ('HilodySlab', 23.0, 30.0, 1, 0),
      ('HilodyRound', 23.0, 30.0, 4, 0),
      ('HilodyAlegreya', 23 * 1.1, 30.0, 3, 0),
      ('HilodyItim', 23 * 1.06, 30.0, 0, 0),
    ]) {
      testWidgets('$family $size in $row: the window holds the row in sight, '
          'accents and tails, and nothing of the others', (tester) async {
        // One row alone is not clipped: all of its ink shows.
        final alone = await draw(tester, family, size, row, count: 1);
        final inked = [
          for (var y = 0; y < alone.length ~/ width; y++)
            if (alone.sublist(y * width, (y + 1) * width).any((a) => a > 0))
              y - above,
        ];
        expect(inked.first, greaterThanOrEqualTo(-over));
        expect(inked.last, lessThan(row + under));
        final from = above * width;
        final to = (above + row.toInt()) * width;
        for (final sung in [0, 1, 2]) {
          final one = await draw(
            tester,
            family,
            size,
            row,
            count: 3,
            sung: sung,
          );
          // The tails of the row before and the accents of the row after may
          // stand in the edges of the window where a face is that tall.
          expect(
            [
              for (var i = from + under * width; i < to - over * width; i++)
                (one[i] - alone[i]).abs(),
            ],
            everyElement(lessThan(3)),
            reason: 'in the window, row $sung',
          );
          expect(
            [if (sung > 0) ...one.sublist(0, from), ...one.sublist(to)],
            everyElement(0),
            reason: 'outside the window, row $sung',
          );
          if (sung == 0) {
            expect(
              [for (var i = 0; i < from; i++) (one[i] - alone[i]).abs()],
              everyElement(lessThan(3)),
              reason: 'the accents of the first row',
            );
          }
        }
      });
    }
  });
}
