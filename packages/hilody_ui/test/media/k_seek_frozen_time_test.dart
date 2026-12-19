import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody_ui/src/widgets/media/flat_effects_painter.dart';
import 'package:hilody_ui/src/widgets/media/seek_clock.dart';
import 'package:hilody_ui/src/widgets/media/skin_overlay_painter.dart';
import 'package:hilody_ui/src/widgets/media/skin_particles.dart';
import 'package:hilody_ui/src/widgets/media/spark_pool.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';
import 'support_skin_images.dart';

const _state = KSeekState(
  progress: 0.4,
  width: 320,
  active: false,
  seekable: true,
);
const _colours = KResolvedSkinColours(
  track: KSeekColors(a: Color(0xFFFFD166), b: Color(0xFF06D6A0)),
);

final Uint8List _sampleLevels = Uint8List.fromList([
  for (var i = 0; i < 64; i++) 60 + (i * 37) % 180,
]);

Future<Uint8List> _captureBoundary(WidgetTester tester, Key key) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
  return (await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2.0);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }))!;
}

void main() {
  late ui.Image particleImg;
  late KSkinEmitter emitter;
  late KSpriteThumb spriteThumb;

  setUp(() async {
    particleImg = await skinTestImage(16, 4);
    emitter = KSkinEmitter(
      image: particleImg,
      size: const Size(10, 10),
      rate: 3.5,
      life: (1.2, 2.4),
      velocityX: (-30, 30),
      velocityY: (-25, -8),
    );
    spriteThumb = KSpriteThumb(
      image: particleImg,
      size: const Size(20, 20),
      frames: 4,
      fps: 10,
    );
  });

  tearDown(() {
    particleImg.dispose();
  });

  group('SeekClock.frozen & warm-up primitives', () {
    test('SeekClock.frozen has fixed time, full energy, and no ticker', () {
      final clock = SeekClock.frozen(3.0);
      addTearDown(clock.dispose);
      expect(clock.isFrozen, isTrue);
      expect(clock.running, isFalse);
      expect(clock.time, 3.0);
      expect(clock.energy, 1.0);
      clock.configure(target: 0, usesTime: false, instant: true);
      expect(clock.energy, 1.0);
      expect(clock.running, isFalse);
    });

    test('SkinParticles.warmUpTo produces > 0 deterministic particles', () {
      final a = SkinParticles();
      final b = SkinParticles();
      a.warmUpTo(3.0, emitter, x: 120, y: 36);
      b.warmUpTo(3.0, emitter, x: 120, y: 36);

      expect(a.count, greaterThan(0));
      expect(a.lastTime, 3.0);
      expect(a.count, b.count);
      expect(
        a.data.sublist(0, a.count * skinParticleStride),
        equals(b.data.sublist(0, b.count * skinParticleStride)),
      );

      // Re-warming the same pool produces identical results (seed resets).
      final snapshot = Float32List.fromList(
        a.data.sublist(0, a.count * skinParticleStride),
      );
      final count = a.count;
      a.warmUpTo(3.0, emitter, x: 120, y: 36);
      expect(a.count, count);
      expect(a.data.sublist(0, a.count * skinParticleStride), equals(snapshot));
    });

    test('SparkPool.warmUpTo produces > 0 deterministic sparks', () {
      final a = SparkPool();
      final b = SparkPool();
      a.warmUpTo(3.0, headX: 120, headY: 36, emit: 1.0);
      b.warmUpTo(3.0, headX: 120, headY: 36, emit: 1.0);
      expect(a.count, greaterThan(0));
      expect(a.count, b.count);
      for (var i = 0; i < a.count; i++) {
        expect(a.x(i), b.x(i));
        expect(a.y(i), b.y(i));
        expect(a.radius(i), b.radius(i));
      }
    });

    test('warm-up rejects non-finite, negative, and excessive durations '
        'and caps step counts', () {
      for (final badTime in [
        double.infinity,
        double.negativeInfinity,
        double.nan,
        -0.01,
        kSeekMaxFrozenTime + 0.01,
      ]) {
        expect(
          () => KSeekFrozenTime(time: badTime, child: const SizedBox.shrink()),
          throwsArgumentError,
          reason: 'KSeekFrozenTime should reject $badTime',
        );
        expect(
          () => SeekClock.frozen(badTime),
          throwsArgumentError,
          reason: 'SeekClock.frozen should reject $badTime',
        );
        expect(
          () => SkinParticles().warmUpTo(badTime, emitter, x: 100, y: 36),
          throwsArgumentError,
          reason: 'SkinParticles.warmUpTo should reject $badTime',
        );
        expect(
          () => SparkPool().warmUpTo(badTime, headX: 100, headY: 36, emit: 1.0),
          throwsArgumentError,
          reason: 'SparkPool.warmUpTo should reject $badTime',
        );
      }

      for (final badStep in [0.0, -0.05, double.nan, double.infinity]) {
        expect(
          () => SkinParticles().warmUpTo(
            3.0,
            emitter,
            x: 100,
            y: 36,
            stepSize: badStep,
          ),
          throwsArgumentError,
        );
        expect(
          () => SparkPool().warmUpTo(
            3.0,
            headX: 100,
            headY: 36,
            emit: 1.0,
            stepSize: badStep,
          ),
          throwsArgumentError,
        );
      }

      // Valid boundaries: 0 and kSeekMaxFrozenTime (10 s).
      expect(
        KSeekFrozenTime(time: 0.0, child: const SizedBox.shrink()).time,
        0.0,
      );
      expect(
        KSeekFrozenTime(
          time: kSeekMaxFrozenTime,
          child: const SizedBox.shrink(),
        ).time,
        kSeekMaxFrozenTime,
      );
      final zeroParticles = SkinParticles()
        ..warmUpTo(0.0, emitter, x: 100, y: 36);
      expect(zeroParticles.count, 0);
      expect(zeroParticles.lastTime, 0.0);
      final zeroSparks = SparkPool()
        ..warmUpTo(0.0, headX: 100, headY: 36, emit: 1.0);
      expect(zeroSparks.count, 0);

      final maxParticles = SkinParticles()
        ..warmUpTo(kSeekMaxFrozenTime, emitter, x: 100, y: 36);
      expect(maxParticles.count, greaterThan(0));
      expect(maxParticles.lastTime, kSeekMaxFrozenTime);
      final maxSparks = SparkPool()
        ..warmUpTo(kSeekMaxFrozenTime, headX: 100, headY: 36, emit: 1.0);
      expect(maxSparks.count, greaterThanOrEqualTo(10));

      // Tiny stepSize is capped to kSeekMaxWarmUpSteps integer iterations.
      final tinyParticles = SkinParticles()
        ..warmUpTo(3.0, emitter, x: 120, y: 36, stepSize: 1e-6);
      final cappedParticles = SkinParticles()
        ..warmUpTo(
          3.0,
          emitter,
          x: 120,
          y: 36,
          stepSize: 3.0 / kSeekMaxWarmUpSteps,
        );
      expect(tinyParticles.count, cappedParticles.count);
      expect(
        tinyParticles.data.sublist(0, tinyParticles.count * skinParticleStride),
        equals(
          cappedParticles.data.sublist(
            0,
            cappedParticles.count * skinParticleStride,
          ),
        ),
      );

      final tinySparks = SparkPool()
        ..warmUpTo(3.0, headX: 120, headY: 36, emit: 1.0, stepSize: 1e-6);
      final cappedSparks = SparkPool()
        ..warmUpTo(
          3.0,
          headX: 120,
          headY: 36,
          emit: 1.0,
          stepSize: 3.0 / kSeekMaxWarmUpSteps,
        );
      expect(tinySparks.count, cappedSparks.count);
      for (var i = 0; i < tinySparks.count; i++) {
        expect(tinySparks.x(i), cappedSparks.x(i));
        expect(tinySparks.y(i), cappedSparks.y(i));
      }
    });
  });

  group('KSeekFrozenTime scope & transientCallbackCount', () {
    testWidgets('without scope, playing bars schedule frames', (tester) async {
      await tester.pumpWidget(
        host(
          SizedBox(
            width: 320,
            height: seekBandHeight,
            child: KSeekSkinLayer(
              style: KSeekSkinStyle(
                skin: KSeekSkin(thumb: spriteThumb, emitter: emitter),
                colours: _colours,
              ),
              state: _state,
              playing: true,
              track: const SizedBox.expand(),
            ),
          ),
        ),
      );
      expect(SchedulerBinding.instance.transientCallbackCount, greaterThan(0));
    });

    testWidgets(
      'with KSeekFrozenTime, all playing seek bar types schedule 0 frames',
      (tester) async {
        final skinStyle = KSeekSkinStyle(
          skin: KSeekSkin(thumb: spriteThumb, emitter: emitter),
          colours: _colours,
        );
        await tester.pumpWidget(
          host(
            KSeekFrozenTime(
              time: 3.0,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 320,
                    height: seekBandHeight,
                    child: KWaveformSeekBar(
                      position: const Duration(seconds: 40),
                      duration: const Duration(seconds: 100),
                      onSeek: (_) {},
                      levels: _sampleLevels,
                      status: KWaveformStatus.ready,
                      playing: true,
                      skin: skinStyle,
                    ),
                  ),
                  SizedBox(
                    width: 320,
                    height: seekBandHeight,
                    child: KStrandsSeekBar(
                      position: const Duration(seconds: 40),
                      duration: const Duration(seconds: 100),
                      onSeek: (_) {},
                      look: const KStrandsLook(motion: KSquiggleMotion.music),
                      levels: _sampleLevels,
                      playing: true,
                      skin: skinStyle,
                    ),
                  ),
                  SizedBox(
                    width: 320,
                    height: seekBandHeight,
                    child: KSquiggleSeekBar(
                      position: const Duration(seconds: 40),
                      duration: const Duration(seconds: 100),
                      onSeek: (_) {},
                      look: const KSquiggleLook(motion: KSquiggleMotion.music),
                      levels: _sampleLevels,
                      playing: true,
                      skin: skinStyle,
                    ),
                  ),
                  SizedBox(
                    width: 320,
                    height: seekBandHeight,
                    child: KFlatStyledSeekBar(
                      position: const Duration(seconds: 40),
                      duration: const Duration(seconds: 100),
                      onSeek: (_) {},
                      look: const KFlatLook(effect: KFlatEffect.sparks),
                      playing: true,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        expect(SchedulerBinding.instance.transientCallbackCount, 0);
      },
    );
  });

  group('Frozen rendering determinism & sensitivity to t', () {
    testWidgets('skin layer emitter warms up particles, is deterministic, changes with t, '
        'and ignores MediaQuery.disableAnimations', (tester) async {
      const boxKey = ValueKey('skin-box');
      Widget buildLayer({
        required double t,
        required bool withEmitter,
        bool reduceMotion = false,
      }) => host(
        reduceMotion: reduceMotion,
        KSeekFrozenTime(
          time: t,
          child: RepaintBoundary(
            key: boxKey,
            child: ColoredBox(
              color: const Color(0xFF101014),
              child: SizedBox(
                width: 320,
                height: seekBandHeight,
                child: KSeekSkinLayer(
                  style: KSeekSkinStyle(
                    skin: KSeekSkin(
                      thumb: spriteThumb,
                      emitter: withEmitter ? emitter : null,
                    ),
                    colours: _colours,
                  ),
                  state: _state,
                  playing: true,
                  track: const SizedBox.expand(),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.pumpWidget(buildLayer(t: 3.0, withEmitter: true));
      final first = await _captureBoundary(tester, boxKey);
      final overlay = tester.widget<CustomPaint>(
        find.descendant(
          of: find.byType(KSeekSkinLayer),
          matching: find.byType(CustomPaint),
        ),
      );
      final painter = overlay.painter! as SkinOverlayPainter;
      expect(painter.particles.count, greaterThan(0));

      // Capture a second time on a fresh mount -> identical bytes.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(buildLayer(t: 3.0, withEmitter: true));
      final second = await _captureBoundary(tester, boxKey);
      expect(second, equals(first));

      // Ambient disableAnimations: true inside KSeekFrozenTime -> identical bytes.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        buildLayer(t: 3.0, withEmitter: true, reduceMotion: true),
      );
      final reduced = await _captureBoundary(tester, boxKey);
      expect(reduced, equals(first));

      // Same skin without emitter -> different pixels.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(buildLayer(t: 3.0, withEmitter: false));
      final noEmitter = await _captureBoundary(tester, boxKey);
      expect(noEmitter, isNot(equals(first)));

      // Different t (not a multiple of sprite loop) -> different pixels.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(buildLayer(t: 1.7, withEmitter: true));
      final differentT = await _captureBoundary(tester, boxKey);
      expect(differentT, isNot(equals(first)));
    });

    testWidgets('strands stands still when frozen and changes when t changes', (
      tester,
    ) async {
      const boxKey = ValueKey('strands-box');
      Widget buildStrands(double t) => host(
        KSeekFrozenTime(
          time: t,
          child: RepaintBoundary(
            key: boxKey,
            child: ColoredBox(
              color: const Color(0xFF101014),
              child: SizedBox(
                width: 320,
                height: seekBandHeight,
                child: KStrandsSeekBar(
                  position: const Duration(seconds: 40),
                  duration: const Duration(seconds: 100),
                  onSeek: (_) {},
                  look: const KStrandsLook(motion: KSquiggleMotion.music),
                  levels: _sampleLevels,
                  playing: true,
                ),
              ),
            ),
          ),
        ),
      );

      await tester.pumpWidget(buildStrands(3.0));
      expect(SchedulerBinding.instance.transientCallbackCount, 0);
      final a = await _captureBoundary(tester, boxKey);

      await tester.pump(const Duration(seconds: 1));
      final aAfter = await _captureBoundary(tester, boxKey);
      expect(aAfter, equals(a));

      await tester.pumpWidget(buildStrands(1.7));
      final b = await _captureBoundary(tester, boxKey);
      expect(b, isNot(equals(a)));
    });

    testWidgets(
      'flat sparks warm up, stand still when frozen, and change with t',
      (tester) async {
        const boxKey = ValueKey('flat-sparks-box');
        Widget buildFlat(double t, KFlatEffect effect) => host(
          KSeekFrozenTime(
            time: t,
            child: RepaintBoundary(
              key: boxKey,
              child: ColoredBox(
                color: const Color(0xFF101014),
                child: SizedBox(
                  width: 320,
                  height: seekBandHeight,
                  child: KFlatStyledSeekBar(
                    position: const Duration(seconds: 40),
                    duration: const Duration(seconds: 100),
                    onSeek: (_) {},
                    look: KFlatLook(effect: effect),
                    playing: true,
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.pumpWidget(buildFlat(3.0, KFlatEffect.sparks));
        expect(SchedulerBinding.instance.transientCallbackCount, 0);
        final a = await _captureBoundary(tester, boxKey);

        final customPaint = tester.widget<CustomPaint>(
          find.descendant(
            of: find.byType(KFlatSeekTrack),
            matching: find.byType(CustomPaint),
          ),
        );
        final flatPainter = customPaint.painter! as FlatSeekPainter;
        // 3 s of warm-up reaches steady-state density (~18-20 sparks), whereas
        // a single unclamped/clamped live step spawns at most 1 spark.
        expect(flatPainter.cache.particles, greaterThanOrEqualTo(10));

        // Does not drift after time passes.
        await tester.pump(const Duration(seconds: 1));
        final aAfter = await _captureBoundary(tester, boxKey);
        expect(aAfter, equals(a));

        // Fresh mount at the same t -> identical bytes.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(buildFlat(3.0, KFlatEffect.sparks));
        final aRemount = await _captureBoundary(tester, boxKey);
        expect(aRemount, equals(a));

        // Differs from effect off (sparks are actually visible).
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(buildFlat(3.0, KFlatEffect.off));
        final plain = await _captureBoundary(tester, boxKey);
        expect(plain, isNot(equals(a)));

        // Remount between t=3 and t=1.7 so carried-over state cannot hide
        // a missing warm-up path.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(buildFlat(1.7, KFlatEffect.sparks));
        final b = await _captureBoundary(tester, boxKey);
        expect(b, isNot(equals(a)));
      },
    );
  });
}
