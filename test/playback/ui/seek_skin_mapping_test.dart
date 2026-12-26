import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart' show Offset, Rect, Size;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_spec.dart' as spec;
import 'package:hilody/src/playback/domain/seek_bar_style.dart';
import 'package:hilody/src/playback/domain/seek_paint.dart';
import 'package:hilody/src/playback/domain/seek_style_draw.dart';
import 'package:hilody/src/playback/domain/seek_style_resolver.dart';
import 'package:hilody/src/playback/domain/seek_style_tuning.dart';
import 'package:hilody/src/playback/domain/skin_seek_style.dart';
import 'package:hilody/src/playback/state/seek_skin_providers.dart';
import 'package:hilody/src/playback/ui/seek_style_render.dart';
import 'package:hilody/src/playback/ui/seek_skin_mapping.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_draw_views.dart';
import 'package:hilody/src/screens/settings/ui/appearance/seek_bar_previews.dart'
    show sampleSeekLevels;
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart' show ColorScheme;

import '../support/fake_skin_codec.dart';
import '../support/seek_style_fixtures.dart';

void main() {
  test('a preview hands a flat bar the sample levels', () {
    final draw = seekStyleDrawOf(
      const DrawnBuiltin(SeekBarStyle.flat),
      SeekStyleTuning.empty,
    );
    final bar = buildSeekDrawBar(
      draw: draw,
      render: renderSeekStyle(
        draw,
        paint: SeekPaint.defaults,
        scheme: const ColorScheme.light(),
        decoded: null,
      ),
      position: Duration.zero,
      duration: const Duration(seconds: 100),
      onSeek: (_) {},
    );
    expect((bar as KFlatStyledSeekBar).levels, sampleSeekLevels);
  });

  late ui.Image image;
  late ui.Image other;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    image = await makeTestImage();
    other = await makeTestImage();
  });

  /// Where the overlay draws the thumb and the particles of [skin] in a band
  /// of [seekBandHeight], after the layer's baseline shift: the geometry the
  /// painter and the layer compute, not pixels.
  List<Rect> drawn(KSeekSkin skin, {double progress = 0.5, double w = 300}) {
    const inset = 12.0;
    final x = inset + (w - 2 * inset) * progress;
    final cy = seekBandHeight / 2 + skin.baselineShift;
    final rects = <Rect>[];
    final thumb = skin.thumb;
    if (thumb != null) {
      final s = capSkinThumbSize(thumb.size);
      rects.add(
        Rect.fromLTWH(
          x - thumb.anchor.dx.clamp(0, 1) * s.width,
          cy - thumb.anchor.dy.clamp(0, 1) * s.height,
          s.width,
          s.height,
        ),
      );
    }
    final emitter = skin.emitter;
    if (emitter != null) {
      final s = capSkinSize(emitter.size);
      rects.add(
        Rect.fromCenter(
          center: Offset(x, cy),
          width: s.width,
          height: s.height,
        ),
      );
    }
    return rects;
  }

  group('every sample skin stays inside the band', () {
    for (final slug in sampleSlugs()) {
      test(slug, () {
        final style = sampleStyle(slug);
        final seekbar = style.spec!;
        final skin = skinOf(
          seekbar,
          DecodedSkin(
            thumb: seekbar.thumb is spec.SpriteThumb ? image : null,
            emitter: seekbar.emitter == null ? null : image,
          ),
        );
        const band = Rect.fromLTWH(0, 0, 300, seekBandHeight);
        for (final progress in [0.0, 0.5, 1.0]) {
          for (final r in drawn(skin, progress: progress)) {
            expect(
              r.top >= band.top - 1e-9 && r.bottom <= band.bottom + 1e-9,
              isTrue,
              reason: '$slug at $progress: $r not inside ${band.height}',
            );
          }
        }
        expect(
          skin.baseline,
          inInclusiveRange(skinBaselineMin, skinBaselineMax),
        );
        expect(skin.safeGlow, lessThanOrEqualTo(skinGlowMax));
      });
    }

    test('the band is 72', () => expect(seekBandHeight, 72));
  });

  group('mapping', () {
    test('the base skin has colours, baseline and glow but no images', () {
      final skin = skinBaseOf(sampleStyle('firefly').spec!);
      expect(skin.primary, const KSkinFixedColor(ui.Color(0xFFCCFF00)));
      expect(skin.glow, 12);
      expect(skin.thumb, isNull);
      expect(skin.emitter, isNull);
    });

    const sceneSpec = spec.SeekbarSpec(
      track: spec.SceneTrack(
        rest: 'assets/r.png',
        played: 'assets/p.png',
        tileWidth: 112,
        restTint: spec.SkinRoleColor(spec.SkinRole.secondary),
      ),
      primary: spec.SkinRgbColor(0x123456),
    );

    test('a scene waits for its two pictures, then draws them', () {
      final base = skinBaseOf(sceneSpec);
      expect(base.scene, isNull);
      expect(base.scenePending, isTrue);
      final skin = skinOf(
        sceneSpec,
        DecodedSkin(sceneRest: image, scenePlayed: other),
      );
      expect(skin.scenePending, isFalse);
      expect(skin.scene!.rest, same(image));
      expect(skin.scene!.played, same(other));
      expect(skin.scene!.tileWidth, 112);
      expect(skin.scene!.restTint, const KSkinRoleColor(KSkinRole.secondary));
      // One picture failed: the flat line, not a gap.
      final half = skinOf(sceneSpec, DecodedSkin(sceneRest: image));
      expect(half.scene, isNull);
      expect(half.scenePending, isFalse);
    });

    test('a decode that threw leaves the flat line, not a gap', () async {
      SeekStyleRender render(AsyncValue<DecodedSkin> decoded) =>
          renderSeekStyle(
            seekStyleDrawOf(
              const DrawnSkin(
                InstalledSkinSeekStyle(
                  installId: 'skin-0123456789abcdef0123456789abcdef',
                  name: 'Scene',
                  version: 1,
                  sha256: '00',
                  revision: 1,
                  spec: sceneSpec,
                ),
              ),
              SeekStyleTuning.empty,
            ),
            paint: const SeekPaint(),
            scheme: const ColorScheme.light(),
            decoded: decoded,
          );

      var fail = true;
      final provider = FutureProvider<DecodedSkin>((ref) {
        if (fail) throw StateError('decode');
        return Completer<DecodedSkin>().future;
      }, retry: (_, _) => null);
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container.listen(provider, (_, _) {}, onError: (_, _) {});
      await Future<void>.delayed(Duration.zero);

      final failed = render(container.read(provider)).skin!.skin;
      expect(failed.scenePending, isFalse);
      expect(failed.scene, isNull);

      // Loading again after the error: the pictures may still come.
      fail = false;
      container.invalidate(provider);
      final again = container.read(provider);
      expect(again.isLoading && again.hasError, isTrue);
      expect(render(again).skin!.skin.scenePending, isTrue);
    });

    test('a scene fills solid and the bent bar takes its colour', () {
      expect(ownFillModeOf(sceneSpec), SeekPaintMode.solid);
      final render = renderSeekStyle(
        seekStyleDrawOf(
          const DrawnSkin(
            InstalledSkinSeekStyle(
              installId: 'skin-0123456789abcdef0123456789abcdef',
              name: 'Scene',
              version: 1,
              sha256: '00',
              revision: 1,
              spec: sceneSpec,
            ),
          ),
          SeekStyleTuning.empty,
        ),
        paint: const SeekPaint(),
        scheme: const ColorScheme.light(),
      );
      expect(render.colours!.a, const ui.Color(0xFF123456));
    });

    test('a role colour maps to its role', () {
      final skin = skinBaseOf(sampleStyle('neon').spec!);
      expect(skin.secondary, const KSkinFixedColor(ui.Color(0xFF4FD8FF)));
      final runner = skinOf(
        sampleStyle('runner').spec!,
        DecodedSkin(thumb: image),
      );
      expect(runner.thumb!.tint, const KSkinRoleColor(KSkinRole.onSurface));
      expect(runner.thumb!.size, const Size(32, 32));
      expect(runner.thumb!.anchor, const Offset(0.5, 0.95));
    });

    test(
      'a Lottie thumb takes the plugin settings and shares the parse',
      () async {
        final parsed = (await KLottieThumb.decode(
          File('test/plugins/fixtures/lottie/valid_vinyl.json')
              .readAsBytesSync(),
        ))!;
        final decoded = DecodedSkin(lottie: parsed);
        final vinyl = sampleStyle('vinyl').spec!;
        final skin = skinOf(vinyl, decoded);
        final thumb = skin.thumb! as KLottieThumb;
        expect(thumb.size, const Size(30, 30));
        expect(thumb.anchor, const Offset(0.5, 0.5));
        expect(thumb.recolor, {
          'label': const KSkinRoleColor(KSkinRole.primary),
        });
        expect(thumb.pausedFrame, isNull, reason: 'freeze');
        expect(thumb.animated, isTrue);
        // The same parse, so a rebuild of the skin builds no new drawable.
        expect(thumb.frameCount, parsed.frameCount);
        expect(skinOf(vinyl, DecodedSkin()).thumb, isNull);
      },
    );

    test('the motion keys reach the thumb and particles', () async {
      const bob = (amount: 2.5, seconds: 2.6);
      const sway = (amount: 6.0, seconds: 3.2);
      const bounce = (amount: 3.0, seconds: 0.4);
      final sprite = skinOf(
        const spec.SeekbarSpec(
          track: spec.FlatTrack(),
          thumb: spec.SpriteThumb(
            image: 'assets/t.png',
            width: 16,
            height: 16,
            anchorX: 0.5,
            anchorY: 0.5,
            frames: 4,
            loop: (1, 2),
            bob: bob,
            sway: sway,
            bounce: bounce,
            pulse: 0.3,
            grow: (0.375, 1),
          ),
        ),
        DecodedSkin(thumb: image),
      ).thumb!;
      expect((sprite as KSpriteThumb).loop, (1, 2));
      expect((sprite.bob, sprite.sway), (bob, sway));
      expect((sprite.bounce, sprite.pulse), (bounce, 0.3));
      expect(sprite.grow, (0.375, 1.0));
      final lottie = skinOf(
        const spec.SeekbarSpec(
          track: spec.FlatTrack(),
          thumb: spec.LottieThumb(
            lottie: 'assets/t.json',
            width: 16,
            height: 16,
            anchorX: 0.5,
            anchorY: 0.5,
            bob: bob,
            sway: sway,
            bounce: bounce,
            pulse: 0.3,
            grow: (0.375, 1),
          ),
        ),
        DecodedSkin(
          lottie: (await KLottieThumb.decode(
            File('test/plugins/fixtures/lottie/valid_vinyl.json')
                .readAsBytesSync(),
          ))!,
        ),
      ).thumb!;
      expect((lottie.bob, lottie.sway), (bob, sway));
      expect((lottie.bounce, lottie.pulse), (bounce, 0.3));
      expect(lottie.grow, (0.375, 1.0));
      final emitter = skinOf(
        const spec.SeekbarSpec(
          track: spec.FlatTrack(),
          emitter: spec.SeekbarEmitter(
            image: 'assets/e.png',
            width: 4,
            height: 4,
            rate: 2,
            lifeMin: 1,
            lifeMax: 1,
            velocityXMin: 0,
            velocityXMax: 0,
            velocityYMin: 0,
            velocityYMax: 0,
            followMusic: true,
            overBar: true,
          ),
        ),
        DecodedSkin(emitter: image),
      ).emitter!;
      expect((emitter.followMusic, emitter.overBar), (true, true));
    });

    test('a missing, disposed or Lottie image leaves its decor out', () async {
      final runner = sampleStyle('runner').spec!;
      expect(skinOf(runner, DecodedSkin()).thumb, isNull);
      final gone = DecodedSkin(thumb: await makeTestImage())..dispose();
      expect(skinOf(runner, gone).thumb, isNull);
      // A disposed holder never exposes images it no longer owns.
      final vinyl = sampleStyle('vinyl').spec!;
      expect(skinOf(vinyl, DecodedSkin(thumb: image)).thumb, isNull);
    });
  });
}
