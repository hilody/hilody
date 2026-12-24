import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

const _from = Rect.fromLTWH(10, 100, 200, 200);
const _to = Rect.fromLTWH(20, 20, 72, 72);

KFlightLayer _layer({
  Rect? from = _from,
  Rect? to = _to,
  Rect? fromVisible,
  Rect? toVisible,
  List<double>? seen,
}) => KFlightLayer(
  from: () => from,
  to: () => to,
  fromVisible: fromVisible == null ? null : () => fromVisible,
  toVisible: toVisible == null ? null : () => toVisible,
  builder: (context, rect, t) {
    seen?.add(t);
    return ColoredBox(key: const ValueKey('piece'), color: Colors.red);
  },
);

void main() {
  stripGeometryTests();

  test('rects at t = 0, 0.5 and 1', () {
    final layer = _layer();
    expect(KSharedFlight.rectAt(layer, 0), _from);
    expect(
      KSharedFlight.rectAt(layer, 0.5),
      const Rect.fromLTWH(15, 60, 136, 136),
    );
    expect(KSharedFlight.rectAt(layer, 1), _to);
  });

  test('progress outside 0..1 is clamped', () {
    final layer = _layer();
    expect(KSharedFlight.rectAt(layer, -1), _from);
    expect(KSharedFlight.rectAt(layer, 2), _to);
  });

  test('a layer without a source stays at its target and fades in', () {
    final layer = _layer(from: null);
    expect(KSharedFlight.rectAt(layer, 0.3), _to);
    expect(KSharedFlight.opacityAt(layer, 0.3), 0.3);
    expect(KSharedFlight.opacityAt(_layer(), 0.3), 1);
  });

  test('reduced motion jumps to the target and fades', () {
    final layer = _layer();
    expect(KSharedFlight.rectAt(layer, 0.3, fade: true), _to);
    expect(KSharedFlight.opacityAt(layer, 0.3, fade: true), 0.3);
  });

  testWidgets('the piece moves with the progress value', (tester) async {
    final progress = ValueNotifier<double>(0);
    addTearDown(progress.dispose);
    final seen = <double>[];
    await tester.pumpWidget(
      host(
        SizedBox.expand(
          child: KSharedFlight(
            progress: progress,
            layers: [_layer(seen: seen)],
          ),
        ),
      ),
    );
    Rect rect() => tester.getRect(find.byKey(const ValueKey('piece')));
    final origin = tester.getTopLeft(find.byType(KSharedFlight));
    expect(rect(), _from.shift(origin));
    progress.value = 0.5;
    await tester.pump();
    expect(rect().width, 136);
    progress.value = 1;
    await tester.pump();
    expect(rect(), _to.shift(origin));
    expect(seen, containsAll([0.0, 0.5, 1.0]));
  });

  testWidgets('unknown to keeps the piece at from until to appears', (
    tester,
  ) async {
    final progress = ValueNotifier<double>(0.25);
    addTearDown(progress.dispose);
    Rect? dest;
    final layer = KFlightLayer(
      from: () => _from,
      to: () => dest,
      builder: (context, rect, t) =>
          ColoredBox(key: const ValueKey('piece'), color: Colors.red),
    );
    await tester.pumpWidget(
      host(
        SizedBox.expand(
          child: KSharedFlight(progress: progress, layers: [layer]),
        ),
      ),
    );
    final origin = tester.getTopLeft(find.byType(KSharedFlight));
    expect(
      tester.getRect(find.byKey(const ValueKey('piece'))),
      _from.shift(origin),
    );
    dest = _to;
    progress.value = 0.5;
    await tester.pump();
    expect(
      tester.getRect(find.byKey(const ValueKey('piece'))),
      Rect.lerp(_from, _to, 0.5)!.shift(origin),
    );
  });

  testWidgets(
    'fade mode paints both ends at t = 0.5 with opacities 0.5 / 0.5',
    (tester) async {
      final progress = ValueNotifier<double>(0.5);
      addTearDown(progress.dispose);
      await tester.pumpWidget(
        host(
          SizedBox.expand(
            child: KSharedFlight(
              progress: progress,
              layers: [
                KFlightLayer(
                  from: () => _from,
                  to: () => _to,
                  builder: (context, rect, t) =>
                      ColoredBox(key: ValueKey('end-$t'), color: Colors.red),
                ),
              ],
            ),
          ),
          reduceMotion: true,
        ),
      );
      final origin = tester.getTopLeft(find.byType(KSharedFlight));
      expect(
        tester.getRect(find.byKey(const ValueKey('end-0.0'))),
        _from.shift(origin),
      );
      expect(
        tester.getRect(find.byKey(const ValueKey('end-1.0'))),
        _to.shift(origin),
      );
      final opacities = tester
          .widgetList<Opacity>(find.byType(Opacity))
          .map((o) => o.opacity)
          .toList();
      expect(opacities, [0.5, 0.5]);
    },
  );

  testWidgets(
    'clips to the visible part at t = 0 and shows the whole piece at t = 1',
    (tester) async {
      final progress = ValueNotifier<double>(0);
      addTearDown(progress.dispose);
      const lowerHalf = Rect.fromLTWH(10, 200, 200, 100);
      await tester.pumpWidget(
        host(
          SizedBox.expand(
            child: KSharedFlight(
              progress: progress,
              layers: [_layer(fromVisible: lowerHalf)],
            ),
          ),
        ),
      );
      final clipFinder = find.descendant(
        of: find.byType(KSharedFlight),
        matching: find.byType(ClipRect),
      );
      final clipAtZero = tester.widget<ClipRect>(clipFinder);
      final clipRect = clipAtZero.clipper!.getClip(_from.size);
      expect(clipRect, const Rect.fromLTWH(0, 100, 200, 100));

      progress.value = 1;
      await tester.pump();
      expect(clipFinder, findsNothing);
    },
  );

  testWidgets('a piece that reaches past its box stays mounted as a cut '
      'goes, and is never cut at the sides', (tester) async {
    final progress = ValueNotifier<double>(0);
    addTearDown(progress.dispose);
    await tester.pumpWidget(
      host(
        SizedBox.expand(
          child: KSharedFlight(
            progress: progress,
            layers: [
              KFlightLayer(
                from: () => _from,
                to: () => _to,
                fromVisible: () => const Rect.fromLTWH(60, 200, 100, 100),
                reaches: () => true,
                builder: (context, rect, t) =>
                    const SizedBox(key: ValueKey('piece')),
              ),
            ],
          ),
        ),
      ),
    );
    final piece = find.byKey(const ValueKey('piece'));
    Rect clip() => tester
        .widget<ClipRect>(
          find.ancestor(of: piece, matching: find.byType(ClipRect)).first,
        )
        .clipper!
        .getClip(tester.getSize(piece));
    final element = tester.element(piece);
    expect(clip().top, 100);
    expect(clip().left, lessThan(0));
    expect(clip().right, greaterThan(_from.width));
    progress.value = 1;
    await tester.pump();
    expect(clip().top, lessThan(0));
    expect(tester.element(piece), same(element));
  });

  testWidgets('each layer repaints on its own', (tester) async {
    final progress = ValueNotifier<double>(0);
    addTearDown(progress.dispose);
    await tester.pumpWidget(
      host(
        SizedBox.expand(
          child: KSharedFlight(
            progress: progress,
            layers: [_layer(), _layer()],
          ),
        ),
      ),
    );
    expect(
      find.descendant(
        of: find.byType(KSharedFlight),
        matching: find.byType(RepaintBoundary),
      ),
      findsNWidgets(2),
    );
  });
}

void stripGeometryTests() {
  group('queue strip geometry', () {
    const g = KQueueStripGeometry(width: 400, topInset: 24);

    test('is as tall as its cover plus padding and the inset', () {
      expect(g.height, 24 + 8 + 72 + 8);
    });

    test('cover is 72 at the left, play 56 and next 48 at the right', () {
      expect(g.cover, const Rect.fromLTWH(16, 32, 72, 72));
      expect(g.next.size, const Size(48, 48));
      expect(g.next.right, 400 - 16);
      expect(g.play.size, const Size(56, 56));
      expect(g.play.right, g.next.left);
      expect(g.play.center.dy, g.cover.center.dy);
      expect(g.next.center.dy, g.cover.center.dy);
    });

    test('the text sits between the cover and the play button', () {
      expect(g.text.left, g.cover.right + 12);
      expect(g.text.right, lessThan(g.play.left));
      expect(g.text.height, 72);
    });

    testWidgets('the stage reports its size and the top inset', (tester) async {
      KQueueStripGeometry? seen;
      Size? size;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 700);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        host(
          KFlightStage(
            builder: (context, strip, s) {
              seen = strip;
              size = s;
              return const SizedBox();
            },
          ),
        ),
      );
      expect(seen!.width, 360);
      expect(size!.width, 360);
    });
  });
}
