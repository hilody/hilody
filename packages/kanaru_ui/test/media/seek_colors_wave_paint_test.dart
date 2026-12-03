import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:kanaru_ui/src/widgets/media/wave_style.dart';
import 'package:kanaru_ui/src/widgets/media/waveform_painter.dart'
    show WaveformBandPainter, WaveformPictures;
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';
import '../support/paint_probe.dart';

const _red = Color(0xFFFF0000);
const _blue = Color(0xFF0000FF);
const _custom = KSeekColors(a: _red, b: _blue);

const _size = Size(240, 72);
const _count = 40;

// Alternating tall and short bars: even columns tall, odd columns short.
final _heights = [for (var j = 0; j < _count; j++) j.isEven ? 40.0 : 6.0];

/// Draws every bar as played, straight on a canvas.
Future<PaintProbe> _draw(
  WidgetTester tester,
  KSeekKind kind,
  KWavePlayed played,
) {
  final style = WaveStyle(
    kind: kind,
    look: KWaveLook(played: played, colors: _custom),
    palette: WavePalette(
      primary: _custom.a,
      tertiary: _custom.b,
      outline: Colors.grey,
    ),
  );
  return PaintProbe.of(
    tester,
    WaveformBandPainter(
      progress: 1,
      inset: 0,
      devicePixelRatio: 1,
      style: style,
      focusColor: Colors.black,
      heights: _heights,
    ),
    _size,
  );
}

/// The colour at the top of the shape in the column of bar [j].
({int red, int blue}) _topOf(PaintProbe p, int j) {
  final offset = waveformBarsOffset(
    count: _count,
    width: _size.width,
    inset: 0,
    barWidth: KWaveDensity.mid.barWidth,
    barGap: KWaveDensity.mid.barGap,
  );
  final x =
      (offset + j * (KWaveDensity.mid.barWidth + KWaveDensity.mid.barGap))
          .round() +
      1;
  for (var y = 0; y < _size.height.toInt(); y++) {
    if (p.alpha(x, y) >= 100) return (red: p.red(x, y), blue: p.blue(x, y));
  }
  fail('nothing is drawn in the column of bar $j');
}

void main() {
  for (final kind in KSeekKind.values) {
    group('${kind.name} paints with the colours', () {
      testWidgets('solid: colour A everywhere', (tester) async {
        final p = await _draw(tester, kind, KWavePlayed.single);
        for (final j in [0, 2, 3, _count - 1]) {
          final c = _topOf(p, j);
          expect(c.red, greaterThan(240), reason: 'bar $j');
          expect(c.blue, lessThan(15), reason: 'bar $j');
        }
      });

      testWidgets('gradient: A at the start, B at the end', (tester) async {
        final p = await _draw(tester, kind, KWavePlayed.gradient);
        final start = _topOf(p, 0);
        final end = _topOf(p, _count - 1);
        expect(start.red, greaterThan(start.blue + 150));
        expect(end.blue, greaterThan(end.red + 150));
      });

      testWidgets('height: tall bars take A, short bars take B', (
        tester,
      ) async {
        final p = await _draw(tester, kind, KWavePlayed.height);
        final tall = _topOf(p, 20);
        final short = _topOf(p, 21);
        expect(tall.red, greaterThan(tall.blue), reason: 'tall');
        expect(short.blue, greaterThan(short.red), reason: 'short');
      });
    });
  }

  group('the picture is recorded again for a new palette only', () {
    // One list, as the player keeps it: new levels record again by design.
    final levels = Uint8List.fromList(List.generate(100, (i) => i * 2));
    Widget bar(KWaveLook look) => host(
      Center(
        child: SizedBox(
          width: 200,
          child: KWaveformSeekBar(
            position: const Duration(seconds: 20),
            duration: const Duration(seconds: 100),
            status: KWaveformStatus.ready,
            look: look,
            levels: levels,
            onSeek: (_) {},
          ),
        ),
      ),
    );

    testWidgets('new colours record once, the same look does not', (
      tester,
    ) async {
      await tester.pumpWidget(bar(const KWaveLook(played: KWavePlayed.height)));
      await tester.pump(const Duration(seconds: 1));
      final first = WaveformPictures.recordings;

      await tester.pumpWidget(
        bar(const KWaveLook(played: KWavePlayed.height, colors: _custom)),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(WaveformPictures.recordings, first + 1);

      // The same look again, rebuilt: nothing is recorded.
      await tester.pumpWidget(
        bar(const KWaveLook(played: KWavePlayed.height, colors: _custom)),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(WaveformPictures.recordings, first + 1);

      // Only the second colour changes: recorded again.
      await tester.pumpWidget(
        bar(
          const KWaveLook(
            played: KWavePlayed.height,
            colors: KSeekColors(a: _red, b: Color(0xFF00FF00)),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(WaveformPictures.recordings, first + 2);
    });
  });
}
