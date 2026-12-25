import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart' show Canvas, Offset, Rect, Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody_ui/src/widgets/media/skin_overlay_painter.dart';
import 'package:hilody_ui/src/widgets/media/skin_particles.dart';
import 'package:material_ui/material_ui.dart' show Color;

Uint8List _vinyl() => File('test/media/fixtures/vinyl.json').readAsBytesSync();

const _label = KSkinRoleColor(KSkinRole.primary);

Future<KLottieThumb> _thumb({
  int? paused,
  Map<String, KSkinColor>? recolor,
}) async {
  final parsed = (await KLottieThumb.decode(_vinyl()))!;
  return parsed.configured(
    size: const Size(30, 30),
    recolor: recolor ?? const {'label': _label},
    pausedFrame: paused,
  );
}

/// Paints [thumb] into a 64 x 64 picture and reads the pixel at [at].
Future<Color> _pixel(
  KLottieThumb thumb,
  Map<String, Color> colours,
  Offset at,
) async {
  final recorder = ui.PictureRecorder();
  thumb.paint(
    Canvas(recorder),
    const Rect.fromLTWH(0, 0, 64, 64),
    time: 0,
    playing: true,
    motion: true,
    recolorColours: colours,
  );
  final image = await recorder.endRecording().toImage(64, 64);
  final data = (await image.toByteData())!;
  final o = (at.dy.toInt() * 64 + at.dx.toInt()) * 4;
  final c = Color.fromARGB(
    data.getUint8(o + 3),
    data.getUint8(o),
    data.getUint8(o + 1),
    data.getUint8(o + 2),
  );
  image.dispose();
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('decode', () {
    test('parses the sample and reports its loop', () async {
      final t = (await KLottieThumb.decode(_vinyl()))!;
      expect(t.frameCount, 60);
      expect(t.animated, isTrue);
      expect(t.tint, isNull);
    });

    test('bytes the parser rejects give null, never a throw', () async {
      expect(await KLottieThumb.decode(Uint8List.fromList([1, 2, 3])), isNull);
      expect(await KLottieThumb.decode(Uint8List(0)), isNull);
    });

    test('rethrows TimeoutException when the parse exceeds timeout', () async {
      await expectLater(
        KLottieThumb.decode(
          _vinyl(),
          timeout: const Duration(milliseconds: 10),
          parse: (_) => Completer<Never>().future,
        ),
        throwsA(isA<TimeoutException>()),
      );
    });
  });

  group('frame', () {
    test('runs at the file frame rate while playing and wraps', () async {
      final t = await _thumb();
      int at(double time) => t.frameAt(time: time, playing: true, motion: true);
      expect(at(0), 0);
      expect(at(0.5), 15, reason: '30 fps');
      expect(at(2.1), 3, reason: 'floor(63) mod 60');
    });

    test('freeze keeps the frame of the time it stopped at', () async {
      final t = await _thumb();
      expect(t.frameAt(time: 0.5, playing: false, motion: true), 15);
      expect(t.frameAt(time: 0, playing: false, motion: true), 0);
    });

    test('an integer paused frame shows while paused only', () async {
      final t = await _thumb(paused: 7);
      expect(t.frameAt(time: 0.5, playing: false, motion: true), 7);
      expect(t.frameAt(time: 0.5, playing: true, motion: true), 15);
      expect(
        (await _thumb(paused: 999))
            .frameAt(time: 0, playing: false, motion: true),
        59,
        reason: 'held inside the loop',
      );
    });

    test('reduced motion shows frame 0 whatever else is set', () async {
      for (final paused in [null, 7]) {
        final t = await _thumb(paused: paused);
        for (final playing in [true, false]) {
          expect(t.frameAt(time: 1.3, playing: playing, motion: false), 0);
        }
      }
    });
  });

  group('recolor', () {
    test('a named group takes the resolved colour', () async {
      final t = await _thumb();
      // Inside the label (radius 11 of the 64 box), off the hole, stripe and
      // grooves.
      const spot = Offset(32, 32 + 8);
      final red = await _pixel(t, const {'label': Color(0xFFFF0000)}, spot);
      final green = await _pixel(t, const {'label': Color(0xFF00FF00)}, spot);
      expect(red.r, greaterThan(0.9));
      expect(red.g, lessThan(0.1));
      expect(green.g, greaterThan(0.9));
      expect(green.r, lessThan(0.1));
    });

    test(
      'one drawable per colour set, rebuilt only when colours change',
      () async {
        final t = await _thumb();
        const a = {'label': Color(0xFFFF0000)};
        const b = {'label': Color(0xFF00FF00)};
        expect(t.drawableBuilds, 0);
        for (var i = 0; i < 5; i++) {
          await _pixel(t, a, const Offset(32, 40));
        }
        expect(t.drawableBuilds, 1);
        await _pixel(t, b, const Offset(32, 40));
        expect(t.drawableBuilds, 2);
        await _pixel(t, a, const Offset(32, 40));
        expect(t.drawableBuilds, 2, reason: 'the first set is still kept');
      },
    );

    test('settings clones share the parse and its drawables', () async {
      final parsed = (await KLottieThumb.decode(_vinyl()))!;
      final one = parsed.configured(
        size: const Size(30, 30),
        recolor: const {'label': _label},
      );
      final two = parsed.configured(
        size: const Size(20, 20),
        recolor: const {'label': _label},
      );
      const c = {'label': Color(0xFFFF0000)};
      await _pixel(one, c, const Offset(32, 40));
      await _pixel(two, c, const Offset(32, 40));
      expect(parsed.drawableBuilds, 1);
    });

    test(
      'names outside the thumb recolor and unresolved names are ignored',
      () async {
        final t = await _thumb();
        await _pixel(t, const {
          'other': Color(0xFF123456),
        }, const Offset(32, 40));
        await _pixel(t, const {}, const Offset(32, 40));
        expect(t.drawableBuilds, 1, reason: 'both are the same empty set');
      },
    );

    test('only the oldest of more than four colour sets is dropped', () async {
      final t = await _thumb();
      for (var i = 0; i < 6; i++) {
        await _pixel(t, {
          'label': Color(0xFF000000 | (i + 1)),
        }, const Offset(32, 40));
      }
      expect(t.drawableBuilds, 6);
      await _pixel(t, {'label': const Color(0xFF000006)}, const Offset(32, 40));
      expect(t.drawableBuilds, 6, reason: 'the newest is kept');
    });
  });

  group('overlay', () {
    test('the painter hands the resolved recolor to the thumb', () async {
      final t = await _thumb();
      final seen = <Map<String, Color>>[];
      final spy = _SpyThumb(t, seen);
      final painter = SkinOverlayPainter(
        skin: KSeekSkin(thumb: spy),
        thumbTint: null,
        emitterTint: null,
        thumbRecolor: const {'label': Color(0xFF0000FF)},
        progress: 0.5,
        inset: 0,
        playing: true,
        motion: true,
        showThumb: true,
        particles: SkinParticles(),
      );
      painter.paint(Canvas(ui.PictureRecorder()), const Size(300, 72));
      expect(seen.single, {'label': const Color(0xFF0000FF)});
    });

    test('a new recolor map repaints, an equal one does not', () async {
      final t = await _thumb();
      // Same skin and particles in both: only the recolor differs.
      final skin = KSeekSkin(thumb: t);
      final particles = SkinParticles();
      SkinOverlayPainter with_(Map<String, Color> r) => SkinOverlayPainter(
        skin: skin,
        thumbTint: null,
        emitterTint: null,
        thumbRecolor: r,
        progress: 0.5,
        inset: 0,
        playing: true,
        motion: true,
        showThumb: true,
        particles: particles,
      );
      expect(
        with_({'label': const Color(0xFF000001)})
            .shouldRepaint(with_({'label': const Color(0xFF000002)})),
        isTrue,
      );
      expect(
        with_({'label': const Color(0xFF000001)})
            .shouldRepaint(with_({'label': const Color(0xFF000001)})),
        isFalse,
      );
    });
  });
}

/// Delegates to a real thumb and records the recolor colours of each paint.
class _SpyThumb implements KSkinThumb {
  _SpyThumb(this.inner, this.seen);

  final KLottieThumb inner;
  final List<Map<String, Color>> seen;

  @override
  Size get size => inner.size;
  @override
  Offset get anchor => inner.anchor;
  @override
  bool get animated => inner.animated;
  @override
  KSkinMotion? get bob => inner.bob;
  @override
  KSkinMotion? get sway => inner.sway;
  @override
  KSkinMotion? get bounce => inner.bounce;
  @override
  double get pulse => inner.pulse;
  @override
  KSkinMotion? get bounce => inner.bounce;
  @override
  double get pulse => inner.pulse;
  @override
  KSkinColor? get tint => null;
  @override
  Map<String, KSkinColor> get recolor => inner.recolor;

  @override
  void paint(
    Canvas canvas,
    Rect dst, {
    required double time,
    required bool playing,
    required bool motion,
    Color? tint,
    Map<String, Color> recolorColours = const {},
  }) => seen.add(recolorColours);
}
