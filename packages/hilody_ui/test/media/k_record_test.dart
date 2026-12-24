import 'dart:math' as math;
import 'dart:ui' show Image;

import 'package:flutter/rendering.dart' show ColorFilterLayer;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart' hide Image;

import '../support/host.dart';

class _Probe extends CustomPainter {
  _Probe(this.paints);
  final List<int> paints;

  @override
  void paint(Canvas canvas, Size size) => paints.add(1);

  @override
  bool shouldRepaint(_Probe old) => false;
}

Widget _page({
  bool turning = true,
  bool ticking = true,
  bool reduceMotion = false,
  List<int>? paints,
}) => host(
  reduceMotion: reduceMotion,
  TickerMode(
    enabled: ticking,
    child: KRecordTurner(
      turning: turning,
      child: Row(
        children: [
          for (var i = 0; i < 2; i++)
            SizedBox.square(
              dimension: 200,
              child: KRecord(
                labelShare: 0.5,
                holeShare: 0.05,
                label: CustomPaint(
                  key: ValueKey('label$i'),
                  painter: _Probe(paints ?? []),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
        ],
      ),
    ),
  ),
);

/// The angle the label [i] is drawn at.
double _angle(WidgetTester tester, [int i = 0]) {
  final turn = find.ancestor(
    of: find.byKey(ValueKey('label$i')),
    matching: find.byType(Transform),
  );
  final matrix = tester.widget<Transform>(turn.first).transform;
  return math.atan2(matrix.entry(1, 0), matrix.entry(0, 0));
}

/// The filters the labels are drawn through.
List<ColorFilter?> _filters(WidgetTester tester) => [
  for (final layer in tester.layers.whereType<ColorFilterLayer>())
    layer.colorFilter,
];

/// Ends the ticker's first frame, then pumps [seconds] in small steps.
Future<void> _run(WidgetTester tester, double seconds) async {
  await tester.pump();
  for (var i = 0; i < seconds * 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  testWidgets('the labels turn 26 degrees a second, together', (tester) async {
    await tester.pumpWidget(_page());
    await _run(tester, 2);
    expect(_angle(tester), closeTo(52 * math.pi / 180, 0.01));
    expect(_angle(tester, 1), _angle(tester));
  });

  testWidgets('the disc is drawn once for two records over many frames, and '
      'let go with them', (tester) async {
    final before = debugRecordDrawings;
    await tester.pumpWidget(_page());
    await _run(tester, 1);
    await tester.pumpWidget(_page(turning: false));
    await tester.pumpAndSettle();
    expect(debugRecordDrawings, before + 1);
    expect(debugRecordFaces, 1);
    await tester.pumpWidget(const SizedBox());
    expect(debugRecordFaces, 0);
  });

  testWidgets('another pixel ratio draws the disc again, at its pixels', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_page());
    final before = debugRecordDrawings;
    void shows(int pixels) => expect(
      find
          .descendant(
            of: find.byType(KRecord).first,
            matching: find.byType(CustomPaint),
          )
          .first,
      paints..something(
        (name, args) =>
            name == #drawImageRect && (args[0] as Image).width == pixels,
      ),
    );
    // 200 wide and the shadow's 46 on each side.
    shows(584);
    tester.view.devicePixelRatio = 2.75;
    await tester.pumpWidget(_page());
    shows(803);
    expect(debugRecordDrawings, before + 1);
    expect(debugRecordFaces, 1);
  });

  testWidgets('a frame of turning paints no picture again', (tester) async {
    final paints = <int>[];
    await tester.pumpWidget(_page(paints: paints));
    expect(paints, hasLength(2));
    await _run(tester, 1);
    expect(paints, hasLength(2));
    expect(_angle(tester), isNot(0));
  });

  testWidgets('paused: still where it stopped, paler, and no frames', (
    tester,
  ) async {
    await tester.pumpWidget(_page());
    await _run(tester, 1);
    final at = _angle(tester);
    // No filter layer to pay for while it turns.
    expect(_filters(tester), isEmpty);
    await tester.pumpWidget(_page(turning: false));
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(_angle(tester), at);
    expect(_filters(tester), hasLength(2));
    // Playing again goes on from there.
    await tester.pumpWidget(_page());
    await _run(tester, 1);
    expect(_filters(tester), isEmpty);
    expect(_angle(tester), closeTo(at + 26 * math.pi / 180, 0.01));
  });

  testWidgets('no ticker with reduced motion, in full colour', (tester) async {
    await tester.pumpWidget(_page(reduceMotion: true));
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(_filters(tester), isEmpty);
  });

  testWidgets('no ticker where TickerMode is off; time off moves nothing', (
    tester,
  ) async {
    await tester.pumpWidget(_page());
    await _run(tester, 1);
    final at = _angle(tester);
    await tester.pumpWidget(_page(ticking: false));
    await tester.pumpAndSettle();
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pump(const Duration(seconds: 5));
    expect(_angle(tester), at);
    await tester.pumpWidget(_page());
    await tester.pump();
    expect(_angle(tester), closeTo(at, 0.05));
  });

  testWidgets('the disc cover: the record behind, the album in front', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        const KRecordTurner(
          turning: false,
          child: Align(
            alignment: Alignment.topLeft,
            child: KDiscCover(
              side: 300,
              label: SizedBox(key: ValueKey('label')),
              album: SizedBox(key: ValueKey('album')),
            ),
          ),
        ),
      ),
    );
    Rect rect(Finder f) => tester.getRect(f);
    void at(Finder f, Rect want) =>
        expect(rect(f), rectMoreOrLessEquals(want, epsilon: 1e-6));
    at(find.byType(KRecord), const Rect.fromLTWH(6, 27, 246, 246));
    at(
      find.byKey(const ValueKey('album')),
      const Rect.fromLTWH(103.5, 54, 192, 192),
    );
    // 40 % of the record.
    expect(
      rect(find.byKey(const ValueKey('label'))).width,
      closeTo(98.4, 1e-6),
    );
  });

  testWidgets('the slab is drawn where the geometry puts it', (tester) async {
    final g = TurntableGeometry(width: 360, unit: 360, topInset: 24);
    await tester.pumpWidget(host(KTurntableSlab(geometry: g)));
    expect(
      find.descendant(
        of: find.byType(KTurntableSlab),
        matching: find.byType(CustomPaint),
      ),
      paints
        ..rrect()
        ..rrect(
          rrect: RRect.fromRectAndRadius(g.slab, const Radius.circular(36)),
        ),
    );
  });
}
