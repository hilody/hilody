import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support_skin_images.dart';

const _page = KSeekColors(a: Color(0xFF111111), b: Color(0xFF222222));
const _hex = Color(0xFFFF00AA);
const _hex2 = Color(0xFF00FFAA);
const _p = KSkinRoleColor(KSkinRole.primary);
const _s = KSkinRoleColor(KSkinRole.secondary);
const _t = KSkinRoleColor(KSkinRole.tertiary);
const _os = KSkinRoleColor(KSkinRole.onSurface);
const _osv = KSkinRoleColor(KSkinRole.onSurfaceVariant);

class _Thumb implements KSkinThumb {
  _Thumb(this.tint, {this.recolor = const {}});
  @override
  final KSkinColor? tint;
  @override
  final Map<String, KSkinColor> recolor;
  @override
  Size get size => const Size(10, 10);
  @override
  Offset get anchor => const Offset(0.5, 0.5);
  @override
  bool get animated => false;
  @override
  KSkinMotion? get bob => null;
  @override
  KSkinMotion? get sway => null;
  @override
  KSkinMotion? get bounce => null;
  @override
  double get pulse => 0;
  @override
  (double, double) get grow => (1, 1);
  @override
  void paint(
    Canvas canvas,
    Rect dst, {
    required double time,
    required bool playing,
    required bool motion,
    Color? tint,
    Map<String, Color> recolorColours = const {},
  }) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final app = ColorScheme.fromSeed(seedColor: const Color(0xFF3366CC));
  late KSkinEmitter emitter;

  setUp(() async {
    emitter = KSkinEmitter(
      image: await skinTestImage(2, 2),
      size: const Size(8, 8),
      tint: _t,
    );
  });

  KResolvedSkinColours resolve(
    KSeekSkin skin, {
    required bool own,
    bool mine = false,
  }) => resolveSkinColours(
    skin,
    app,
    _page,
    source: own
        ? KSkinColourSource.plugin
        : mine
        ? KSkinColourSource.mine
        : KSkinColourSource.page,
  );

  group('own colours (Của plugin)', () {
    test(
      'track A / B are the plugin colours: hex fixed, role from the app',
      () {
        final r = resolve(
          const KSeekSkin(primary: KSkinFixedColor(_hex), secondary: _s),
          own: true,
        );
        expect(r.track.a, _hex);
        expect(r.track.b, app.secondary);
      },
    );

    test('a missing secondary falls back to the app tertiary', () {
      final r = resolve(
        const KSeekSkin(primary: KSkinFixedColor(_hex)),
        own: true,
      );
      expect(r.track.b, app.tertiary);
    });

    test('tint roles: primary = colors.primary, secondary / tertiary = '
        'colors.secondary (else primary), hex fixed, on* from the app', () {
      final skin = KSeekSkin(
        primary: const KSkinFixedColor(_hex),
        secondary: const KSkinFixedColor(_hex2),
        thumb: _Thumb(_p, recolor: {'a': _s, 'b': _t, 'c': _os, 'd': _osv}),
        emitter: emitter,
      );
      final r = resolve(skin, own: true);
      expect(r.thumbTint, _hex);
      expect(r.emitterTint, _hex2);
      expect(r.recolor['a'], _hex2);
      expect(r.recolor['b'], _hex2);
      expect(r.recolor['c'], app.onSurface);
      expect(r.recolor['d'], app.onSurfaceVariant);

      final onlyPrimary = resolve(
        KSeekSkin(primary: const KSkinFixedColor(_hex), emitter: emitter),
        own: true,
      );
      expect(onlyPrimary.emitterTint, _hex);
    });

    test('a #hex tint stays fixed', () {
      final r = resolve(
        KSeekSkin(
          primary: const KSkinFixedColor(_hex),
          thumb: _Thumb(const KSkinFixedColor(_hex2)),
        ),
        own: true,
      );
      expect(r.thumbTint, _hex2);
    });
  });

  group('not own (Màu của tôi / no colours / only roles)', () {
    test('the track is the page colours', () {
      expect(resolve(const KSeekSkin(), own: false).track, _page);
    });

    test('roles follow the page, on* the app', () {
      final r = resolve(
        KSeekSkin(
          thumb: _Thumb(_p, recolor: {'a': _s, 'b': _t, 'c': _os, 'd': _osv}),
          emitter: emitter,
        ),
        own: false,
      );
      expect(r.thumbTint, _page.a);
      expect(r.emitterTint, _page.b);
      expect(r.recolor['a'], _page.b);
      expect(r.recolor['c'], app.onSurface);
      expect(r.recolor['d'], app.onSurfaceVariant);
    });

    test('no colours: a #hex tint stays fixed; "mine": it takes page A', () {
      final skin = KSeekSkin(thumb: _Thumb(const KSkinFixedColor(_hex)));
      expect(resolve(skin, own: false).thumbTint, _hex);
      expect(resolve(skin, own: false, mine: true).thumbTint, _page.a);
    });

    test('a cover change recolours role tints, not #hex tints', () {
      final skin = KSeekSkin(
        thumb: _Thumb(_p),
        emitter: KSkinEmitter(
          image: emitter.image,
          size: emitter.size,
          tint: const KSkinFixedColor(_hex),
        ),
      );
      const other = KSeekColors(a: Color(0xFF00AA00), b: Color(0xFF0000AA));
      final r = resolveSkinColours(
        skin,
        app,
        other,
        source: KSkinColourSource.page,
      );
      expect(r.thumbTint, other.a);
      expect(r.emitterTint, _hex);
    });

    test('untinted parts resolve to null (pixels kept)', () {
      final r = resolve(KSeekSkin(thumb: _Thumb(null)), own: false);
      expect(r.thumbTint, isNull);
      expect(r.emitterTint, isNull);
    });
  });

  group('limits', () {
    test('baseline shift is (baseline - 0.5) x band height, in the caps', () {
      expect(const KSeekSkin(baseline: 0.8).baselineShift, closeTo(21.6, 1e-9));
      expect(const KSeekSkin().baselineShift, 0);
      expect(const KSeekSkin(baseline: 0.1).safeBaseline, 0.2);
      expect(const KSeekSkin(baseline: 1.4).safeBaseline, 0.9);
      expect(
        const KSeekSkin(baseline: 0.9).baselineShift,
        closeTo(0.4 * seekBandHeight, 1e-9),
      );
    });

    test('glow is capped at 16 and its sigma is half', () {
      expect(const KSeekSkin(glow: 40).safeGlow, 16);
      expect(const KSeekSkin(glow: 8).glowSigma, 4);
      expect(const KSeekSkin().glowSigma, 0);
    });

    test('particle sizes are capped to 64 x band height and at least 4', () {
      expect(capSkinSize(const Size(200, 200)), const Size(64, 72));
      expect(capSkinSize(const Size(64, 72)), const Size(64, 72));
      expect(capSkinSize(const Size(1, 1)), const Size(4, 4));
    });

    test('thumb sizes are capped to 32 x 32 keeping aspect and at least 4', () {
      expect(capSkinThumbSize(const Size(200, 200)), const Size(32, 32));
      expect(capSkinThumbSize(const Size(36, 18)), const Size(32, 16));
      expect(capSkinThumbSize(const Size(18, 36)), const Size(16, 32));
      final car = capSkinThumbSize(const Size(36, 22));
      expect(car.width, 32);
      expect(car.height, closeTo(22 * 32 / 36, 1e-9));
      expect(capSkinThumbSize(const Size(32, 24)), const Size(32, 24));
      expect(capSkinThumbSize(const Size(1, 500)), const Size(4, 32));
      expect(capSkinThumbSize(const Size(1, 1)), const Size(4, 4));
    });

    test(
      'sprite frames: running loops, paused / reduced motion shows one',
      () async {
        final t = KSpriteThumb(
          image: await skinTestImage(8, 2),
          size: const Size(8, 8),
          frames: 4,
          fps: 10,
          pausedFrame: 2,
        );
        expect(t.frameAt(time: 0.25, running: true), 2);
        expect(t.frameAt(time: 0.45, running: true), 0);
        expect(t.frameAt(time: 0.25, running: false), 2);
        final big = KSpriteThumb(
          image: t.image,
          size: const Size(8, 8),
          frames: 500,
          fps: 99,
          pausedFrame: 900,
        );
        expect(big.frames, 64);
        expect(big.fps, 30);
        expect(big.frameAt(time: 0, running: false), 63);
      },
    );

    test('sprite loop: playing stays in the range, paused does not', () async {
      final image = await skinTestImage(8, 2);
      KSpriteThumb thumb((int, int) loop) => KSpriteThumb(
        image: image,
        size: const Size(8, 8),
        frames: 4,
        fps: 10,
        loop: loop,
      );
      final t = thumb((1, 3));
      expect(
        [for (var i = 0; i < 7; i++) t.frameAt(time: i / 10, running: true)],
        [1, 2, 3, 1, 2, 3, 1],
      );
      expect(t.frameAt(time: 0.25, running: false), 0);
      for (final bad in [(-1, 2), (2, 1), (1, 4)]) {
        expect(thumb(bad).loop, isNull, reason: '$bad');
      }
    });
  });
}
