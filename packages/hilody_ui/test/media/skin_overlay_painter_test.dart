import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody_ui/src/widgets/media/seek_clock.dart';
import 'package:hilody_ui/src/widgets/media/skin_loudness.dart';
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

  /// The canvas moves of one paint, at [time] of a clock with [energy].
  List<(Symbol, List<Object?>)> moves(
    WidgetTester tester,
    KSpriteThumb thumb, {
    required double time,
    double energy = 1,
    bool motion = true,
    double turn = 0,
    double slope = 0,
    Offset? head,
    double? loudness,
  }) {
    final clock = SeekClock(tester)
      ..time = time
      ..energy = energy;
    addTearDown(clock.dispose);
    final canvas = TestRecordingCanvas();
    SkinOverlayPainter(
      skin: KSeekSkin(thumb: thumb),
      thumbTint: null,
      emitterTint: null,
      progress: 0.5,
      inset: 0,
      playing: true,
      motion: motion,
      showThumb: true,
      particles: SkinParticles(),
      clock: clock,
      turn: turn,
      slope: slope,
      head: head,
      loudness: loudness,
    ).paint(canvas, _band);
    return [
      for (final c in canvas.invocations)
        if (c.invocation.memberName == #translate ||
            c.invocation.memberName == #rotate ||
            c.invocation.memberName == #scale)
          (c.invocation.memberName, c.invocation.positionalArguments),
    ];
  }

  KSpriteThumb moving({
    KSkinMotion? bob,
    KSkinMotion? sway,
    KSkinMotion? bounce,
    double pulse = 0,
    Offset? anchor,
  }) => KSpriteThumb(
    image: image,
    bounce: bounce,
    pulse: pulse,
    size: const Size(16, 16),
    anchor: anchor ?? const Offset(0.5, 0.5),
    bob: bob,
    sway: sway,
  );

  test('loudness rises faster than it falls, on the clock it is given', () {
    final music = SkinLoudness()..advance(0, 0);
    music.advance(0.1, 1);
    expect(music.level, closeTo(1 - math.exp(-1), 1e-9));
    final up = music.level;
    music.advance(0.2, 0);
    expect(music.level, closeTo(up * math.exp(-0.25), 1e-9));
  });

  test('a waveform that arrives late eases in, a lost one eases out', () {
    final music = SkinLoudness()..advance(0, null);
    expect(music.weight, 0);
    music.advance(0.05, 0.8);
    expect(music.level, 0.8);
    expect(music.weight, inExclusiveRange(0, 1));
    final arrived = music.weight;
    music.advance(0.1, null);
    expect(music.level, 0.8);
    expect(music.weight, inExclusiveRange(0, arrived));
  });

  test('the first call and a frozen picture go straight to the loudness', () {
    final music = SkinLoudness()..advance(3, 0.5);
    expect((music.level, music.weight), (0.5, 1.0));
    music.advance(3, null, snap: true);
    expect(music.weight, 0);
    music.advance(3, 1, snap: true);
    expect((music.level, music.weight), (1.0, 1.0));
  });

  testWidgets('bob reaches its dp each side and no further', (tester) async {
    final thumb = moving(bob: (amount: 2.5, seconds: 2));
    var low = 0.0;
    var high = 0.0;
    for (var t = 0.0; t <= 4; t += 0.05) {
      for (final (_, args) in moves(tester, thumb, time: t)) {
        expect(args[0], 0.0);
        low = math.min(low, args[1]! as double);
        high = math.max(high, args[1]! as double);
      }
    }
    expect(low, closeTo(-2.5, 1e-9));
    expect(high, closeTo(2.5, 1e-9));
    // A quarter of the cycle is the top; half the energy, half the way.
    final half = moves(tester, thumb, time: 0.5, energy: 0.5);
    expect(half.single.$2[1], closeTo(-1.25, 1e-9));
  });

  testWidgets('a hop goes up only, at its own pace, as high as it is loud', (
    tester,
  ) async {
    final thumb = moving(bounce: (amount: 4, seconds: 0.4));
    double dy(double time, {double? loudness = 0.5, double slope = 0}) {
      final calls = moves(
        tester,
        thumb,
        time: time,
        loudness: loudness,
        slope: slope,
      );
      if (calls.isEmpty) return 0;
      expect(calls.single.$2[0], 0.0);
      return calls.single.$2[1]! as double;
    }

    expect(dy(0.2), closeTo(-2, 1e-9));
    expect(dy(0.4), closeTo(0, 1e-9));
    expect(dy(0.6), closeTo(-2, 1e-9));
    for (var t = 0.0; t <= 0.8; t += 0.03) {
      expect(dy(t), lessThanOrEqualTo(0));
    }
    expect(dy(0.2, loudness: 1), closeTo(-4, 1e-9));
    expect(dy(0.2, loudness: null), 0);
    // Straight up, not across a bent track.
    expect(dy(0.2, slope: math.pi / 6), closeTo(-2, 1e-9));
    expect(moves(tester, thumb, time: 0.2, loudness: 1, energy: 0), isEmpty);
    expect(
      moves(tester, thumb, time: 0.2, loudness: 1, motion: false),
      isEmpty,
    );
  });

  testWidgets('a hop adds to a bob and is held to its limit', (tester) async {
    final both = moves(
      tester,
      moving(bob: (amount: 2, seconds: 2), bounce: (amount: 99, seconds: 1)),
      time: 0.5,
      loudness: 1,
    );
    expect(both.single.$2[1], closeTo(-2 - skinMaxBounce, 1e-9));
    expect(capSkinBounce((amount: 2, seconds: 0.1))!.seconds, 0.3);
    expect(capSkinBounce((amount: 2, seconds: 5))!.seconds, 1);
  });

  testWidgets('a pulse is full size on the loudest beat, never larger, about '
      'the anchor', (tester) async {
    final thumb = moving(pulse: 0.3, anchor: const Offset(0.1, 0.9));
    double scale(double time, double? loudness) {
      final calls = moves(tester, thumb, time: time, loudness: loudness);
      if (calls.isEmpty) return 1;
      expect(calls.map((c) => c.$1), [#translate, #scale, #translate]);
      expect(calls.first.$2, [150.0, 36.0]);
      expect(calls.last.$2, [-150.0, -36.0]);
      return calls[1].$2[0]! as double;
    }

    // sin(7.5 t) is 1 here.
    const beat = math.pi / 15;
    expect(scale(beat, 1), closeTo(1, 1e-9));
    expect(scale(1, 0), closeTo(0.7, 1e-9));
    expect(scale(1, null), 1);
    for (var t = 0.0; t <= 2; t += 0.02) {
      expect(scale(t, 1), inInclusiveRange(0.7, 1));
    }
    expect(moves(tester, thumb, time: 1, loudness: 0, energy: 0), isEmpty);
    expect(moves(tester, thumb, time: 1, loudness: 0, motion: false), isEmpty);
    final asked = moves(tester, moving(pulse: 5), time: 1, loudness: 0);
    expect(asked[1].$2[0], closeTo(1 - skinMaxPulse, 1e-9));
  });

  testWidgets('grow scales the thumb by the position about its anchor, moving '
      'or not', (tester) async {
    final image8 = image;
    KSpriteThumb growing({double pulse = 0, (double, double)? grow}) =>
        KSpriteThumb(
          image: image8,
          size: const Size(16, 16),
          anchor: const Offset(0.5, 1),
          pulse: pulse,
          grow: grow ?? (0.375, 1),
        );
    // The drawn box after the moves of one paint.
    Rect drawn(
      KSpriteThumb thumb,
      double progress, {
      bool motion = true,
      bool playing = true,
      double? loudness,
    }) {
      final canvas = TestRecordingCanvas();
      SkinOverlayPainter(
        skin: KSeekSkin(thumb: thumb),
        thumbTint: null,
        emitterTint: null,
        progress: progress,
        inset: 0,
        playing: playing,
        motion: motion,
        showThumb: true,
        particles: SkinParticles(),
        clock: null,
        loudness: loudness,
      ).paint(canvas, _band);
      var matrix = Matrix4.identity();
      for (final c in canvas.invocations) {
        final a = c.invocation.positionalArguments;
        switch (c.invocation.memberName) {
          case #translate:
            matrix = matrix
              ..translateByDouble(a[0] as double, a[1] as double, 0, 1);
          case #scale:
            matrix = matrix
              ..scaleByDouble(a[0] as double, a[0] as double, 1, 1);
          case #drawImageRect:
            return MatrixUtils.transformRect(matrix, a[2] as Rect);
        }
      }
      fail('no thumb drawn');
    }

    for (final (p, side) in [(0.0, 6.0), (0.5, 11.0), (1.0, 16.0)]) {
      for (final (motion, playing) in [
        (true, true),
        (true, false),
        (false, true),
      ]) {
        final r = drawn(growing(), p, motion: motion, playing: playing);
        final why = 'at $p, motion $motion, playing $playing';
        expect(r.width, closeTo(side, 1e-9), reason: why);
        expect(r.height, closeTo(side, 1e-9), reason: why);
        // The anchor is at the bottom middle: it does not move.
        expect(r.bottomCenter.dx, closeTo(300 * p, 1e-9), reason: why);
        expect(r.bottomCenter.dy, closeTo(36, 1e-9), reason: why);
      }
    }
    // Never above the declared size, and a broken value is full size.
    for (final grow in [(3.0, 3.0), (double.nan, double.nan)]) {
      expect(drawn(growing(grow: grow), 0.5).width, closeTo(16, 1e-9));
    }
    // Times the pulse: a quiet part takes its share of the grown size.
    final quiet = drawn(growing(pulse: 0.25), 0.5, loudness: 0);
    expect(quiet.width, closeTo(11 * 0.75, 1e-9));
    expect(quiet.bottomCenter.dy, closeTo(36, 1e-9));
  });

  testWidgets('sway turns about the anchor, on top of the turn', (
    tester,
  ) async {
    final thumb = moving(
      sway: (amount: 6, seconds: 4),
      anchor: const Offset(0.1, 0.9),
    );
    // sin(2 pi t / 4 + 1) is 1 at this time.
    final peak = (math.pi / 2 - 1) * 4 / (2 * math.pi);
    final calls = moves(tester, thumb, time: peak, turn: 0.3);
    expect(calls.map((c) => c.$1), [#translate, #rotate, #translate]);
    // The head is where the anchor of the thumb sits.
    expect(calls[0].$2, [150.0, 36.0]);
    expect(calls[1].$2[0], closeTo(0.3 + 6 * math.pi / 180, 1e-9));
    expect(calls[2].$2, [-150.0, -36.0]);
  });

  testWidgets('on a sloped track the bob moves across it', (tester) async {
    final thumb = moving(bob: (amount: 4, seconds: 2));
    final calls = moves(
      tester,
      thumb,
      time: 0.5,
      slope: math.pi / 6,
      head: const Offset(90, 40),
    );
    expect(calls.single.$2[0], closeTo(4 * 0.5, 1e-9));
    expect(calls.single.$2[1], closeTo(-4 * math.cos(math.pi / 6), 1e-9));
  });

  testWidgets('settled, reduced motion and no keys: the thumb is at rest', (
    tester,
  ) async {
    final thumb = moving(
      bob: (amount: 4, seconds: 2),
      sway: (amount: 9, seconds: 2),
    );
    expect(moves(tester, thumb, time: 0.5, energy: 0), isEmpty);
    expect(moves(tester, thumb, time: 0.5, motion: false), isEmpty);
    expect(moves(tester, moving(), time: 0.5), isEmpty);
  });

  testWidgets('a thumb that asks for too much bob is held to the limit', (
    tester,
  ) async {
    final calls = moves(
      tester,
      moving(bob: (amount: 99, seconds: 2)),
      time: 0.5,
    );
    expect(calls.single.$2[1], closeTo(-skinMaxBob, 1e-9));
  });

  test('motion is held to the limits again, a broken one is still', () {
    expect(capSkinMotion((amount: 99, seconds: 0), skinMaxBob), (
      amount: 6.0,
      seconds: 1.0,
    ));
    expect(capSkinMotion((amount: 2, seconds: 99), skinMaxSway), (
      amount: 2.0,
      seconds: 8.0,
    ));
    for (final bad in <KSkinMotion?>[
      null,
      (amount: 0, seconds: 2),
      (amount: -1, seconds: 2),
      (amount: double.nan, seconds: 2),
      (amount: double.infinity, seconds: 2),
      (amount: 2, seconds: double.nan),
    ]) {
      expect(capSkinMotion(bad, skinMaxBob), isNull, reason: '$bad');
    }
  });

  test(
    'particles drop from the resting position, not from a bobbing thumb',
    () {
      List<double> dropped(KSkinMotion? bob) {
        final pool = SkinParticles();
        painter(
          KSeekSkin(
            thumb: moving(bob: bob),
            emitter: KSkinEmitter(
              image: image,
              size: const Size(6, 6),
              rate: 20,
            ),
          ),
          particles: pool,
          clock: SeekClock.frozen(3.3),
        ).paint(_Canvas(), _band);
        expect(pool.count, greaterThan(0));
        return pool.data.toList();
      }

      expect(dropped((amount: 6, seconds: 2)), dropped(null));
    },
  );

  testWidgets('following particles come 0.4 to 2 times as often, still at most '
      '20 a second', (tester) async {
    List<double> dropped(
      double rate, {
      bool follow = false,
      double? loudness,
      required bool frozen,
    }) {
      final pool = SkinParticles();
      final skin = KSeekSkin(
        emitter: KSkinEmitter(
          image: image,
          size: const Size(6, 6),
          rate: rate,
          followMusic: follow,
        ),
      );
      final clock = frozen
          ? SeekClock.frozen(3)
          : (SeekClock(tester)..energy = 1);
      addTearDown(clock.dispose);
      // One display frame a step: at 0.05 s a rate of 20 already drops one
      // every time, and going over the cap would look the same.
      for (var i = 0; i < (frozen ? 1 : 240); i++) {
        if (!frozen) clock.time += 1 / 60;
        SkinOverlayPainter(
          skin: skin,
          thumbTint: null,
          emitterTint: null,
          progress: 0.5,
          inset: 0,
          playing: true,
          motion: true,
          showThumb: true,
          particles: pool,
          clock: clock,
          loudness: loudness,
        ).paint(_Canvas(), _band);
      }
      return pool.data.toList();
    }

    for (final frozen in [true, false]) {
      List<double> plain(double rate) => dropped(rate, frozen: frozen);
      List<double> following(double rate, double? loudness) =>
          dropped(rate, follow: true, loudness: loudness, frozen: frozen);
      expect(following(5, 0), plain(2), reason: 'frozen $frozen');
      expect(following(5, 1), plain(10), reason: 'frozen $frozen');
      expect(following(5, null), plain(5), reason: 'frozen $frozen');
      expect(following(19, 1), plain(20), reason: 'frozen $frozen');
      expect(plain(10), isNot(plain(5)));
    }
    // Without the key the loudness changes nothing.
    expect(dropped(5, loudness: 1, frozen: true), dropped(5, frozen: true));
  });

  testWidgets('a frozen picture is warmed up again when the loudness changes '
      'its rate', (tester) async {
    final skin = KSeekSkin(
      emitter: KSkinEmitter(
        image: image,
        size: const Size(6, 6),
        rate: 5,
        followMusic: true,
      ),
    );
    final clock = SeekClock.frozen(3);
    addTearDown(clock.dispose);
    List<double> dropped(SkinParticles pool, double loudness) {
      SkinOverlayPainter(
        skin: skin,
        thumbTint: null,
        emitterTint: null,
        progress: 0.5,
        inset: 0,
        playing: true,
        motion: true,
        showThumb: true,
        particles: pool,
        clock: clock,
        loudness: loudness,
      ).paint(_Canvas(), _band);
      return pool.data.toList();
    }

    final pool = SkinParticles();
    dropped(pool, 0);
    expect(dropped(pool, 1), dropped(SkinParticles(), 1));
  });

  testWidgets('a frozen picture hops at once, a late waveform from nothing', (
    tester,
  ) async {
    final skin = KSeekSkin(thumb: moving(bounce: (amount: 4, seconds: 0.4)));
    // The top of a hop.
    List<Object?> hop(SeekClock clock) {
      addTearDown(clock.dispose);
      final music = SkinLoudness()..advance(0.2, null);
      final canvas = TestRecordingCanvas();
      SkinOverlayPainter(
        skin: skin,
        thumbTint: null,
        emitterTint: null,
        progress: 0.5,
        inset: 0,
        playing: true,
        motion: true,
        showThumb: true,
        particles: SkinParticles(),
        clock: clock,
        loudness: 1,
        music: music,
      ).paint(canvas, _band);
      return [
        for (final c in canvas.invocations)
          if (c.invocation.memberName == #translate)
            c.invocation.positionalArguments,
      ];
    }

    expect(hop(SeekClock.frozen(0.2)), [
      [0.0, -4.0],
    ]);
    // Playing, at full energy: the waveform has had no time to ease in.
    expect(
      hop(
        SeekClock(tester)
          ..time = 0.2
          ..energy = 1,
      ),
      isEmpty,
    );
  });

  test('a new loudness repaints', () {
    final skin = KSeekSkin(thumb: moving(pulse: 0.3));
    final particles = SkinParticles();
    SkinOverlayPainter at(double loudness) => SkinOverlayPainter(
      skin: skin,
      thumbTint: null,
      emitterTint: null,
      progress: 0.5,
      inset: 0,
      playing: false,
      motion: true,
      showThumb: true,
      particles: particles,
      loudness: loudness,
    );
    expect(at(0.5).shouldRepaint(at(0.5)), isFalse);
    expect(at(1).shouldRepaint(at(0.5)), isTrue);
  });

  group('particles along the bar', () {
    /// Where each particle was born: they barely move and live 3 s.
    List<Offset> born({
      required bool overBar,
      double vy = 20,
      (double, double)? vyRange,
      bool live = false,
      double baseline = 0.5,
      double progress = 0.5,
      Offset? head,
      double width = 300,
      double rate = 20,
      SkinParticles? pool,
      KSkinEmitter? emitter,
    }) {
      final particles = pool ?? SkinParticles();
      final clock = live
          ? (SeekClock(const TestVSync())..energy = 1)
          : SeekClock.frozen(3);
      final painter = SkinOverlayPainter(
        skin: KSeekSkin(
          baseline: baseline,
          emitter:
              emitter ??
              KSkinEmitter(
                image: image,
                size: const Size(6, 6),
                rate: rate,
                life: const (3, 3),
                velocityX: const (0, 0),
                velocityY: vyRange ?? (vy * 1e-9, vy * 1e-9),
                overBar: overBar,
              ),
        ),
        thumbTint: null,
        emitterTint: null,
        progress: progress,
        inset: 6,
        playing: true,
        motion: true,
        showThumb: true,
        particles: particles,
        clock: clock,
        head: head,
      );
      // A live clock steps the particles once per display frame.
      for (var i = 0; i < (live ? 170 : 1); i++) {
        if (live) clock.time += 1 / 60;
        painter.paint(_Canvas(), Size(width, 72));
      }
      clock.dispose();
      return [
        for (var i = 0; i < particles.count; i++)
          Offset(
            particles.data[i * skinParticleStride],
            particles.data[i * skinParticleStride + 1],
          ),
      ];
    }

    test('appear across the width inside the inset, at the edge they fly in '
        'from, wherever the baseline is', () {
      for (final baseline in [0.2, 0.5, 0.86]) {
        final shift = (baseline - 0.5) * 72;
        for (final (vy, edge) in [(20.0, 0.0), (0.0, 0.0), (-20.0, 72.0)]) {
          final at = born(overBar: true, vy: vy, baseline: baseline);
          expect(at.length, greaterThan(30));
          for (final p in at) {
            expect(p.dx, inInclusiveRange(6, 294));
            // In the box of the painter, before the layer shifts it.
            expect(p.dy, closeTo(edge - shift, 1e-4), reason: '$vy $baseline');
          }
          expect(at.map((p) => p.dx).reduce(math.min), lessThan(40));
          expect(at.map((p) => p.dx).reduce(math.max), greaterThan(260));
        }
      }
    });

    test('spread across the width while the song plays too', () {
      final at = born(overBar: true, live: true);
      expect(at.length, greaterThan(30));
      expect(at.map((p) => p.dx).reduce(math.min), lessThan(40));
      expect(at.map((p) => p.dx).reduce(math.max), greaterThan(260));
      for (final p in at) {
        expect(p.dx, inInclusiveRange(6, 294));
        expect(p.dy, closeTo(0, 1e-4));
      }
    });

    test('with speeds both ways come from the edge of the mean', () {
      for (final (range, edge) in [
        ((-3e-9, 1e-9), 72.0),
        ((-1e-9, 3e-9), 0.0),
      ]) {
        for (final p in born(overBar: true, vyRange: range)) {
          expect(p.dy, closeTo(edge, 1e-4));
        }
      }
    });

    test('keep the cap, and the same frozen picture at any position', () {
      final at = born(overBar: true, rate: 1000);
      expect(at.length, lessThanOrEqualTo(skinMaxParticles));
      expect(born(overBar: true, rate: 1000, progress: 0.9), at);
    });

    test('a wider bar warms a frozen picture up again', () {
      // One emitter, so only the width tells the two warm-ups apart.
      final emitter = KSkinEmitter(
        image: image,
        size: const Size(6, 6),
        rate: 20,
        life: const (3, 3),
        overBar: true,
      );
      final pool = SkinParticles();
      List<Offset> at(double width, SkinParticles pool) =>
          born(overBar: true, pool: pool, width: width, emitter: emitter);
      at(300, pool);
      expect(at(600, pool), at(600, SkinParticles()));
    });

    test('a bent bar drops none of them, and keeps those without the key', () {
      const head = Offset(90, 40);
      expect(born(overBar: true, head: head), isEmpty);
      expect(born(overBar: false, head: head).toSet(), {head});
    });

    test('without the key appear at the position and draw no other number', () {
      expect(born(overBar: false).toSet(), {const Offset(150, 36)});
      // One drop takes five numbers (drop, life, x and y speed, spin), and one
      // more along the bar: without the key the sequence is as it was.
      for (final (spread, numbers) in [(0.0, 5), (288.0, 6)]) {
        final pool = SkinParticles()
          ..step(
            0.05,
            KSkinEmitter(image: image, size: const Size(6, 6), rate: 20),
            spawn: true,
            x: 6,
            y: 0,
            spread: spread,
          );
        expect(pool.count, 1);
        final fresh = SkinParticles();
        for (var i = 0; i < numbers; i++) {
          fresh.nextDouble();
        }
        expect(pool.nextDouble(), fresh.nextDouble(), reason: '$spread');
      }
    });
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
