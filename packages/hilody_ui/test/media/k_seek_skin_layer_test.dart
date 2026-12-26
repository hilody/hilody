import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

import 'package:hilody_ui/src/widgets/media/seek_clock.dart';
import 'package:hilody_ui/src/widgets/media/skin_overlay_painter.dart';
import 'package:hilody_ui/src/widgets/media/skin_particles.dart';

import 'support_skin_images.dart';

class _CountingPainter extends CustomPainter {
  int count = 0;
  @override
  void paint(Canvas canvas, Size size) => count++;
  @override
  bool shouldRepaint(_CountingPainter old) => false;
}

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
    KSeekState state = _state,
    double? loudness,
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
            state: state,
            loudness: loudness,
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

  testWidgets('the overlay repaints on its own: ticks leave the track alone', (
    tester,
  ) async {
    final counting = _CountingPainter();
    await tester.pumpWidget(
      host(
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            height: seekBandHeight,
            child: KSeekSkinLayer(
              style: KSeekSkinStyle(
                skin: KSeekSkin(thumb: thumb, emitter: emitter),
                colours: _colours,
              ),
              state: _state,
              playing: true,
              track: CustomPaint(painter: counting),
            ),
          ),
        ),
      ),
    );
    final first = counting.count;
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    expect(counting.count, first);
  });

  testWidgets('a new emitter image drops the old particles', (tester) async {
    final other = KSkinEmitter(
      image: await tester.runAsync(() => skinTestImage(4, 4)) as dynamic,
      size: const Size(6, 6),
      rate: 10,
    );
    SkinParticles pool() => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((c) => c.painter)
        .whereType<SkinOverlayPainter>()
        .single
        .particles;
    await tester.pumpWidget(
      layer(
        KSeekSkin(
          emitter: KSkinEmitter(
            image: emitter.image,
            size: emitter.size,
            rate: 20,
          ),
        ),
        playing: true,
      ),
    );
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(pool().count, greaterThan(0));
    await tester.pumpWidget(layer(KSeekSkin(emitter: other), playing: true));
    expect(pool().count, 0);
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

  group('a one-frame thumb that bobs', () {
    late KSpriteThumb still;
    late KSpriteThumb bobbing;
    late KSpriteThumb swaying;

    setUp(() async {
      final image = await skinTestImage(4, 4);
      KSpriteThumb one({KSkinMotion? bob, KSkinMotion? sway}) => KSpriteThumb(
        image: image,
        size: const Size(16, 16),
        bob: bob,
        sway: sway,
      );
      still = one();
      bobbing = one(bob: (amount: 3, seconds: 2));
      swaying = one(sway: (amount: 6, seconds: 2));
    });

    SkinOverlayPainter painter(WidgetTester tester) => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((c) => c.painter)
        .whereType<SkinOverlayPainter>()
        .single;

    /// The canvas moves of the painter now: none when the thumb is at rest.
    List<Object?> moves(WidgetTester tester) {
      final canvas = TestRecordingCanvas();
      painter(tester).paint(canvas, const Size(300, seekBandHeight));
      return [
        for (final c in canvas.invocations)
          if (c.invocation.memberName == #translate ||
              c.invocation.memberName == #rotate)
            c.invocation.positionalArguments.toString(),
      ];
    }

    Future<void> run(WidgetTester tester) async {
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    testWidgets('schedules frames while playing and settles when paused', (
      tester,
    ) async {
      for (final thumb in [bobbing, swaying]) {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(layer(KSeekSkin(thumb: thumb), playing: true));
        await run(tester);
        expect(painter(tester).clock!.running, isTrue);
        expect(moves(tester), isNotEmpty);

        await tester.pumpWidget(layer(KSeekSkin(thumb: thumb)));
        await tester.pumpAndSettle();
        expect(painter(tester).clock!.running, isFalse);
        expect(tester.binding.hasScheduledFrame, isFalse);
        expect(moves(tester), isEmpty);
      }
    });

    testWidgets('a key of amount 0 schedules no frame', (tester) async {
      final none = KSpriteThumb(
        image: still.image,
        size: const Size(16, 16),
        bob: (amount: 0, seconds: 2),
        sway: (amount: 0, seconds: 2),
      );
      await tester.pumpWidget(layer(KSeekSkin(thumb: none), playing: true));
      await run(tester);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('a hop needs frames only with a waveform, and eases in when '
        'it arrives late', (tester) async {
      final hopping = KSpriteThumb(
        image: still.image,
        size: const Size(16, 16),
        bounce: (amount: 6, seconds: 0.4),
      );
      final skin = KSeekSkin(thumb: hopping);
      await tester.pumpWidget(layer(skin, playing: true));
      await run(tester);
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(moves(tester), isEmpty);

      await tester.pumpWidget(layer(skin, playing: true, loudness: 1));
      // Nothing jumps on the frame it arrives.
      expect(moves(tester), isEmpty);
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 16));
      expect(painter(tester).clock!.running, isTrue);
      expect(painter(tester).clock!.energy, lessThan(0.5));
      await run(tester);
      expect(painter(tester).clock!.energy, 1);
    });

    testWidgets('the loudness eases from frame to frame, and a lost waveform '
        'lets the thumb down', (tester) async {
      final skin = KSeekSkin(
        thumb: KSpriteThumb(
          image: still.image,
          size: const Size(16, 16),
          bounce: (amount: 6, seconds: 0.4),
        ),
      );
      double lift() {
        final canvas = TestRecordingCanvas();
        painter(tester).paint(canvas, const Size(300, seekBandHeight));
        for (final c in canvas.invocations) {
          if (c.invocation.memberName == #translate) {
            return -(c.invocation.positionalArguments[1] as double);
          }
        }
        return 0;
      }

      // What a hop at the loudest reaches now.
      double top() =>
          6 * math.sin(math.pi * painter(tester).clock!.time / 0.4).abs();

      await tester.pumpWidget(layer(skin, playing: true, loudness: 0));
      await run(tester);
      await tester.pumpWidget(layer(skin, playing: true, loudness: 1));
      await tester.pump(const Duration(milliseconds: 16));
      expect(top(), greaterThan(1));
      expect(lift(), inExclusiveRange(0, top() / 2));

      await run(tester);
      await tester.pump(const Duration(milliseconds: 40));
      final before = lift();
      expect(before, greaterThan(1));
      await tester.pumpWidget(layer(skin, playing: true));
      // Still in the air on the frame the waveform goes, then down.
      expect(lift(), greaterThan(before / 2));
      await tester.pumpAndSettle();
      expect(lift(), 0);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('a growing thumb schedules no frame and follows the position', (
      tester,
    ) async {
      final skin = KSeekSkin(
        thumb: KSpriteThumb(
          image: still.image,
          size: const Size(16, 16),
          grow: (0.2, 1),
        ),
      );
      await tester.pumpWidget(layer(skin, playing: true, loudness: 1));
      await run(tester);
      expect(tester.binding.hasScheduledFrame, isFalse);
      final before = painter(tester);
      await tester.pumpWidget(
        layer(
          skin,
          playing: true,
          state: const KSeekState(
            progress: 0.9,
            width: 300,
            active: false,
            seekable: true,
          ),
        ),
      );
      expect(painter(tester).shouldRepaint(before), isTrue);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('a pulse needs frames only with a waveform', (tester) async {
      final skin = KSeekSkin(
        thumb: KSpriteThumb(
          image: still.image,
          size: const Size(16, 16),
          pulse: 0.3,
        ),
      );
      await tester.pumpWidget(layer(skin, playing: true));
      await run(tester);
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.pumpWidget(layer(skin, playing: true, loudness: 1));
      await run(tester);
      expect(painter(tester).clock!.running, isTrue);
    });

    testWidgets('a waveform starts no frames for a skin without the keys', (
      tester,
    ) async {
      await tester.pumpWidget(
        layer(KSeekSkin(thumb: still), playing: true, loudness: 1),
      );
      await run(tester);
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(moves(tester), isEmpty);
    });

    testWidgets('reduced motion and animate false leave it at rest', (
      tester,
    ) async {
      for (final (animate, reduce) in [(false, false), (true, true)]) {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          layer(
            KSeekSkin(thumb: bobbing),
            playing: true,
            animate: animate,
            reduce: reduce,
          ),
        );
        await run(tester);
        expect(painter(tester).clock!.running, isFalse);
        expect(tester.binding.hasScheduledFrame, isFalse);
        expect(moves(tester), isEmpty);
      }
    });

    testWidgets('without the keys it schedules none and does not move', (
      tester,
    ) async {
      await tester.pumpWidget(layer(KSeekSkin(thumb: still), playing: true));
      await run(tester);
      expect(painter(tester).clock!.running, isFalse);
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(moves(tester), isEmpty);
    });

    testWidgets('a frozen time gives the same picture, another time another', (
      tester,
    ) async {
      Future<List<Object?>> at(double time) async {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          KSeekFrozenTime(
            time: time,
            child: layer(KSeekSkin(thumb: bobbing), playing: true),
          ),
        );
        await run(tester);
        expect(tester.binding.hasScheduledFrame, isFalse);
        return moves(tester);
      }

      final first = await at(0.5);
      expect(first, isNotEmpty);
      expect(await at(0.5), first);
      expect(await at(0.25), isNot(first));
    });
  });

  group('a slow thumb', () {
    late KSpriteThumb lantern;

    setUp(() async {
      lantern = KSpriteThumb(
        image: await skinTestImage(4, 4),
        size: const Size(32, 32),
        bob: (amount: 1, seconds: 3.4),
        sway: (amount: 5, seconds: 3.4),
      );
    });

    SeekClock clock(WidgetTester tester) => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((c) => c.painter)
        .whereType<SkinOverlayPainter>()
        .single
        .clock!;

    /// The frames asked for in [count] steps of 16 ms (a pump draws one only
    /// when it was asked for). The callback cannot be removed: add it once.
    var drawn = 0;
    var counting = false;
    Future<int> frames(WidgetTester tester, [int count = 62]) async {
      if (!counting) {
        counting = true;
        tester.binding.addPersistentFrameCallback((_) => drawn++);
      }
      final from = drawn;
      for (var i = 0; i < count; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      return drawn - from;
    }

    Future<void> play(
      WidgetTester tester,
      KSeekSkin skin, {
      bool playing = true,
      bool ticking = true,
      KSeekState state = _state,
    }) async {
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        TickerMode(
          enabled: ticking,
          child: layer(skin, playing: playing, state: state),
        ),
      );
    }

    testWidgets('asks for a few frames a second and keeps real time', (
      tester,
    ) async {
      await play(tester, KSeekSkin(thumb: lantern));
      await frames(tester, 30);
      expect(await frames(tester), inInclusiveRange(10, 16));
      expect(clock(tester).running, isTrue);
      final before = clock(tester).time;
      // One cycle of 3.4 s: the same phase again.
      await frames(tester, 212);
      expect(clock(tester).time - before, closeTo(212 * 0.016, 0.09));
    });

    testWidgets('particles and a drag keep every frame', (tester) async {
      await play(tester, KSeekSkin(thumb: lantern, emitter: emitter));
      await frames(tester, 30);
      expect(await frames(tester), 62);
      await play(
        tester,
        KSeekSkin(thumb: lantern),
        state: const KSeekState(
          progress: 0.4,
          width: 300,
          active: true,
          seekable: true,
          dragging: true,
        ),
      );
      expect(await frames(tester), 62);
    });

    testWidgets('sprite frames, a hop and a pulse keep every frame', (
      tester,
    ) async {
      final image = lantern.image;
      const size = Size(32, 32);
      const bob = (amount: 1.0, seconds: 3.4);
      for (final thumb in [
        KSpriteThumb(image: image, size: size, frames: 4, fps: 10, bob: bob),
        KSpriteThumb(
          image: image,
          size: size,
          bob: bob,
          bounce: (amount: 6, seconds: 0.4),
        ),
        KSpriteThumb(image: image, size: size, bob: bob, pulse: 0.3),
      ]) {
        await tester.pumpWidget(const SizedBox());
        await play(tester, KSeekSkin(thumb: thumb));
        await frames(tester, 30);
        expect(await frames(tester), 62);
      }
    });

    testWidgets('a hidden app and a removed bar leave no timer', (
      tester,
    ) async {
      await play(tester, KSeekSkin(thumb: lantern));
      await frames(tester, 32);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      addTearDown(
        () => tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(clock(tester).resting, isFalse);
      expect(await frames(tester), 0);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await frames(tester, 30);
      expect(clock(tester).resting, isTrue);
      // A timer left behind fails the test binding at the end.
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('pausing fades every frame, then no frame and no timer', (
      tester,
    ) async {
      await play(tester, KSeekSkin(thumb: lantern));
      await frames(tester, 32);
      expect(clock(tester).resting, isTrue);
      await play(tester, KSeekSkin(thumb: lantern), playing: false);
      expect(await frames(tester, 10), 10);
      await tester.pumpAndSettle();
      expect(clock(tester).running, isFalse);
      expect(await frames(tester), 0);
    });

    testWidgets('a muted ticker stops the timer and resumes without a jump', (
      tester,
    ) async {
      await play(tester, KSeekSkin(thumb: lantern));
      await frames(tester, 32);
      await play(tester, KSeekSkin(thumb: lantern), ticking: false);
      await frames(tester, 10);
      expect(clock(tester).resting, isFalse);
      final before = clock(tester).time;
      expect(await frames(tester, 300), 0);
      await play(tester, KSeekSkin(thumb: lantern));
      await frames(tester, 1);
      expect(clock(tester).time - before, lessThan(0.13));
    });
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

    testWidgets('a bar that cannot seek schedules none while playing', (
      tester,
    ) async {
      await tester.pumpWidget(
        layer(
          KSeekSkin(thumb: thumb, emitter: emitter),
          playing: true,
          state: const KSeekState(
            progress: 0,
            width: 300,
            active: false,
            seekable: false,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('a bent bar starts no clock for particles along the bar', (
      tester,
    ) async {
      for (final overBar in [true, false]) {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          host(
            SizedBox(
              width: 300,
              height: seekBandHeight,
              child: KSeekSkinLayer(
                style: KSeekSkinStyle(
                  skin: KSeekSkin(
                    emitter: KSkinEmitter(
                      image: emitter.image,
                      size: const Size(6, 6),
                      overBar: overBar,
                    ),
                  ),
                  colours: _colours,
                ),
                state: _state,
                head: const Offset(90, 40),
                playing: true,
                track: const SizedBox.expand(),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));
        expect(tester.binding.hasScheduledFrame, !overBar);
      }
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
