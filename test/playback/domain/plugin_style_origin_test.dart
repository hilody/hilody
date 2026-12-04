import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/domain/plugin_seek_style.dart';
import 'package:kanaru/src/playback/domain/plugin_style_origin.dart';
import 'package:kanaru/src/playback/domain/seek_bar_options.dart';
import 'package:kanaru/src/playback/domain/seek_bar_style.dart';
import 'package:kanaru/src/playback/domain/seek_style_tuning.dart';
import 'package:kanaru/src/plugins/domain/package/seekbar_spec.dart' as spec;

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
          pluginOrigin(s).values.containsKey('colour'),
          c.$3,
          reason: 'colour is an origin key exactly for own colours',
        );
      });
    });
  });

  group('origin per base', () {
    test('wave: the track values; feedback off and locked', () {
      for (final kind in spec.WaveKind.values) {
        final o = pluginOrigin(
          _spec(
            spec.WaveTrack(
              kind: kind,
              density: spec.WaveDensity.dense,
              rest: spec.WaveRest.hide,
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
        expect(o.reasons, {'feedback': LockReason.pluginEffects});
        expect(o.values, {
          'density': 'dense',
          'rest': 'hidden',
          'feedback': 'off',
        });
      }
    });

    test('absent track values are the app defaults', () {
      final wave = pluginOrigin(
        _spec(const spec.WaveTrack(kind: spec.WaveKind.bars)),
      );
      expect(wave.wave, WaveSeekOptions.defaults);
      expect(
        pluginOrigin(_spec(const spec.SquigTrack())).squiggle,
        SquiggleSeekOptions.defaults,
      );
      expect(
        pluginOrigin(_spec(const spec.FlatTrack())).flat,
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
        final o = pluginOrigin(
          _spec(
            const spec.SquigTrack(
              amplitude: spec.SquigAmplitude.high,
              wavelength: spec.SquigWavelength.short,
              motion: spec.SquigMotion.music,
              thumb: spec.TrackThumb.dot,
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
        final o = pluginOrigin(
          _spec(
            const spec.FlatTrack(
              thickness: spec.FlatThickness.thick,
              stroke: spec.TrackStroke.dashes,
              thumb: spec.TrackThumb.dot,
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
        // The effect is always the plugin's own.
        expect(o.locked, {'effect', if (t.$2 != null) 'thumb'});
        expect(o.reasons['effect'], LockReason.pluginEffects);
        expect(o.reasons['thumb'], t.$2);
      });
    });
  });

  group('enum mappings', () {
    test('wave density', () {
      for (final v in spec.WaveDensity.values) {
        expect(waveDensityOf(v).name, v.name);
      }
    });
    test('wave rest: hide is hidden', () {
      expect(
        {for (final v in spec.WaveRest.values) v.name: waveRestOf(v).name},
        {'dim': 'dim', 'outline': 'outline', 'hide': 'hidden'},
      );
    });
    test('squiggle amplitude, wavelength, motion', () {
      for (final v in spec.SquigAmplitude.values) {
        expect(squiggleAmplitudeOf(v).name, v.name);
      }
      for (final v in spec.SquigWavelength.values) {
        expect(squiggleWavelengthOf(v).name, v.name);
      }
      for (final v in spec.SquigMotion.values) {
        expect(squiggleMotionOf(v).name, v.name);
      }
    });
    test('thumb', () {
      for (final v in spec.TrackThumb.values) {
        expect(seekThumbOf(v).name, v.name);
      }
    });
    test('flat thickness and stroke', () {
      for (final v in spec.FlatThickness.values) {
        expect(flatThicknessOf(v).name, v.name);
      }
      for (final v in spec.TrackStroke.values) {
        expect(flatStrokeOf(v).name, v.name);
      }
    });
    test('every member of the app options is the target of one mapping', () {
      expect(
        spec.WaveDensity.values.map(waveDensityOf).toSet(),
        WaveDensity.values.toSet(),
      );
      expect(
        spec.WaveRest.values.map(waveRestOf).toSet(),
        WaveRest.values.toSet(),
      );
      expect(
        spec.TrackThumb.values.map(seekThumbOf).toSet(),
        SeekThumb.values.toSet(),
      );
      expect(
        spec.TrackStroke.values.map(flatStrokeOf).toSet(),
        FlatStroke.values.toSet(),
      );
    });
  });

  test('seekBaseOf names the built-in style of each track', () {
    for (final kind in spec.WaveKind.values) {
      expect(seekBaseOf(_spec(spec.WaveTrack(kind: kind))).name, kind.name);
    }
    expect(seekBaseOf(_spec(const spec.SquigTrack())), SeekBarStyle.squiggle);
    expect(seekBaseOf(_spec(const spec.FlatTrack())), SeekBarStyle.flat);
  });

  group('the one entry point applies origin and locks together', () {
    const id = 'plugin-0123456789abcdef0123456789abcdef';
    const key = 'plugin:$id';

    test('wave: stored feedback never applies, density does', () {
      final o = pluginOrigin(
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
      final o = pluginOrigin(_spec(const spec.FlatTrack(), thumb: _sprite));
      final stored = SeekStyleTuning.fromJson({
        key: {'effect': 'comet', 'thumb': 'dot', 'thickness': 'thick'},
      });
      final options = o.flatOptions(stored, id);
      expect(options.effect, FlatEffect.off);
      expect(options.thumb, SeekThumb.none);
      expect(options.thickness, FlatThickness.thick);
      expect(o.changedKeys(stored, id), ['thickness']);
    });

    test('colour is mine only for a plugin with own colours', () {
      final stored = SeekStyleTuning.fromJson({
        key: {'colour': 'mine'},
      });
      final own = pluginOrigin(
        _spec(const spec.FlatTrack(), primary: const spec.SkinRgbColor(1)),
      );
      expect(own.usesMyColour(stored, id), isTrue);
      expect(
        pluginOrigin(_spec(const spec.FlatTrack())).usesMyColour(stored, id),
        isFalse,
      );
      expect(own.withoutKey(stored, id, 'colour'), SeekStyleTuning.empty);
    });
  });
}
