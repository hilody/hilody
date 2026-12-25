import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/seek_bar_options.dart';
import 'package:hilody/src/playback/domain/seek_bar_style.dart';
import 'package:hilody/src/playback/domain/seek_style_draw.dart';
import 'package:hilody/src/playback/domain/seek_style_resolver.dart';
import 'package:hilody/src/playback/domain/seek_style_tuning.dart';
import 'package:hilody/src/playback/domain/skin_seek_style.dart';
import 'package:hilody/src/playback/domain/skin_style_origin.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_spec.dart' as spec;

const _sprite = spec.SpriteThumb(
  image: 'assets/t.png',
  width: 16,
  height: 16,
  anchorX: 0.5,
  anchorY: 0.5,
);
const _lottie = spec.LottieThumb(
  lottie: 'assets/t.json',
  width: 16,
  height: 16,
  anchorX: 0.5,
  anchorY: 0.5,
);

spec.SeekbarSpec _spec(
  spec.SeekbarTrack track, {
  spec.SeekbarThumb? thumb,
  spec.SkinColor? primary,
  spec.SkinColor? secondary,
}) => spec.SeekbarSpec(
  track: track,
  thumb: thumb,
  primary: primary,
  secondary: secondary,
);

void main() {
  test('a scene is a flat style that can be the fallback', () {
    const style = InstalledSkinSeekStyle(
      installId: 'scene',
      name: 'Scene',
      version: 1,
      sha256: '00',
      revision: 1,
      spec: spec.SeekbarSpec(
        track: spec.SceneTrack(
          rest: 'assets/r.png',
          played: 'assets/p.png',
          tileWidth: 128,
        ),
      ),
    );
    expect(style.base, SeekBarStyle.flat);
    expect(style.canBeFallback, isTrue);
  });

  test('a scene locks every flat key and the colour', () {
    const scene = spec.SceneTrack(
      rest: 'assets/r.png',
      played: 'assets/p.png',
      tileWidth: 128,
    );
    const id = 'skin-0123456789abcdef0123456789abcdef';
    final stored = SeekStyleTuning.fromJson(const {
      'skin:$id': {'colour': 'mine', 'thickness': 'thick'},
    });
    for (final t in [(null, SeekThumb.bar), (_sprite, SeekThumb.none)]) {
      final o = skinOrigin(
        _spec(scene, thumb: t.$1, primary: const spec.SkinRgbColor(0xff00aa)),
      );
      expect(o.base, SeekBarStyle.flat);
      expect(o.flat, FlatSeekOptions(thumb: t.$2, effect: FlatEffect.off));
      expect(o.locked, {'thickness', 'stroke', 'thumb', 'effect', 'colour'});
      expect(o.values['colour'], 'plugin');
      expect(o.flatOptions(stored, id), o.flat);
      expect(o.usesMyColour(stored, id), isFalse);
      expect(o.changedKeys(stored, id), isEmpty);
    }
    expect(seekBaseOf(_spec(scene)), SeekBarStyle.flat);
    final drawn = seekStyleDrawOf(
      const DrawnSkin(
        InstalledSkinSeekStyle(
          installId: id,
          name: 'Scene',
          version: 1,
          sha256: '00',
          revision: 1,
          spec: spec.SeekbarSpec(
            track: scene,
            primary: spec.SkinRgbColor(0xff00aa),
          ),
        ),
      ),
      stored,
    );
    expect(drawn.source, SeekColourSource.plugin);
    expect(drawn.flat.thickness, FlatThickness.mid);
  });

  group('hasOwnColours counts only #hex', () {
    const hex = spec.SkinRgbColor(0xff00aa);
    const role = spec.SkinRoleColor(spec.SkinRole.primary);
    final cases = <String, (spec.SkinColor?, spec.SkinColor?, bool)>{
      'no colours': (null, null, false),
      'empty colors block (both null)': (null, null, false),
      'role only (primary)': (role, null, false),
      'roles only (both)': (role, role, false),
      'hex primary': (hex, null, true),
      'hex secondary only': (null, hex, true),
      'hex both': (hex, hex, true),
      'mixed role + hex': (role, hex, true),
      'mixed hex + role': (hex, role, true),
    };
    cases.forEach((name, c) {
      test(name, () {
        final s = _spec(const spec.FlatTrack(), primary: c.$1, secondary: c.$2);
        expect(hasOwnColours(s), c.$3);
        expect(
          skinOrigin(s).values.containsKey('colour'),
          c.$3,
          reason: 'colour is an origin key exactly for own colours',
        );
      });
    });
  });

  group('origin per base', () {
    test('wave: the track values; feedback off and locked', () {
      for (final kind in spec.WaveKind.values) {
        final o = skinOrigin(
          _spec(
            spec.WaveTrack(
              kind: kind,
              density: WaveDensity.dense,
              rest: WaveRest.hidden,
            ),
          ),
        );
        expect(o.base.name, kind.name);
        expect(
          o.wave,
          const WaveSeekOptions(
            density: WaveDensity.dense,
            rest: WaveRest.hidden,
            feedback: WaveFeedback.off,
          ),
        );
        expect(o.squiggle, isNull);
        expect(o.flat, isNull);
        expect(o.locked, {'feedback'});
        expect(o.reasons, {'feedback': LockReason.skinEffects});
        expect(o.values, {
          'density': 'dense',
          'rest': 'hidden',
          'feedback': 'off',
        });
      }
    });

    test('absent track values are the app defaults', () {
      final wave = skinOrigin(
        _spec(const spec.WaveTrack(kind: spec.WaveKind.bars)),
      );
      expect(wave.wave, WaveSeekOptions.defaults);
      expect(
        skinOrigin(_spec(const spec.SquigTrack())).squiggle,
        SquiggleSeekOptions.defaults,
      );
      expect(
        skinOrigin(_spec(const spec.FlatTrack())).flat,
        FlatSeekOptions.defaults,
      );
    });

    final thumbs = <String, (spec.SeekbarThumb?, LockReason?)>{
      'no thumb': (null, null),
      'image thumb': (_sprite, LockReason.imageThumb),
      'lottie thumb': (_lottie, LockReason.lottieThumb),
    };

    thumbs.forEach((label, t) {
      test('squiggle with $label', () {
        final o = skinOrigin(
          _spec(
            const spec.SquigTrack(
              amplitude: SquiggleAmplitude.high,
              wavelength: SquiggleWavelength.short,
              motion: SquiggleMotion.music,
              thumb: SeekThumb.dot,
            ),
            thumb: t.$1,
          ),
        );
        expect(o.base, SeekBarStyle.squiggle);
        expect(
          o.squiggle,
          SquiggleSeekOptions(
            amplitude: SquiggleAmplitude.high,
            wavelength: SquiggleWavelength.short,
            motion: SquiggleMotion.music,
            thumb: t.$2 == null ? SeekThumb.dot : SeekThumb.none,
          ),
        );
        expect(o.locked, t.$2 == null ? isEmpty : {'thumb'});
        expect(o.reasons['thumb'], t.$2);
      });

      test('flat with $label', () {
        final o = skinOrigin(
          _spec(
            const spec.FlatTrack(
              thickness: FlatThickness.thick,
              stroke: FlatStroke.dashes,
              thumb: SeekThumb.dot,
            ),
            thumb: t.$1,
          ),
        );
        expect(o.base, SeekBarStyle.flat);
        expect(
          o.flat,
          FlatSeekOptions(
            thickness: FlatThickness.thick,
            stroke: FlatStroke.dashes,
            thumb: t.$2 == null ? SeekThumb.dot : SeekThumb.none,
            effect: FlatEffect.off,
          ),
        );
        // The effect is always the skin's own.
        expect(o.locked, {'effect', if (t.$2 != null) 'thumb'});
        expect(o.reasons['effect'], LockReason.skinEffects);
        expect(o.reasons['thumb'], t.$2);
      });
    });
  });

  test('WaveRest skinWire maps hidden to hide', () {
    expect(
      {for (final v in WaveRest.values) v.skinWire: v.name},
      {'dim': 'dim', 'outline': 'outline', 'hide': 'hidden'},
    );
  });

  test('seekBaseOf names the built-in style of each track', () {
    for (final kind in spec.WaveKind.values) {
      expect(seekBaseOf(_spec(spec.WaveTrack(kind: kind))).name, kind.name);
    }
    expect(seekBaseOf(_spec(const spec.SquigTrack())), SeekBarStyle.squiggle);
    expect(seekBaseOf(_spec(const spec.FlatTrack())), SeekBarStyle.flat);
  });

  group('the one entry point applies origin and locks together', () {
    const id = 'skin-0123456789abcdef0123456789abcdef';
    const key = 'skin:$id';

    test('wave: stored feedback never applies, density does', () {
      final o = skinOrigin(
        _spec(const spec.WaveTrack(kind: spec.WaveKind.bars)),
      );
      final stored = SeekStyleTuning.fromJson({
        key: {'feedback': 'jelly', 'density': 'dense'},
      });
      final options = o.waveOptions(stored, id);
      expect(options.feedback, WaveFeedback.off);
      expect(options.density, WaveDensity.dense);
      // A write of a locked key stores nothing.
      expect(
        o.withValue(SeekStyleTuning.empty, id, 'feedback', 'lens'),
        SeekStyleTuning.empty,
      );
      expect(
        o
            .withValue(SeekStyleTuning.empty, id, 'density', 'loose')
            .toJson()[key],
        {'density': 'loose'},
      );
    });

    test('flat with an image thumb: effect and thumb locked', () {
      final o = skinOrigin(_spec(const spec.FlatTrack(), thumb: _sprite));
      final stored = SeekStyleTuning.fromJson({
        key: {'effect': 'comet', 'thumb': 'dot', 'thickness': 'thick'},
      });
      final options = o.flatOptions(stored, id);
      expect(options.effect, FlatEffect.off);
      expect(options.thumb, SeekThumb.none);
      expect(options.thickness, FlatThickness.thick);
      expect(o.changedKeys(stored, id), ['thickness']);
    });

    test('colour is mine only for a skin with own colours', () {
      final stored = SeekStyleTuning.fromJson({
        key: {'colour': 'mine'},
      });
      final own = skinOrigin(
        _spec(const spec.FlatTrack(), primary: const spec.SkinRgbColor(1)),
      );
      expect(own.usesMyColour(stored, id), isTrue);
      expect(
        skinOrigin(_spec(const spec.FlatTrack())).usesMyColour(stored, id),
        isFalse,
      );
      expect(own.withoutKey(stored, id, 'colour'), SeekStyleTuning.empty);
    });
  });
}
