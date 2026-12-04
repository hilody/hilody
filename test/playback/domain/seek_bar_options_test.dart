import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/domain/seek_bar_options.dart';

void main() {
  test('defaults match the documented ones and report isDefault', () {
    expect(WaveSeekOptions.defaults.isDefault, isTrue);
    expect(SquiggleSeekOptions.defaults.isDefault, isTrue);
    expect(FlatSeekOptions.defaults.isDefault, isTrue);
    expect(WaveSeekOptions.defaults.density, WaveDensity.mid);
    expect(WaveSeekOptions.defaults.feedback, WaveFeedback.off);
    expect(SquiggleSeekOptions.defaults.motion, SquiggleMotion.drift);
    expect(FlatSeekOptions.defaults.thickness, FlatThickness.mid);
    expect(FlatSeekOptions.defaults.effect, FlatEffect.off);
  });

  test('copyWith changes one field and equality follows the fields', () {
    final a = const WaveSeekOptions().copyWith(rest: WaveRest.hidden);
    expect(a.isDefault, isFalse);
    expect(a, const WaveSeekOptions(rest: WaveRest.hidden));
    expect(a.hashCode, const WaveSeekOptions(rest: WaveRest.hidden).hashCode);
    expect(a.copyWith(rest: WaveRest.dim).isDefault, isTrue);
    expect(
      const SquiggleSeekOptions().copyWith(thumb: SeekThumb.none).isDefault,
      isFalse,
    );
    expect(
      const FlatSeekOptions().copyWith(effect: FlatEffect.shine).isDefault,
      isFalse,
    );
  });

  test('every group round-trips through its setting', () {
    const wave = WaveSeekOptions(
      density: WaveDensity.dense,
      rest: WaveRest.outline,
      feedback: WaveFeedback.lens,
    );
    const squiggle = SquiggleSeekOptions(
      amplitude: SquiggleAmplitude.high,
      wavelength: SquiggleWavelength.long,
      motion: SquiggleMotion.music,
      thumb: SeekThumb.dot,
    );
    const flat = FlatSeekOptions(
      thickness: FlatThickness.thick,
      stroke: FlatStroke.dashes,
      thumb: SeekThumb.none,
      effect: FlatEffect.comet,
    );
    expect(WaveSeekOptions.fromJson(wave.toJson()), wave);
    expect(SquiggleSeekOptions.fromJson(squiggle.toJson()), squiggle);
    expect(FlatSeekOptions.fromJson(flat.toJson()), flat);
  });

  test(
    'flat stroke defaults to solid, reaches copyWith, JSON and equality',
    () {
      expect(FlatSeekOptions.defaults.stroke, FlatStroke.solid);
      final dots = const FlatSeekOptions().copyWith(stroke: FlatStroke.dots);
      expect(dots.isDefault, isFalse);
      expect(dots, const FlatSeekOptions(stroke: FlatStroke.dots));
      expect(
        dots.hashCode,
        const FlatSeekOptions(stroke: FlatStroke.dots).hashCode,
      );
      expect(dots.toJson()['stroke'], 'dots');
      expect(
        FlatSeekOptions.fromJson({'stroke': 'dashes'}).stroke,
        FlatStroke.dashes,
      );
      expect(
        FlatSeekOptions.fromJson({'stroke': 'wavy'}).stroke,
        FlatStroke.solid,
      );
    },
  );

  test('a bad or missing field takes its default, others survive', () {
    final o = WaveSeekOptions.fromJson({
      'density': 'dense',
      'rest': 7,
      'extra': true,
    });
    expect(o.density, WaveDensity.dense);
    expect(o.rest, WaveRest.dim);
    expect(o.feedback, WaveFeedback.off);
    final s = SquiggleSeekOptions.fromJson({'motion': 'still', 'thumb': null});
    expect(s.motion, SquiggleMotion.still);
    expect(s.thumb, SeekThumb.bar);
    expect(
      FlatSeekOptions.fromJson({'effect': 'sparks'}).effect,
      FlatEffect.sparks,
    );
    expect(FlatSeekOptions.fromJson(<String, Object?>{}).isDefault, isTrue);
  });

  test('a value that is not a map is refused so the default is used', () {
    for (final bad in <Object?>[
      'x',
      3,
      null,
      [1],
    ]) {
      expect(
        () => WaveSeekOptions.fromJson(bad),
        throwsA(isA<FormatException>()),
      );
    }
  });

  test('a stored map with the old played field decodes the rest', () {
    final o = WaveSeekOptions.fromJson({
      'density': 'dense',
      'played': 'gradient',
      'rest': 'outline',
      'feedback': 'jelly',
    });
    expect(
      o,
      const WaveSeekOptions(
        density: WaveDensity.dense,
        rest: WaveRest.outline,
        feedback: WaveFeedback.jelly,
      ),
    );
    expect(o.toJson().containsKey('played'), isFalse);
    final f = FlatSeekOptions.fromJson({
      'played': 'gradient',
      'effect': 'comet',
    });
    expect(f, const FlatSeekOptions(effect: FlatEffect.comet));
    expect(f.toJson().containsKey('played'), isFalse);
  });
}
