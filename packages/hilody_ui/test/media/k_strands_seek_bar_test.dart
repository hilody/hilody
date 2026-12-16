import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody_ui/src/widgets/media/seek_clock.dart';
import 'package:hilody_ui/src/widgets/media/strands_painter.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

const _total = Duration(seconds: 100);

Future<void> _advance(WidgetTester tester, Duration total) async {
  for (var left = total.inMilliseconds; left > 0; left -= 16) {
    await tester.pump(Duration(milliseconds: left < 16 ? left : 16));
  }
}

bool _idle(WidgetTester tester) => tester.binding.transientCallbackCount == 0;

Widget _bar({
  KStrandsLook look = const KStrandsLook(),
  bool playing = false,
  Uint8List? levels,
  Duration? levelsDuration,
  Duration position = const Duration(seconds: 50),
  List<Duration>? seeks,
  KSeekSkinStyle? skin,
}) => SizedBox(
  width: 212,
  child: KStrandsSeekBar(
    position: position,
    duration: _total,
    look: look,
    playing: playing,
    levels: levels,
    levelsDuration: levelsDuration,
    skin: skin,
    onSeek: (d) => seeks?.add(d),
    semanticLabel: 'Position',
    semanticValue: '0:50 of 1:40',
  ),
);

StrandsPainter _painter(WidgetTester tester) => tester
    .widgetList<CustomPaint>(
      find.descendant(
        of: find.byType(KStrandsTrack),
        matching: find.byType(CustomPaint),
      ),
    )
    .map((c) => c.painter)
    .whereType<StrandsPainter>()
    .single;

void main() {
  group('geometry & envelope', () {
    test('strandsPinchFactor is 0 at playX and 1 at >= 24 dp away', () {
      expect(strandsPinchFactor(100, 100), 0);
      expect(strandsPinchFactor(100 - strandsPinchRadius, 100), 1);
      expect(strandsPinchFactor(100 + strandsPinchRadius, 100), 1);
      expect(
        strandsPinchFactor(100 + strandsPinchRadius / 2, 100),
        closeTo(0.5, 1e-9),
      );
      expect(strandsPinchFactor(20, 100), 1);
    });

    test('strandsProceduralEnvelope stays in 0..1 and tapers near edges', () {
      expect(strandsProceduralEnvelope(0), lessThan(0.4));
      expect(strandsProceduralEnvelope(1), lessThan(0.4));
      for (var i = 0; i <= 100; i++) {
        final v = strandsProceduralEnvelope(i / 100);
        expect(v, inInclusiveRange(0.0, 1.0));
      }
    });

    test('strandsResampleEnvelope window-averages dense levels and respects levelsDuration', () {
      // First half quiet (20), second half loud (240), total 720 bins over 50s
      // of a 100s track: x > 0.5 should drop to 0 (past levelsDuration).
      final levels = Uint8List.fromList([
        for (var i = 0; i < 360; i++) 20,
        for (var i = 0; i < 360; i++) 240,
      ]);
      final env = strandsResampleEnvelope(
        levels: levels,
        steps: 100,
        durationUs: 100 * 1000000,
        levelsDurationUs: 50 * 1000000,
      );
      expect(env.length, 101);
      expect(env[10], lessThan(0.2));
      expect(env[40], greaterThan(0.8));
      expect(env[75], closeTo(0.0, 1e-6));
    });

    test('strandsResampleEnvelope guards steps <= 0 without throwing', () {
      final levels = Uint8List.fromList([100, 200]);
      expect(
        strandsResampleEnvelope(
          levels: levels,
          steps: 0,
          durationUs: 1000,
          levelsDurationUs: 1000,
        ),
        isEmpty,
      );
      expect(
        strandsResampleEnvelope(
          levels: levels,
          steps: -5,
          durationUs: 1000,
          levelsDurationUs: 1000,
        ),
        isEmpty,
      );
    });
  });

  group('widget & clock', () {
    testWidgets('contrast-stretches raw loud-mastered levels in music mode', (
      tester,
    ) async {
      // Loud-mastered track oscillating between 180 and 240.
      final raw = Uint8List.fromList([
        for (var i = 0; i < 200; i++) i < 100 ? 180 : 240,
      ]);
      await tester.pumpWidget(host(_bar(playing: true, levels: raw)));
      final p = _painter(tester);
      expect(p.levels, isNotNull);
      // Contrast stretch pushes quiet section near 0 and loud near 255.
      expect(p.levels!.first, lessThan(40));
      expect(p.levels!.last, greaterThan(220));
    });

    testWidgets('pausing settles SeekClock to 0 frames without throwing', (
      tester,
    ) async {
      await tester.pumpWidget(host(_bar(playing: true)));
      await _advance(tester, const Duration(milliseconds: 200));
      expect(_painter(tester).clock.energy, greaterThan(0.5));
      expect(_idle(tester), isFalse);

      await tester.pumpWidget(host(_bar(playing: false)));
      await _advance(tester, seekEnergyFade + const Duration(milliseconds: 60));
      expect(_painter(tester).clock.energy, 0);
      expect(_painter(tester).clock.running, isFalse);
      expect(_idle(tester), isTrue);
    });

    testWidgets('still motion and disableAnimations schedule 0 frames', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          _bar(
            playing: true,
            look: const KStrandsLook(motion: KSquiggleMotion.still),
          ),
        ),
      );
      expect(_idle(tester), isTrue);

      await tester.pumpWidget(
        host(
          MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: _bar(playing: true),
          ),
        ),
      );
      expect(_idle(tester), isTrue);
    });

    testWidgets('renders all strand counts, fills, and dot thumb cleanly', (
      tester,
    ) async {
      for (final count in KStrandsCount.values) {
        for (final fill in KStrandsFill.values) {
          await tester.pumpWidget(
            host(
              _bar(
                playing: true,
                look: KStrandsLook(
                  count: count,
                  fill: fill,
                  thumb: KSeekThumb.dot,
                  amplitude: KStrandsAmplitude.high,
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 16));
          expect(tester.takeException(), isNull);
        }
      }
    });

    testWidgets('mounts KSeekSkinLayer exactly once when skin is provided', (
      tester,
    ) async {
      const skin = KSeekSkinStyle(
        skin: KSeekSkin(),
        colours: KResolvedSkinColours(
          track: KSeekColors(a: Color(0xFF00FFC8), b: Color(0xFF7B2CBF)),
        ),
      );
      await tester.pumpWidget(host(_bar(playing: true, skin: skin)));
      expect(find.byType(KSeekSkinLayer), findsOneWidget);
    });

    testWidgets('tap seeks to tapped position', (tester) async {
      final seeks = <Duration>[];
      await tester.pumpWidget(host(_bar(seeks: seeks)));
      final rect = tester.getRect(find.byType(KStrandsSeekBar));
      await tester.tapAt(Offset(rect.left + rect.width * 0.25, rect.center.dy));
      await tester.pump();
      expect(seeks, hasLength(1));
      expect(seeks.single.inSeconds, inInclusiveRange(20, 30));
    });
  });
}
