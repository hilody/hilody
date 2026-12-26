import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_spec.dart';
import 'package:hilody/src/plugins/domain/package/seekbar_spec_read.dart';
import 'package:hilody/src/plugins/domain/package/skin_warning.dart';

import 'seekbar_spec_test.dart'
    show block, emitter, scene, strictOk, strictProblem, thumb;

SeekbarSpec lenient(Object? value) => readSeekbarSpec(value, strict: false);

void main() {
  group('scene track', () {
    (SeekbarSpec, List<SkinWarning>) read(Map<String, Object?> track) {
      final warnings = <SkinWarning>[];
      final spec = readSeekbarSpec(
        {'track': track},
        strict: false,
        onWarning: warnings.add,
      );
      return (spec, warnings);
    }

    final dropped = <String, (Map<String, Object?>, SkinWarningProblem)>{
      'rest': (scene()..remove('rest'), SkinWarningProblem.missing),
      'played': (scene({'played': 'x.png'}), SkinWarningProblem.invalidPath),
      'tileWidth': (
        scene({'tileWidth': null, 'restTint': 'red'}),
        SkinWarningProblem.wrongType,
      ),
    };
    for (final MapEntry(key: key, value: (track, problem)) in dropped.entries) {
      test('a bad $key gives flat with one warning', () {
        final (spec, warnings) = read(track);
        expect(spec.track, isA<FlatTrack>());
        expect(warnings.map((w) => (w.path, w.problem, w.replacement)), [
          ('seekbar.track.$key', problem, 'flat'),
        ]);
      });
    }

    test('tileWidth is clamped and a bad restTint is dropped', () {
      for (final (raw, clamped) in [(1, 24.0), (999, 144.0)]) {
        final (spec, warnings) = read(scene({'tileWidth': raw}));
        expect((spec.track as SceneTrack).tileWidth, clamped);
        expect(warnings.single.problem, SkinWarningProblem.outOfRange);
      }
      final (spec, warnings) = read(scene({'restTint': 'red', 'zzz': 1}));
      expect((spec.track as SceneTrack).restTint, isNull);
      expect(warnings.single.path, 'seekbar.track.restTint');
    });
  });

  test('unknown keys at every level are ignored', () {
    final spec = lenient({
      'track': {'kind': 'bars', 'amplitude': 'low', 'zzz': 1},
      'colors': {'primary': 'primary', 'x': 1},
      'extra': true,
      'thumb': thumb({'rate': 3}),
      'emitter': emitter({
        'anchor': [0, 0],
      }),
    });
    expect(spec.track, isA<WaveTrack>());
    expect(spec.primary, isNotNull);
    expect(spec.thumb, isA<SpriteThumb>());
    expect(spec.emitter, isNotNull);
  });

  test('sprite loop is kept, or dropped with one warning', () {
    (SpriteThumb, List<SkinWarning>) read(Object? loop) {
      final warnings = <SkinWarning>[];
      final spec = readSeekbarSpec(
        block((b) => b['thumb'] = thumb({'frames': 4, 'loop': loop})),
        strict: false,
        onWarning: warnings.add,
      );
      return (spec.thumb! as SpriteThumb, warnings);
    }

    for (final (raw, kept) in [
      ([0, 3], (0, 3)),
      ([2, 2], (2, 2)),
    ]) {
      final (t, warnings) = read(raw);
      expect(t.loop, kept);
      expect(warnings, isEmpty);
    }
    for (final (raw, problem) in [
      (null, SkinWarningProblem.wrongType),
      ([1], SkinWarningProblem.wrongType),
      ([1, 2.5], SkinWarningProblem.wrongType),
      (['1', 2], SkinWarningProblem.wrongType),
      ([-1, 2], SkinWarningProblem.outOfRange),
      ([1, 4], SkinWarningProblem.outOfRange),
      ([3, 1], SkinWarningProblem.reversedRange),
    ]) {
      final (t, warnings) = read(raw);
      expect(t.loop, isNull, reason: '$raw');
      expect(warnings.single.path, 'seekbar.thumb.loop', reason: '$raw');
      expect(warnings.single.problem, problem, reason: '$raw');
    }
  });

  group('numbers are clamped', () {
    test('baseline and glow', () {
      expect(lenient(block((b) => b['baseline'] = 5)).baseline, 0.9);
      expect(lenient(block((b) => b['baseline'] = -5)).baseline, 0.2);
      expect(lenient(block((b) => b['glow'] = 99)).glow, 16);
      expect(lenient(block((b) => b['glow'] = -3)).glow, 0);
    });

    test('a wrong type gives the default', () {
      final spec = lenient(
        block(
          (b) => b
            ..['baseline'] = 'high'
            ..['glow'] = null,
        ),
      );
      expect(spec.baseline, 0.5);
      expect(spec.glow, 0);
    });

    test('thumb', () {
      final t =
          lenient(
                block(
                  (b) => b['thumb'] = thumb({
                    'size': [1, 500],
                    'anchor': [-2, 7],
                    'frames': 1000,
                    'fps': 0,
                    'paused': 9999,
                  }),
                ),
              ).thumb!
              as SpriteThumb;
      expect((t.width, t.height), (4, 32));
      expect((t.anchorX, t.anchorY), (0, 1));
      expect((t.frames, t.fps, t.paused), (64, 1, 63));
    });

    test(
      'oversized thumb is clamped keeping aspect, particle 64 stays valid',
      () {
        final t =
            lenient(
                  block(
                    (b) => b['thumb'] = thumb({
                      'size': [36, 18],
                    }),
                  ),
                ).thumb!
                as SpriteThumb;
        expect((t.width, t.height), (32, 16));
        final car =
            lenient(
                  block(
                    (b) => b['thumb'] = thumb({
                      'size': [36, 22],
                    }),
                  ),
                ).thumb!
                as SpriteThumb;
        expect(car.width, 32);
        expect(car.height, closeTo(22 * 32 / 36, 1e-9));
        final e = lenient(
          block(
            (b) => b['emitter'] = emitter({
              'size': [64, 72],
            }),
          ),
        ).emitter!;
        expect((e.width, e.height), (64, 72));
      },
    );

    test('emitter', () {
      final e = lenient(
        block(
          (b) => b['emitter'] = emitter({
            'rate': 500,
            'life': [9, -1],
            'velocity': {
              'x': [-900, 900],
              'y': [30, 10],
            },
            'spin': [-9999, 9999],
            'fade': 'yes',
          }),
        ),
      ).emitter!;
      expect(e.rate, 20);
      expect((e.lifeMin, e.lifeMax), (0.05, 3));
      expect((e.velocityXMin, e.velocityXMax), (-200, 200));
      expect((e.velocityYMin, e.velocityYMax), (10, 30));
      expect((e.spinMin, e.spinMax), (-720, 720));
      expect(e.fade, isFalse);
    });

    test(
      'a null anchor gives the default; extra velocity keys are ignored',
      () {
        final spec = lenient(
          block((b) {
            b['thumb'] = thumb({'anchor': null});
            b['emitter'] = emitter({
              'velocity': {
                'x': [0, 1],
                'y': [2, 3],
                'z': [0, 1],
              },
            });
          }),
        );
        expect((spec.thumb as SpriteThumb).anchorX, 0.5);
        expect((spec.thumb as SpriteThumb).anchorY, 0.5);
        expect(spec.emitter, isNotNull);
        expect(
          (spec.emitter!.velocityYMin, spec.emitter!.velocityYMax),
          (2, 3),
        );
      },
    );

    test('a rate of zero is raised, not dropped', () {
      final e = lenient(block((b) => b['emitter'] = emitter({'rate': 0})))
          .emitter!;
      expect(e.rate, 0.1);
    });
  });

  group('thumb motion and emitter follow', () {
    SeekbarSpec read(
      Map<String, Object?> over, {
      List<SkinWarning>? warnings,
      Map<String, Object?>? raw,
    }) => readSeekbarSpec(
      block((b) {
        b['thumb'] = raw ?? thumb(over);
      }),
      strict: false,
      onWarning: warnings?.add,
    );

    final lottie = <String, Object?>{
      'lottie': 'assets/t.json',
      'size': [16, 16],
    };

    test('strict and lenient read every key, image and Lottie', () {
      const keys = <String, Object?>{
        'bob': [2.5, 2.6],
        'sway': [6, 3.2],
        'bounce': [3, 0.5],
        'pulse': 0.3,
      };
      for (final base in [thumb(), lottie]) {
        final t = strictOk(block((b) => b['thumb'] = {...base, ...keys}))
            .thumb!;
        expect(t.bob, (amount: 2.5, seconds: 2.6));
        expect(t.sway, (amount: 6.0, seconds: 3.2));
        expect(t.bounce, (amount: 3.0, seconds: 0.5));
        expect(t.pulse, 0.3);
        final warnings = <SkinWarning>[];
        final l = read({}, raw: {...base, ...keys}, warnings: warnings).thumb!;
        expect(
          (l.bob, l.sway, l.bounce, l.pulse),
          (t.bob, t.sway, t.bounce, .3),
        );
        expect(warnings, isEmpty);
      }
      final plain = strictOk(block((b) => b['thumb'] = thumb())).thumb!;
      expect(
        (plain.bob, plain.sway, plain.bounce, plain.pulse),
        (null, null, null, 0),
      );
      expect(
        strictOk(block((b) => b['emitter'] = emitter())).emitter!.followMusic,
        isFalse,
      );
      expect(
        strictOk(block((b) => b['emitter'] = emitter({'follow': 'music'})))
            .emitter!
            .followMusic,
        isTrue,
      );
    });

    // key: (lowest amount, highest amount, lowest seconds, highest seconds)
    const ranges = {
      'bob': (0.0, 6.0, 1.0, 8.0),
      'sway': (0.0, 15.0, 1.0, 8.0),
      'bounce': (0.0, 6.0, 0.3, 1.0),
    };
    for (final MapEntry(key: key, value: (lo, hi, fast, slow))
        in ranges.entries) {
      SeekbarMotion? of(SeekbarThumb t) => switch (key) {
        'bob' => t.bob,
        'sway' => t.sway,
        _ => t.bounce,
      };
      test('$key is clamped with one warning a value, refused by strict', () {
        for (final (value, want) in [
          ([-1, 0], (amount: lo, seconds: fast)),
          ([99, -3], (amount: hi, seconds: fast)),
          ([1, 99], (amount: 1.0, seconds: slow)),
        ]) {
          final warnings = <SkinWarning>[];
          final spec = read({key: value}, warnings: warnings);
          expect(of(spec.thumb!), want, reason: '$value');
          expect(warnings, isNotEmpty);
          expect(warnings.map((w) => (w.path, w.problem)).toSet(), {
            ('seekbar.thumb.$key', SkinWarningProblem.outOfRange),
          });
          expect(
            strictProblem(block((b) => b['thumb'] = thumb({key: value})))
                .detail,
            'seekbar.thumb.$key',
          );
        }
      });

      test('a broken $key is left out, the thumb stays', () {
        for (final Object? value in [
          null,
          2,
          'x',
          [1],
          [1, 2, 3],
          [1, '2'],
          [double.nan, 2],
          [1, double.infinity],
        ]) {
          final warnings = <SkinWarning>[];
          final spec = read({key: value}, warnings: warnings);
          expect(spec.thumb, isNotNull, reason: '$value');
          expect(of(spec.thumb!), isNull, reason: '$value');
          expect(warnings.single.path, 'seekbar.thumb.$key');
          expect(warnings.single.problem, SkinWarningProblem.wrongType);
          expect(
            strictProblem(block((b) => b['thumb'] = thumb({key: value})))
                .detail,
            'seekbar.thumb.$key',
          );
        }
      });
    }

    test('pulse is clamped to 0..0.4 and a broken one is 0', () {
      for (final (Object? value, want) in [
        (-1, 0.0),
        (9, 0.4),
        ('x', 0.0),
        (double.nan, 0.0),
        (null, 0.0),
      ]) {
        final warnings = <SkinWarning>[];
        final spec = read({'pulse': value}, warnings: warnings);
        expect(spec.thumb!.pulse, want, reason: '$value');
        expect(warnings.single.path, 'seekbar.thumb.pulse');
        expect(
          strictProblem(block((b) => b['thumb'] = thumb({'pulse': value})))
              .detail,
          'seekbar.thumb.pulse',
        );
      }
    });

    test('grow is read, image and Lottie, and is [1, 1] without the key', () {
      for (final base in [thumb(), lottie]) {
        final b = {
          ...base,
          'grow': [0.375, 1],
        };
        expect(strictOk(block((m) => m['thumb'] = b)).thumb!.grow, (
          0.375,
          1.0,
        ));
        final warnings = <SkinWarning>[];
        expect(read({}, raw: b, warnings: warnings).thumb!.grow, (0.375, 1.0));
        expect(warnings, isEmpty);
        expect(strictOk(block((m) => m['thumb'] = base)).thumb!.grow, (
          1.0,
          1.0,
        ));
      }
      // Shrinking is allowed.
      expect(
        read({
          'grow': [1, 0.2],
        }).thumb!.grow,
        (1.0, 0.2),
      );
    });

    test('grow is clamped to 0.2..1, a broken one is left out', () {
      for (final (Object? value, want, problem) in [
        ([0, 9], (0.2, 1.0), SkinWarningProblem.outOfRange),
        ([9, -1], (1.0, 0.2), SkinWarningProblem.outOfRange),
        (null, (1.0, 1.0), SkinWarningProblem.wrongType),
        (0.5, (1.0, 1.0), SkinWarningProblem.wrongType),
        ([0.5], (1.0, 1.0), SkinWarningProblem.wrongType),
        ([0.5, '1'], (1.0, 1.0), SkinWarningProblem.wrongType),
        ([double.nan, 1], (1.0, 1.0), SkinWarningProblem.wrongType),
      ]) {
        final warnings = <SkinWarning>[];
        final spec = read({'grow': value}, warnings: warnings);
        expect(spec.thumb!.grow, want, reason: '$value');
        expect(warnings.single.path, 'seekbar.thumb.grow');
        expect(warnings.single.problem, problem, reason: '$value');
        expect(
          strictProblem(block((b) => b['thumb'] = thumb({'grow': value})))
              .detail,
          'seekbar.thumb.grow',
        );
      }
    });

    test('area is "bar" or nothing', () {
      SeekbarEmitter read(Object? value, List<SkinWarning> warnings) =>
          readSeekbarSpec(
            block((b) => b['emitter'] = emitter({'area': value})),
            strict: false,
            onWarning: warnings.add,
          ).emitter!;

      expect(
        strictOk(block((b) => b['emitter'] = emitter())).emitter!.overBar,
        isFalse,
      );
      expect(
        strictOk(block((b) => b['emitter'] = emitter({'area': 'bar'})))
            .emitter!
            .overBar,
        isTrue,
      );
      final none = <SkinWarning>[];
      expect(read('bar', none).overBar, isTrue);
      expect(none, isEmpty);
      for (final Object? value in ['thumb', 1, null]) {
        final warnings = <SkinWarning>[];
        expect(read(value, warnings).overBar, isFalse, reason: '$value');
        expect(warnings.single.path, 'seekbar.emitter.area');
        expect(
          strictProblem(block((b) => b['emitter'] = emitter({'area': value})))
              .detail,
          'seekbar.emitter.area',
        );
      }
    });

    test('a follow other than "music" is ignored, the emitter stays', () {
      for (final Object? value in ['beat', 1, null]) {
        final warnings = <SkinWarning>[];
        final spec = readSeekbarSpec(
          block((b) => b['emitter'] = emitter({'follow': value})),
          strict: false,
          onWarning: warnings.add,
        );
        expect(spec.emitter!.followMusic, isFalse, reason: '$value');
        expect(warnings.single.path, 'seekbar.emitter.follow');
        expect(
          strictProblem(block((b) => b['emitter'] = emitter({'follow': value})))
              .detail,
          'seekbar.emitter.follow',
        );
      }
    });
  });

  group('broken parts', () {
    test('a thumb that cannot be read is dropped, the base stays', () {
      for (final bad in <Object?>[
        5,
        thumb()..remove('size'),
        thumb({'image': '../x.png'}),
        thumb({'size': 'big'}),
        {
          'size': [8, 8],
        },
      ]) {
        final spec = lenient(block((b) => b['thumb'] = bad));
        expect(spec.thumb, isNull, reason: '$bad');
        expect(spec.track, isA<FlatTrack>());
      }
    });

    test('an emitter missing a required key is dropped', () {
      for (final key in ['rate', 'life', 'velocity', 'size', 'image']) {
        final spec = lenient(
          block((b) => b['emitter'] = emitter()..remove(key)),
        );
        expect(spec.emitter, isNull, reason: key);
      }
    });

    test('a bad colour is ignored', () {
      final spec = lenient(
        block((b) => b['colors'] = {'primary': 'nope', 'secondary': '#112233'}),
      );
      expect(spec.primary, isNull);
      expect(spec.secondary, isA<SkinRgbColor>());
    });

    test('a bad track option falls back to its default', () {
      final t =
          lenient(
                block(
                  (b) => b['track'] = {
                    'kind': 'squig',
                    'amplitude': 'huge',
                    'motion': 'still',
                  },
                ),
              ).track
              as SquigTrack;
      expect(t.amplitude, SquiggleAmplitude.mid);
      expect(t.motion, SquiggleMotion.still);
    });

    test('an unreadable track is the default flat track', () {
      for (final bad in <Object?>[
        null,
        3,
        {'kind': 'nope'},
        <String, Object?>{},
      ]) {
        final spec = lenient({'track': bad});
        expect(spec.track, isA<FlatTrack>(), reason: '$bad');
      }
      expect(lenient({}).track, isA<FlatTrack>());
    });

    test('a block that is not an object never throws', () {
      for (final bad in <Object?>[null, 'x', 1, <Object?>[]]) {
        expect(lenient(bad).track, isA<FlatTrack>());
      }
    });
  });
}
