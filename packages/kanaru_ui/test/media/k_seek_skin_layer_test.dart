import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';
import 'support_skin_images.dart';

const _state = KSeekState(
  progress: 0.4,
  width: 300,
  active: false,
  seekable: true,
);
const _colours = KResolvedSkinColours(
  track: KSeekColors(a: Color(0xFFFF0000), b: Color(0xFF00FF00)),
);
const _trackKey = ValueKey('track');

void main() {
  late KSpriteThumb thumb;
  late KSkinEmitter emitter;

  setUp(() async {
    final image = await skinTestImage(16, 4);
    thumb = KSpriteThumb(
      image: image,
      size: const Size(16, 16),
      frames: 4,
      fps: 10,
    );
    emitter = KSkinEmitter(image: image, size: const Size(6, 6), rate: 10);
  });

  Widget layer(
    KSeekSkin skin, {
    bool playing = false,
    bool animate = true,
    bool reduce = false,
    Widget? underlay,
    VoidCallback? onTap,
  }) => host(
    reduceMotion: reduce,
    Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 300,
        height: seekBandHeight,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: KSeekSkinLayer(
            style: KSeekSkinStyle(skin: skin, colours: _colours),
            state: _state,
            playing: playing,
            animate: animate,
            underlay: underlay,
            track: const SizedBox.expand(key: _trackKey),
          ),
        ),
      ),
    ),
  );

  double shiftOf(WidgetTester tester) {
    final t = tester.widget<Transform>(
      find.descendant(
        of: find.byType(KSeekSkinLayer),
        matching: find.byType(Transform),
      ),
    );
    return t.transform.getTranslation().y;
  }

  testWidgets('the track and overlay shift by (baseline - 0.5) x band', (
    tester,
  ) async {
    for (final (b, dy) in [
      (0.2, -21.6),
      (0.5, 0.0),
      (0.8, 21.6),
      (0.9, 28.8),
    ]) {
      await tester.pumpWidget(layer(KSeekSkin(baseline: b)));
      expect(shiftOf(tester), closeTo(dy, 1e-6), reason: 'baseline $b');
    }
  });

  testWidgets('everything is clipped to the band, also at the extremes', (
    tester,
  ) async {
    for (final b in [0.2, 0.9]) {
      await tester.pumpWidget(
        layer(KSeekSkin(baseline: b, glow: 16, thumb: thumb, emitter: emitter)),
      );
      final clip = find.descendant(
        of: find.byType(KSeekSkinLayer),
        matching: find.byType(ClipRect),
      );
      expect(clip, findsOneWidget);
      expect(tester.getSize(clip), const Size(300, seekBandHeight));
      // The clip is outside the shift: it does not move with the baseline.
      expect(
        find.descendant(of: clip, matching: find.byType(Transform)),
        findsOneWidget,
      );
    }
  });

  testWidgets('glow draws a blurred copy under the track; none at 0', (
    tester,
  ) async {
    await tester.pumpWidget(layer(const KSeekSkin(glow: 8)));
    expect(find.byKey(_trackKey), findsNWidgets(2));
    expect(find.byType(ImageFiltered), findsOneWidget);
    await tester.pumpWidget(layer(const KSeekSkin()));
    expect(find.byKey(_trackKey), findsOneWidget);
    expect(find.byType(ImageFiltered), findsNothing);
  });

  testWidgets('the underlay is not shifted', (tester) async {
    await tester.pumpWidget(
      layer(
        const KSeekSkin(baseline: 0.9),
        underlay: const SizedBox.expand(key: ValueKey('under')),
      ),
    );
    final under = tester.getTopLeft(find.byKey(const ValueKey('under')));
    final track = tester.getTopLeft(find.byKey(_trackKey));
    expect(track.dy - under.dy, closeTo(28.8, 1e-6));
  });

  testWidgets('no input and no semantics of its own', (tester) async {
    final handle = tester.ensureSemantics();
    var taps = 0;
    await tester.pumpWidget(
      layer(
        KSeekSkin(thumb: thumb, emitter: emitter),
        onTap: () => taps++,
      ),
    );
    await tester.tapAt(tester.getCenter(find.byType(KSeekSkinLayer)));
    expect(taps, 1);
    final overlay = find.descendant(
      of: find.byType(KSeekSkinLayer),
      matching: find.byType(ExcludeSemantics),
    );
    expect(overlay, findsOneWidget);
    expect(
      find
          .descendant(
            of: find.byType(KSeekSkinLayer),
            matching: find.byType(Semantics),
          )
          .evaluate()
          .where((e) => (e.widget as Semantics).properties.label != null),
      isEmpty,
    );
    handle.dispose();
  });

  group('frames', () {
    testWidgets('a static skin, or a paused one, schedules none', (
      tester,
    ) async {
      await tester.pumpWidget(layer(const KSeekSkin(glow: 4), playing: true));
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.pumpWidget(layer(KSeekSkin(thumb: thumb, emitter: emitter)));
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('playing runs the ticker; pausing settles it', (tester) async {
      await tester.pumpWidget(
        layer(KSeekSkin(thumb: thumb, emitter: emitter), playing: true),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pumpWidget(layer(KSeekSkin(thumb: thumb, emitter: emitter)));
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('animate false and reduced motion schedule none', (
      tester,
    ) async {
      final skin = KSeekSkin(thumb: thumb, emitter: emitter);
      await tester.pumpWidget(layer(skin, playing: true, animate: false));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.pumpWidget(layer(skin, playing: true, reduce: true));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('the ticker is disposed with the layer', (tester) async {
      await tester.pumpWidget(
        layer(KSeekSkin(thumb: thumb, emitter: emitter), playing: true),
      );
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpWidget(const SizedBox());
      // A live ticker at teardown would fail the test binding.
      await tester.pump(const Duration(milliseconds: 100));
    });
  });
}
