import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/seek_bar_options.dart';
import 'package:hilody/src/playback/domain/seek_bar_style.dart';
import 'package:hilody/src/playback/domain/seek_paint.dart';
import 'package:hilody/src/playback/ui/seek_bar_look.dart';
import 'package:hilody_ui/hilody_ui.dart';

const _appPaint = SeekPaint.defaults;

void main() {
  group('seekKindOf', () {
    test('every wave style has its own kind', () {
      expect(seekKindOf(SeekBarStyle.bars), KSeekKind.bars);
      expect(seekKindOf(SeekBarStyle.dots), KSeekKind.dots);
      expect(seekKindOf(SeekBarStyle.line), KSeekKind.line);
      expect(seekKindOf(SeekBarStyle.mirror), KSeekKind.mirror);
    });

    test(
      'squiggle, strands, and flat have a bar of their own, no wave kind',
      () {
        expect(seekKindOf(SeekBarStyle.squiggle), isNull);
        expect(seekKindOf(SeekBarStyle.strands), isNull);
        expect(seekKindOf(SeekBarStyle.flat), isNull);
      },
    );

    test('a style that draws the waveform maps to a kind of its own name', () {
      for (final style in waveSeekBarStyles) {
        expect(seekKindOf(style)!.name, style.name);
      }
    });
  });

  group('waveLookOf', () {
    test('the defaults map to the default look', () {
      expect(
        waveLookOf(WaveSeekOptions.defaults, _appPaint, null),
        const KWaveLook(),
      );
    });

    test('every option value maps to the look value of its name', () {
      for (final d in WaveDensity.values) {
        expect(
          waveLookOf(WaveSeekOptions(density: d), _appPaint, null).density.name,
          d.name,
        );
      }
      for (final r in WaveRest.values) {
        expect(
          waveLookOf(WaveSeekOptions(rest: r), _appPaint, null).rest.name,
          r.name,
        );
      }
      for (final f in WaveFeedback.values) {
        expect(
          waveLookOf(
            WaveSeekOptions(feedback: f),
            _appPaint,
            null,
          ).feedback.name,
          f.name,
        );
      }
    });

    test('all four options together', () {
      final look = waveLookOf(
        const WaveSeekOptions(
          density: WaveDensity.dense,
          rest: WaveRest.hidden,
          feedback: WaveFeedback.lens,
        ),
        SeekPaint(mode: SeekPaintMode.height),
        null,
      );
      expect(
        look,
        const KWaveLook(
          density: KWaveDensity.dense,
          played: KWavePlayed.height,
          rest: KWaveRest.hidden,
          feedback: KSeekFeedback.lens,
        ),
      );
    });
  });

  group('squiggleLookOf', () {
    test('the defaults map to the default look', () {
      expect(
        squiggleLookOf(SquiggleSeekOptions.defaults, _appPaint, null),
        const KSquiggleLook(),
      );
    });
  });

  group('strandsLookOf', () {
    test('defaults, height -> perStrand, fallback music -> drift, pinch', () {
      expect(
        strandsLookOf(StrandsSeekOptions.defaults, _appPaint, null),
        const KStrandsLook(),
      );
      expect(
        strandsLookOf(
          const StrandsSeekOptions(
            count: StrandsCount.three,
            amplitude: SquiggleAmplitude.high,
            motion: SquiggleMotion.music,
            thumb: SeekThumb.dot,
          ),
          const SeekPaint(mode: SeekPaintMode.height),
          null,
          asFallback: true,
          pinch: true,
          glowSigma: 5,
        ),
        const KStrandsLook(
          count: KStrandsCount.three,
          amplitude: KStrandsAmplitude.high,
          motion: KSquiggleMotion.drift,
          thumb: KSeekThumb.dot,
          pinch: true,
          fill: KStrandsFill.perStrand,
          glowSigma: 5,
        ),
      );
    });
  });

  group('squiggleLookOf options', () {
    test('every option value maps to the look value of its name', () {
      for (final a in SquiggleAmplitude.values) {
        expect(
          squiggleLookOf(
            SquiggleSeekOptions(amplitude: a),
            _appPaint,
            null,
          ).amplitude.name,
          a.name,
        );
      }
      for (final w in SquiggleWavelength.values) {
        expect(
          squiggleLookOf(
            SquiggleSeekOptions(wavelength: w),
            _appPaint,
            null,
          ).wavelength.name,
          w.name,
        );
      }
      for (final m in SquiggleMotion.values) {
        expect(
          squiggleLookOf(
            SquiggleSeekOptions(motion: m),
            _appPaint,
            null,
          ).motion.name,
          m.name,
        );
      }
      for (final t in SeekThumb.values) {
        expect(
          squiggleLookOf(
            SquiggleSeekOptions(thumb: t),
            _appPaint,
            null,
          ).thumb.name,
          t.name,
        );
      }
    });

    test('as the fallback, music motion drifts and the rest is kept', () {
      const options = SquiggleSeekOptions(
        amplitude: SquiggleAmplitude.high,
        motion: SquiggleMotion.music,
        thumb: SeekThumb.dot,
      );
      final look = squiggleLookOf(options, _appPaint, null, asFallback: true);
      expect(look.motion, KSquiggleMotion.drift);
      expect(look.amplitude, KSquiggleAmplitude.high);
      expect(look.thumb, KSeekThumb.dot);
      expect(
        squiggleLookOf(options, _appPaint, null).motion,
        KSquiggleMotion.music,
      );
      expect(
        squiggleLookOf(
          const SquiggleSeekOptions(motion: SquiggleMotion.still),
          _appPaint,
          null,
          asFallback: true,
        ).motion,
        KSquiggleMotion.still,
      );
    });
  });

  group('flatLookOf', () {
    test('the defaults map to the default look of the plain bar', () {
      expect(
        flatLookOf(FlatSeekOptions.defaults, _appPaint, null),
        const KFlatLook(),
      );
    });

    test('every option value maps to the look value of its name', () {
      for (final t in FlatThickness.values) {
        expect(
          flatLookOf(
            FlatSeekOptions(thickness: t),
            _appPaint,
            null,
          ).thickness.name,
          t.name,
        );
      }
      for (final k in FlatStroke.values) {
        expect(
          flatLookOf(FlatSeekOptions(stroke: k), _appPaint, null).stroke.name,
          k.name,
        );
      }
      for (final t in SeekThumb.values) {
        expect(
          flatLookOf(FlatSeekOptions(thumb: t), _appPaint, null).thumb.name,
          t.name,
        );
      }
      for (final e in FlatEffect.values) {
        expect(
          flatLookOf(FlatSeekOptions(effect: e), _appPaint, null).effect.name,
          e.name,
        );
      }
    });
  });

  group('colours', () {
    final light = ColorScheme.fromSeed(seedColor: Colors.teal);
    final dark = ColorScheme.fromSeed(
      seedColor: Colors.teal,
      brightness: Brightness.dark,
    );
    const red = SeekBoxCustom(0xFFE53935);
    const green = SeekBoxCustom(0xFF43A047);
    Color toned(SeekBoxCustom box, ColorScheme s) =>
        seekToneOf(Color(box.argb), s.brightness);

    test('every box on the app gives no colours, in any mode and theme', () {
      for (final mode in SeekPaintMode.values) {
        for (final s in [light, dark]) {
          expect(seekColoursOf(SeekPaint(mode: mode), s), isNull);
        }
      }
    });

    test('solid ignores a hidden box B', () {
      const p = SeekPaint(b: red);
      expect(seekColoursOf(p, light), isNull);
    });

    test('solid with a custom box A uses it at both ends, toned', () {
      for (final s in [light, dark]) {
        final c = seekColoursOf(const SeekPaint(a: red), s)!;
        expect(c.a, c.b);
        expect(c.a, toned(red, s));
      }
    });

    // Painter slots: a = the `primary` slot, b = the `tertiary` slot.
    // Gradient: Đầu = a (primary by default), Cuối = b (tertiary).
    // Height: Cao = a (primary by default), Thấp = b (tertiary).
    test('gradient: box A is the start slot, box B the end slot', () {
      for (final s in [light, dark]) {
        final both = seekColoursOf(
          const SeekPaint(mode: SeekPaintMode.gradient, a: red, b: green),
          s,
        )!;
        expect(both, KSeekColors(a: toned(red, s), b: toned(green, s)));

        final onlyA = seekColoursOf(
          const SeekPaint(mode: SeekPaintMode.gradient, a: red),
          s,
        )!;
        expect(onlyA, KSeekColors(a: toned(red, s), b: s.tertiary));

        final onlyB = seekColoursOf(
          const SeekPaint(mode: SeekPaintMode.gradient, b: green),
          s,
        )!;
        expect(onlyB, KSeekColors(a: s.primary, b: toned(green, s)));
      }
    });

    test('height: box A (Thấp) takes the b slot, box B (Cao) the a slot', () {
      for (final s in [light, dark]) {
        final both = seekColoursOf(
          const SeekPaint(mode: SeekPaintMode.height, a: red, b: green),
          s,
        )!;
        expect(both, KSeekColors(a: toned(green, s), b: toned(red, s)));

        // App boxes resolve to tertiary (Thấp) and primary (Cao).
        final lowOnly = seekColoursOf(
          const SeekPaint(mode: SeekPaintMode.height, a: red),
          s,
        )!;
        expect(lowOnly, KSeekColors(a: s.primary, b: toned(red, s)));

        final highOnly = seekColoursOf(
          const SeekPaint(mode: SeekPaintMode.height, b: green),
          s,
        )!;
        expect(highOnly, KSeekColors(a: toned(green, s), b: s.tertiary));
      }
    });

    test('a picked colour follows the brightness', () {
      const p = SeekPaint(a: red);
      expect(seekColoursOf(p, light), isNot(seekColoursOf(p, dark)));
    });

    test('each mode maps to the played style of every kind', () {
      const colors = KSeekColors(a: Color(0xFF111111), b: Color(0xFF222222));
      final expected = {
        SeekPaintMode.solid: (KWavePlayed.single, false, KFlatPlayed.single),
        SeekPaintMode.gradient: (
          KWavePlayed.gradient,
          true,
          KFlatPlayed.gradient,
        ),
        SeekPaintMode.height: (KWavePlayed.height, true, KFlatPlayed.gradient),
      };
      for (final e in expected.entries) {
        final p = SeekPaint(mode: e.key);
        final wave = waveLookOf(WaveSeekOptions.defaults, p, colors);
        final squiggle = squiggleLookOf(
          SquiggleSeekOptions.defaults,
          p,
          colors,
        );
        final flat = flatLookOf(FlatSeekOptions.defaults, p, colors);
        expect(wave.played, e.value.$1);
        expect(squiggle.gradient, e.value.$2);
        expect(flat.played, e.value.$3);
        expect(wave.colors, colors);
        expect(squiggle.colors, colors);
        expect(flat.colors, colors);
      }
    });

    test('default paint gives looks equal to the plain defaults', () {
      final colors = seekColoursOf(SeekPaint.defaults, light);
      expect(
        waveLookOf(WaveSeekOptions.defaults, SeekPaint.defaults, colors),
        const KWaveLook(),
      );
      expect(
        squiggleLookOf(
          SquiggleSeekOptions.defaults,
          SeekPaint.defaults,
          colors,
        ),
        const KSquiggleLook(),
      );
      expect(
        flatLookOf(FlatSeekOptions.defaults, SeekPaint.defaults, colors),
        const KFlatLook(),
      );
    });
  });
}
