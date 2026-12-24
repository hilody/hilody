import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody_ui/src/widgets/media/seek_clock.dart';
import 'package:hilody_ui/src/widgets/media/skin_overlay_painter.dart';
import 'package:hilody_ui/src/widgets/media/skin_particles.dart';
import 'package:material_ui/material_ui.dart';

import 'support_skin_images.dart';

/// Records the image draws of a painter.
class _Canvas implements Canvas {
  final List<Rect> dsts = [];
  final List<Color?> tints = [];
  final List<double> alphas = [];
  int saves = 0;

  @override
  void drawImageRect(ui.Image image, Rect src, Rect dst, Paint paint) {
    dsts.add(dst);
    alphas.add(paint.color.a);
    tints.add((paint.colorFilter == null) ? null : const Color(0x01000000));
  }

  @override
  void save() => saves++;

  @override
  void restore() => saves--;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

const _band = Size(300, 72);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ui.Image image;

  setUp(() async {
    image = await skinTestImage(8, 8);
  });

  SkinOverlayPainter painter(
    KSeekSkin skin, {
    double progress = 0.5,
    double inset = 0,
    bool playing = true,
    bool motion = true,
    bool showThumb = true,
    SkinParticles? particles,
    SeekClock? clock,
  }) => SkinOverlayPainter(
    skin: skin,
    thumbTint: null,
    emitterTint: null,
    progress: progress,
    inset: inset,
    playing: playing,
    motion: motion,
    showThumb: showThumb,
    particles: particles ?? SkinParticles(),
    clock: clock,
  );

  KSpriteThumb sprite(Size size, {Offset anchor = const Offset(0.5, 0.5)}) =>
      KSpriteThumb(image: image, size: size, anchor: anchor);

  test('thumb sits at the head: anchored, capped to 32 x 32, in the box', () {
    for (final p in [0.0, 0.5, 1.0]) {
      final r = painter(
        KSeekSkin(thumb: sprite(const Size(500, 500))),
        progress: p,
        inset: 6,
      ).thumbRect(_band)!;
      expect(r.size, const Size(32, 32));
      final head = 6 + (300 - 12) * p;
      expect(r.left + 0.5 * r.width, closeTo(head, 1e-9));
      expect(r.top, closeTo(20, 1e-9)); // centred on the 72 band
      expect(r.bottom, closeTo(52, 1e-9));
    }
    final clamped = painter(
      KSeekSkin(thumb: sprite(const Size(36, 18))),
      progress: 0.5,
      inset: 6,
    ).thumbRect(_band)!;
    expect(clamped.size, const Size(32, 16));
  });

  test('an unturned thumb is painted on an untouched canvas', () {
    final canvas = TestRecordingCanvas();
    painter(KSeekSkin(thumb: sprite(const Size(16, 16)))).paint(canvas, _band);
    final calls = canvas.invocations.map((i) => i.invocation.memberName);
    expect(calls, isNot(contains(#translate)));
    expect(calls, isNot(contains(#rotate)));
  });

  test('anchor [0.5, 0.95] puts the feet on the centre line', () {
    final r = painter(
      KSeekSkin(
        thumb: sprite(const Size(32, 32), anchor: const Offset(0.5, 0.95)),
      ),
    ).thumbRect(_band)!;
    expect(r.top + 0.95 * r.height, closeTo(36, 1e-9));
  });

  test('draws the thumb once, nothing for a bar with no duration', () {
    final skin = KSeekSkin(thumb: sprite(const Size(16, 16)));
    final c = _Canvas();
    painter(skin).paint(c, _band);
    expect(c.dsts.length, 1);
    final none = _Canvas();
    painter(skin, showThumb: false).paint(none, _band);
    expect(none.dsts, isEmpty);
  });

  testWidgets('particles: capped at 60, inside the box at max size, stopped '
      'by reduced motion', (tester) async {
    final skin = KSeekSkin(
      emitter: KSkinEmitter(
        image: image,
        size: const Size(500, 500),
        rate: 1000,
        life: const (3, 3),
        velocityX: const (-1, 1),
        velocityY: const (-1, 1),
      ),
    );
    final pool = SkinParticles();
    final clock = SeekClock(tester);
    addTearDown(clock.dispose);
    for (var i = 0; i < 400; i++) {
      clock.time += 0.05;
      painter(skin, particles: pool, clock: clock).paint(_Canvas(), _band);
    }
    expect(pool.count, lessThanOrEqualTo(60));
    final c = _Canvas();
    painter(skin, particles: pool, clock: clock).paint(c, _band);
    expect(c.dsts.length, pool.count);
    for (final d in c.dsts) {
      expect(d.size, const Size(64, 72));
    }
    // Reduced motion / animate:false: the pool is emptied, nothing is drawn.
    final still = _Canvas();
    painter(
      skin,
      particles: pool,
      clock: clock,
      motion: false,
    ).paint(still, _band);
    expect(pool.count, 0);
    expect(still.dsts, isEmpty);
  });

  testWidgets('pausing fades the particles with the energy and empties the '
      'pool at 0', (tester) async {
    final skin = KSeekSkin(
      emitter: KSkinEmitter(
        image: image,
        size: const Size(8, 8),
        rate: 20,
        life: const (3, 3),
        fade: false,
      ),
    );
    final pool = SkinParticles();
    final clock = SeekClock(tester)
      ..configure(target: 1, usesTime: false, instant: true);
    addTearDown(clock.dispose);
    for (var i = 0; i < 30; i++) {
      clock.time += 0.05;
      painter(skin, particles: pool, clock: clock).paint(_Canvas(), _band);
    }
    expect(pool.count, greaterThan(0));
    final alive = pool.count;

    clock.energy = 0.5;
    clock.time += 0.2; // frames pass while paused; a life is 3 s
    final half = _Canvas();
    painter(
      skin,
      particles: pool,
      clock: clock,
      playing: false,
    ).paint(half, _band);
    expect(pool.count, alive); // none dropped while paused, none died yet
    expect(half.alphas, isNotEmpty);
    expect(half.alphas.every((a) => (a - 0.5).abs() < 1e-3), isTrue);

    clock.energy = 0;
    final none = _Canvas();
    painter(
      skin,
      particles: pool,
      clock: clock,
      playing: false,
    ).paint(none, _band);
    expect(pool.count, 0);
    expect(none.dsts, isEmpty);
  });
}
