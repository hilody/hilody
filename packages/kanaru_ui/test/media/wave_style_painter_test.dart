import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:kanaru_ui/src/widgets/media/wave_style.dart';
import 'package:kanaru_ui/src/widgets/media/wave_style_painter.dart';
import 'package:kanaru_ui/src/widgets/media/waveform_painter.dart';

const _size = Size(364, seekBandHeight);
const _palette = WavePalette(
  primary: Color(0xFF3355CC),
  tertiary: Color(0xFFCC5533),
  outline: Color(0xFF888888),
);

List<double> _heights(int n) => [
  for (var i = 0; i < n; i++) 3 + (i % 10) * 2.9,
];

/// Alpha (0..255) of the pixel at ([x], [y]) of [shapes] drawn on a [size]
/// canvas at scale 1.
Future<int> _alphaAt(
  WidgetTester tester,
  WaveStyle style, {
  required bool played,
  required int x,
  required int y,
  required Size size,
  double height = 30,
  double opacity = 1,
}) async {
  final n = waveformBarCount(
    size.width - 12,
    barWidth: style.barWidth,
    barGap: style.barGap,
  );
  final recorder = ui.PictureRecorder();
  paintWaveShapes(
    Canvas(recorder),
    style: style,
    size: size,
    inset: seekInset,
    devicePixelRatio: 1,
    heights: List.filled(n, height),
    played: played,
    opacity: opacity,
  );
  final picture = recorder.endRecording();
  final alpha = await tester.runAsync(() async {
    final image = await picture.toImage(size.width.ceil(), size.height.ceil());
    final data = (await image.toByteData())!;
    image.dispose();
    return data.getUint8((y * size.width.ceil() + x) * 4 + 3);
  });
  picture.dispose();
  return alpha!;
}

/// RGBA bytes (straight alpha, row major) of what [draw] paints on a [size]
/// canvas at scale 1.
Future<Uint8List> _render(
  WidgetTester tester,
  Size size,
  void Function(Canvas canvas) draw,
) async {
  final recorder = ui.PictureRecorder();
  draw(Canvas(recorder));
  final picture = recorder.endRecording();
  final bytes = await tester.runAsync(() async {
    final image = await picture.toImage(size.width.ceil(), size.height.ceil());
    final data = (await image.toByteData())!;
    image.dispose();
    return data.buffer.asUint8List();
  });
  picture.dispose();
  return bytes!;
}

/// The pixel ([x], [y]) of [rgba] as [r, g, b, a], colour channels straight
/// (the image bytes are premultiplied).
List<int> _px(Uint8List rgba, int width, int x, int y) {
  final i = (y * width + x) * 4;
  final a = rgba[i + 3];
  int straight(int c) => a == 0 ? 0 : math.min(255, (c * 255 / a).round());
  return [straight(rgba[i]), straight(rgba[i + 1]), straight(rgba[i + 2]), a];
}

/// Matches an [r, g, b] reading to [c] within [tolerance] per channel.
Matcher _nearRgb(Color c, [int tolerance = 30]) => predicate<List<int>>(
  (p) =>
      (p[0] - (c.r * 255).round()).abs() <= tolerance &&
      (p[1] - (c.g * 255).round()).abs() <= tolerance &&
      (p[2] - (c.b * 255).round()).abs() <= tolerance,
  'is within $tolerance of $c',
);

WaveStyle _style(KSeekKind kind, KWaveLook look) =>
    WaveStyle(kind: kind, look: look, palette: _palette);

int _a(double alpha) => (alpha * 255).round();

void main() {
  group('alpha of what is drawn', () {
    // Band 57 dp tall: the centre line sits on a pixel edge.
    const size = Size(120, 57);
    const midY = 28;

    for (final kind in [KSeekKind.bars]) {
      for (final played in KWavePlayed.values) {
        testWidgets('${kind.name} ${played.name}: played .85, dim .35', (
          tester,
        ) async {
          final style = _style(kind, KWaveLook(played: played));
          // The bar centre of bar 11 (offset 6 + 11 * 5 + 1) for the bars.
          final x = 6 + 11 * 5 + 1;
          expect(
            await _alphaAt(
              tester,
              style,
              played: true,
              x: x,
              y: midY,
              size: size,
            ),
            closeTo(_a(0.85), 2),
          );
          expect(
            await _alphaAt(
              tester,
              style,
              played: false,
              x: x,
              y: midY,
              size: size,
            ),
            closeTo(_a(0.35), 2),
          );
        });
      }
    }

    // The line kind with a constant bar height of 30: the curve is flat, so
    // its y is known.
    final base = waveLineBaseline(size.height);
    final top =
        base -
        waveLineRise(
          waveBarHeight(30, 1, size.height),
          math.min(waveformMaxExtent, size.height - 24),
          base,
        );
    final onCurve = top.floor();
    final inWash = (top + 3).round();

    for (final played in KWavePlayed.values) {
      testWidgets('line ${played.name}: stroke .85 / .35, wash .22', (
        tester,
      ) async {
        final style = _style(KSeekKind.line, KWaveLook(played: played));
        Future<int> at(bool isPlayed, int y) =>
            _alphaAt(tester, style, played: isPlayed, x: 60, y: y, size: size);
        // The wash is under the stroke's lower half, so it adds a little.
        expect(await at(true, onCurve), inInclusiveRange(_a(0.85), _a(0.9)));
        expect(await at(false, onCurve), inInclusiveRange(_a(0.35), _a(0.45)));
        expect(await at(true, inWash), closeTo(_a(0.22), 2));
        expect(await at(false, inWash), closeTo(_a(0.35 * 0.22 / 0.85), 2));
      });
    }

    testWidgets(
      'line is one-sided: nothing above the curve or below the rule',
      (tester) async {
        final style = _style(KSeekKind.line, const KWaveLook());
        Future<int> at(int y) =>
            _alphaAt(tester, style, played: true, x: 60, y: y, size: size);
        expect(await at(onCurve - 3), 0);
        // The rule sits just under the baseline; the mirrored half is empty.
        expect(
          await at((base + waveformLineRuleOffset).floor()),
          greaterThan(0),
        );
        expect(await at((base + 5).ceil()), 0);
        expect(await at(size.height.toInt() - 1), 0);
      },
    );

    // Colour of the line kind, read off the drawn pixels (flat curve).
    Future<Uint8List> lineBytes(WidgetTester tester, KWavePlayed played) {
      final style = _style(KSeekKind.line, KWaveLook(played: played));
      final n = waveformBarCount(
        size.width - 12,
        barWidth: style.barWidth,
        barGap: style.barGap,
      );
      return _render(
        tester,
        size,
        (canvas) => paintWaveShapes(
          canvas,
          style: style,
          size: size,
          inset: seekInset,
          devicePixelRatio: 1,
          heights: List.filled(n, 30),
          played: true,
        ),
      );
    }

    testWidgets('line single: the stroke is the primary colour', (
      tester,
    ) async {
      final b = await lineBytes(tester, KWavePlayed.single);
      final w = size.width.ceil();
      expect(_px(b, w, 15, onCurve), _nearRgb(_palette.primary));
      expect(_px(b, w, 105, onCurve), _nearRgb(_palette.primary));
    });

    testWidgets('line gradient: primary on the left, tertiary on the right', (
      tester,
    ) async {
      final b = await lineBytes(tester, KWavePlayed.gradient);
      final w = size.width.ceil();
      expect(_px(b, w, 12, onCurve), _nearRgb(_palette.primary));
      expect(_px(b, w, 108, onCurve), _nearRgb(_palette.tertiary));
    });

    testWidgets('line height: tertiary at the baseline, primary at the top', (
      tester,
    ) async {
      final b = await lineBytes(tester, KWavePlayed.height);
      final w = size.width.ceil();
      expect(_px(b, w, 60, onCurve), _nearRgb(_palette.primary));
      // Wash right above the baseline.
      expect(_px(b, w, 60, base.floor() - 2), _nearRgb(_palette.tertiary));
    });

    testWidgets('line seam: played left of the edge, rest right of it', (
      tester,
    ) async {
      final style = _style(KSeekKind.line, const KWaveLook());
      final n = waveformBarCount(
        size.width - 12,
        barWidth: style.barWidth,
        barGap: style.barGap,
      );
      final heights = List.filled(n, 30.0);
      final inner = size.width - 2 * seekInset;
      final edge = snapToDevicePixel(seekInset + 0.5 * inner, 1).round();
      final w = size.width.ceil();
      final both = await _render(
        tester,
        size,
        (canvas) => WaveformBandPainter(
          progress: 0.5,
          inset: seekInset,
          devicePixelRatio: 1,
          style: style,
          focusColor: const Color(0xFFFFFFFF),
          heights: heights,
        ).paint(canvas, size),
      );
      Future<Uint8List> alone(bool played) => _render(
        tester,
        size,
        (canvas) => paintWaveShapes(
          canvas,
          style: style,
          size: size,
          inset: seekInset,
          devicePixelRatio: 1,
          heights: heights,
          played: played,
        ),
      );
      final playedOnly = await alone(true);
      final restOnly = await alone(false);
      for (var y = 0; y < size.height.ceil(); y++) {
        expect(
          _px(both, w, edge - 1, y)[3],
          closeTo(_px(playedOnly, w, edge - 1, y)[3], 1),
          reason: 'played column, y $y',
        );
        expect(
          _px(both, w, edge, y)[3],
          closeTo(_px(restOnly, w, edge, y)[3], 1),
          reason: 'rest column, y $y',
        );
      }
      expect(_px(both, w, edge - 1, onCurve)[3], greaterThan(_a(0.8)));
      expect(_px(both, w, edge, onCurve)[3], lessThan(_a(0.5)));
      expect(_px(both, w, edge, onCurve)[3], greaterThan(0));
      expect(_px(both, w, edge, inWash)[3], greaterThan(0));
    });

    testWidgets('line then bars: the shared paint is reset', (tester) async {
      final n = waveformBarCount(size.width - 12, barWidth: 3, barGap: 2);
      final heights = List.filled(n, 30.0);
      final line = _style(
        KSeekKind.line,
        const KWaveLook(played: KWavePlayed.height),
      );
      for (final rest in KWaveRest.values) {
        if (rest == KWaveRest.hidden) continue;
        final bars = _style(KSeekKind.bars, KWaveLook(rest: rest));
        void drawBars(Canvas canvas) => paintWaveShapes(
          canvas,
          style: bars,
          size: size,
          inset: seekInset,
          devicePixelRatio: 1,
          heights: heights,
          played: false,
        );
        final fresh = await _render(tester, size, drawBars);
        // Draw the line first (its state stays in the shared paint).
        await _render(
          tester,
          size,
          (canvas) => paintWaveShapes(
            canvas,
            style: line,
            size: size,
            inset: seekInset,
            devicePixelRatio: 1,
            heights: heights,
            played: true,
          ),
        );
        final after = await _render(tester, size, drawBars);
        expect(after, fresh, reason: 'bars ${rest.name} after a line');
      }
    });

    testWidgets('line outline rest: stroke only, interior empty', (
      tester,
    ) async {
      final style = _style(
        KSeekKind.line,
        const KWaveLook(played: KWavePlayed.gradient, rest: KWaveRest.outline),
      );
      // A flat height that puts the 1.2 dp stroke exactly on one pixel row
      // (the curve then sits at y 5.5), so the full outline alpha is read.
      const flat = 31.25;
      final centred =
          base -
          waveLineRise(
            waveBarHeight(flat, 1, size.height),
            math.min(waveformMaxExtent, size.height - 24),
            base,
          );
      expect(centred, closeTo(5.5, 0.01));
      Future<int> at(int y) => _alphaAt(
        tester,
        style,
        played: false,
        x: 60,
        y: y,
        size: size,
        height: flat,
      );
      expect(await at(centred.floor()), closeTo(_a(0.55), 2));
      expect(await at(inWash), 0, reason: 'no wash');
      expect(
        await at((base + waveformLineRuleOffset).floor()),
        0,
        reason: 'no rule',
      );
    });

    testWidgets('line: touch factors raise the curve', (tester) async {
      final style = _style(KSeekKind.line, const KWaveLook());
      final heights = List.filled(20, 20.0);
      double topOf(Float32List? factors) {
        final b = waveLinePath(
          style: style,
          size: size,
          inset: seekInset,
          heights: heights,
          factors: factors,
        ).getBounds();
        return b.top;
      }

      expect(
        topOf(Float32List.fromList(List.filled(20, 1.5))),
        lessThan(topOf(null)),
      );
    });

    testWidgets('bars outline rest: the stroke is 0.55, the inside clear', (
      tester,
    ) async {
      final style = _style(
        KSeekKind.bars,
        const KWaveLook(rest: KWaveRest.outline),
      );
      // Bar 11 spans x 61..64; its left edge column is at x 61.
      expect(
        await _alphaAt(tester, style, played: false, x: 62, y: 28, size: size),
        0,
      );
      expect(
        await _alphaAt(tester, style, played: false, x: 62, y: 13, size: size),
        greaterThan(0),
      );
    });

    testWidgets('hidden rest draws nothing, the thin line is .9', (
      tester,
    ) async {
      final style = _style(
        KSeekKind.bars,
        const KWaveLook(rest: KWaveRest.hidden),
      );
      expect(
        await _alphaAt(tester, style, played: false, x: 62, y: 28, size: size),
        0,
      );
      final recorder = ui.PictureRecorder();
      paintRestLine(
        Canvas(recorder),
        style: style,
        size: size,
        inset: seekInset,
        from: 40,
      );
      final picture = recorder.endRecording();
      final alpha = await tester.runAsync(() async {
        final image = await picture.toImage(120, 57);
        final data = (await image.toByteData())!;
        image.dispose();
        return [
          data.getUint8((28 * 120 + 80) * 4 + 3),
          data.getUint8((28 * 120 + 20) * 4 + 3),
          data.getUint8((28 * 120 + 116) * 4 + 3),
        ];
      });
      picture.dispose();
      expect(alpha![0], closeTo(_a(0.9), 2));
      expect(alpha[1], 0, reason: 'before the position');
      expect(alpha[2], 0, reason: 'inside the right inset');
    });

    testWidgets('hidden rest line of the line kind sits on its baseline', (
      tester,
    ) async {
      final style = _style(
        KSeekKind.line,
        const KWaveLook(rest: KWaveRest.hidden),
      );
      final recorder = ui.PictureRecorder();
      paintRestLine(
        Canvas(recorder),
        style: style,
        size: size,
        inset: seekInset,
        from: 40,
      );
      final picture = recorder.endRecording();
      final baseY = waveLineBaseline(size.height);
      final row = baseY.floor();
      // The 1 dp rule is centred on the baseline: the share of the row it
      // covers scales the alpha.
      final cover = (baseY + 0.5) - row;
      final alpha = await tester.runAsync(() async {
        final image = await picture.toImage(120, 57);
        final data = (await image.toByteData())!;
        image.dispose();
        return [
          data.getUint8((row * 120 + 80) * 4 + 3),
          data.getUint8((28 * 120 + 80) * 4 + 3),
        ];
      });
      picture.dispose();
      expect(alpha![0], inInclusiveRange(_a(0.8) * cover, _a(0.9) * cover + 2));
      expect(alpha[1], 0, reason: 'not on the centre line');
    });

    testWidgets('mirror: the reflection is 40 % of the bar alpha', (
      tester,
    ) async {
      final style = _style(KSeekKind.mirror, const KWaveLook());
      // Baseline 37.5 (band 56.8), reflection from 39.5 down about 12 dp.
      const mirrorSize = Size(120, 56.8);
      expect(
        await _alphaAt(
          tester,
          style,
          played: true,
          x: 62,
          y: 44,
          size: mirrorSize,
        ),
        closeTo(_a(0.85 * 0.4), 2),
      );
      expect(
        await _alphaAt(
          tester,
          style,
          played: true,
          x: 62,
          y: 30,
          size: mirrorSize,
        ),
        closeTo(_a(0.85), 2),
      );
    });

    testWidgets('opacity scales the alpha', (tester) async {
      final style = _style(KSeekKind.bars, const KWaveLook());
      expect(
        await _alphaAt(
          tester,
          style,
          played: true,
          x: 62,
          y: 28,
          size: size,
          opacity: 0.5,
        ),
        closeTo(_a(0.85 * 0.5), 2),
      );
    });
  });

  group('geometry', () {
    test('a dot column has max(1, round(h / step)) dots', () {
      // mid: width 3 -> diameter 3, gap 2 -> step 5
      expect(waveDotStep(barWidth: 3, barGap: 2), 5);
      expect(waveDotCount(3, barWidth: 3, barGap: 2), 1);
      expect(waveDotCount(32, barWidth: 3, barGap: 2), 6);
      // dense: width 2 -> diameter 2.5, gap 1 -> 1.5, step 4
      expect(waveDotStep(barWidth: 2, barGap: 1), 4);
      expect(waveDotCount(32, barWidth: 2, barGap: 1), 8);
      // loose: width 4, gap 3 -> step 7
      expect(waveDotCount(32, barWidth: 4, barGap: 3), 5);
      expect(waveDotCount(0, barWidth: 4, barGap: 3), 1);
    });

    test('the mirror stands on 66 % of the band and keeps its headroom', () {
      final base = waveMirrorBaseline(56);
      expect(base, closeTo(36.96, 1e-9));
      expect(waveMirrorRise(32, 32, base), closeTo(base - 4, 1e-9));
      expect(waveMirrorRise(3, 32, base), closeTo(3 / 32 * (base - 4), 1e-9));
      // A feedback-grown bar cannot rise above the band.
      expect(waveMirrorRise(54, 32, base), lessThanOrEqualTo(base - 2));
    });

    test('a bar never grows past the band less 2 dp', () {
      expect(waveBarHeight(32, 2.2, 56), 54);
      expect(waveBarHeight(32, 1.7, 56), 54);
      expect(waveBarHeight(20, 1, 56), 20);
      expect(waveBarHeight(20, 0.35, 56), closeTo(7, 1e-9));
    });
  });

  group('paintWaveShapes', () {
    final kinds = KSeekKind.values;
    final densities = KWaveDensity.values;

    for (final kind in kinds) {
      for (final density in densities) {
        for (final played in KWavePlayed.values) {
          for (final rest in KWaveRest.values) {
            test(
              '${kind.name} ${density.name} ${played.name} ${rest.name}',
              () {
                final style = WaveStyle(
                  kind: kind,
                  look: KWaveLook(density: density, played: played, rest: rest),
                  palette: _palette,
                );
                final n = waveformBarCount(
                  _size.width - 12,
                  barWidth: density.barWidth,
                  barGap: density.barGap,
                );
                final factors = Float32List(n)..fillRange(0, n, 2.2);
                for (final f in [null, factors]) {
                  for (final isPlayed in [true, false]) {
                    final recorder = ui.PictureRecorder();
                    paintWaveShapes(
                      Canvas(recorder),
                      style: style,
                      size: _size,
                      inset: seekInset,
                      devicePixelRatio: 2,
                      heights: _heights(n),
                      played: isPlayed,
                      factors: f,
                      opacity: 0.5,
                    );
                    recorder.endRecording().dispose();
                  }
                }
              },
            );
          }
        }
      }
    }

    test('no bars draws nothing and does not throw', () {
      final recorder = ui.PictureRecorder();
      paintWaveShapes(
        Canvas(recorder),
        style: const WaveStyle(
          kind: KSeekKind.line,
          look: KWaveLook(),
          palette: _palette,
        ),
        size: _size,
        inset: seekInset,
        devicePixelRatio: 1,
        heights: const [],
        played: true,
      );
      recorder.endRecording().dispose();
    });
  });

  group('WaveStyle', () {
    test('equal by kind, look and colours', () {
      const a = WaveStyle(
        kind: KSeekKind.dots,
        look: KWaveLook(density: KWaveDensity.dense),
        palette: _palette,
      );
      const b = WaveStyle(
        kind: KSeekKind.dots,
        look: KWaveLook(density: KWaveDensity.dense),
        palette: _palette,
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(
        a,
        isNot(
          const WaveStyle(
            kind: KSeekKind.bars,
            look: KWaveLook(density: KWaveDensity.dense),
            palette: _palette,
          ),
        ),
      );
    });

    test('a change of look or colour records the pictures again', () {
      final pictures = WaveformPictures();
      addTearDown(pictures.dispose);
      final extents = _heights(60);
      WaveformPicturesKey key(WaveStyle style) => (
        extents: extents,
        size: _size,
        inset: seekInset,
        devicePixelRatio: 1,
        style: style,
      );
      const base = WaveStyle(
        kind: KSeekKind.bars,
        look: KWaveLook(),
        palette: _palette,
      );
      final before = WaveformPictures.recordings;
      pictures.pair(key(base));
      pictures.pair(key(base));
      expect(WaveformPictures.recordings, before + 1);
      pictures.pair(
        key(
          const WaveStyle(
            kind: KSeekKind.bars,
            look: KWaveLook(played: KWavePlayed.gradient),
            palette: _palette,
          ),
        ),
      );
      pictures.pair(
        key(
          const WaveStyle(
            kind: KSeekKind.mirror,
            look: KWaveLook(played: KWavePlayed.gradient),
            palette: _palette,
          ),
        ),
      );
      expect(WaveformPictures.recordings, before + 3);
    });
  });

  group('the 72 dp band', () {
    test('the wave zone sits in the middle with 15 dp above and below', () {
      expect(seekBandHeight, 72);
      expect(waveformMaxExtent, 42);
      expect((seekBandHeight - waveformMaxExtent) / 2, 15);
    });

    test('the baselines are shares of the band', () {
      expect(waveLineBaseline(seekBandHeight), closeTo(0.88 * 72, 1e-9));
      expect(waveMirrorBaseline(seekBandHeight), closeTo(0.66 * 72, 1e-9));
      // The reflection stays inside the band.
      final reflection =
          waveMirrorBaseline(seekBandHeight) +
          waveformReflectionOffset +
          waveformReflectionHeight * waveformMaxExtent;
      expect(reflection, lessThan(seekBandHeight));
    });

    test('a feedback-grown bar is clamped to the band minus 2', () {
      expect(waveBarHeight(42, 1.7, seekBandHeight), 70);
      expect(waveBarHeight(42, 1, seekBandHeight), 42);
    });

    test('squiggle amplitudes are shares of the wave zone', () {
      expect(KSquiggleAmplitude.low.dp, closeTo(2.5 / 32 * 42, 1e-9));
      expect(KSquiggleAmplitude.mid.dp, closeTo(4.5 / 32 * 42, 1e-9));
      expect(KSquiggleAmplitude.high.dp, closeTo(7 / 32 * 42, 1e-9));
      expect(
        KSquiggleAmplitude.high.dp,
        lessThan(seekBandHeight / 2 - 4),
        reason: 'the tallest wave and its 4 dp stroke stay inside the band',
      );
    });
  });
}
