import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:kanaru_ui/src/widgets/media/flat_effects_painter.dart';
import 'package:kanaru_ui/src/widgets/media/seek_clock.dart';
import 'package:kanaru_ui/src/widgets/media/squiggle_painter.dart';
import 'package:kanaru_ui/src/widgets/media/wave_style.dart';
import 'package:kanaru_ui/src/widgets/media/waveform_painter.dart'
    show WaveformBandPainter;
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';
import '../support/paint_probe.dart';

const _red = Color(0xFFFF0000);
const _blue = Color(0xFF0000FF);
const _custom = KSeekColors(a: _red, b: _blue);
const _total = Duration(seconds: 100);

T _painterOf<T extends CustomPainter>(WidgetTester tester, Type under) => tester
    .widgetList<CustomPaint>(
      find.descendant(
        of: find.byType(under),
        matching: find.byType(CustomPaint),
      ),
    )
    .map((c) => c.painter)
    .whereType<T>()
    .single;

void main() {
  final scheme = buildKanaruTheme(brightness: Brightness.light).colorScheme;

  group('wave', () {
    Future<WaveStyle> style(WidgetTester tester, KWaveLook look) async {
      await tester.pumpWidget(
        host(
          Center(
            child: SizedBox(
              width: 200,
              child: KWaveformSeekBar(
                position: const Duration(seconds: 20),
                duration: _total,
                status: KWaveformStatus.ready,
                look: look,
                levels: Uint8List.fromList(List.generate(100, (i) => i * 2)),
                onSeek: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      return tester
          .widget<CustomPaint>(find.byKey(waveformBandKey))
          .painter!
          .let((p) => (p as WaveformBandPainter).style);
    }

    testWidgets('no colours: the palette is the theme\'s', (tester) async {
      final s = await style(tester, const KWaveLook());
      expect(s.palette.primary, scheme.primary);
      expect(s.palette.tertiary, scheme.tertiary);
      expect(s.palette.outline, scheme.outlineVariant);
    });

    testWidgets('colours reach the palette, the rest line stays themed', (
      tester,
    ) async {
      final s = await style(tester, const KWaveLook(colors: _custom));
      expect(s.palette.primary, _red);
      expect(s.palette.tertiary, _blue);
      expect(s.palette.outline, scheme.outlineVariant);
    });

    test('recorded pictures are keyed by the colours', () {
      WaveStyle of(KSeekColors? c, {KSeekFeedback fb = KSeekFeedback.off}) =>
          WaveStyle(
            kind: KSeekKind.bars,
            look: KWaveLook(
              played: KWavePlayed.gradient,
              feedback: fb,
              colors: c,
            ),
            palette: WavePalette(
              primary: c?.a ?? scheme.primary,
              tertiary: c?.b ?? scheme.tertiary,
              outline: scheme.outlineVariant,
            ),
          );
      expect(of(_custom).recorded, isNot(of(null).recorded));
      expect(
        of(_custom).recorded,
        of(_custom, fb: KSeekFeedback.lens).recorded,
      );
      expect(
        of(_custom).recorded,
        isNot(of(const KSeekColors(a: _red, b: Color(0xFF00FF00))).recorded),
      );
    });
  });

  group('squiggle', () {
    Future<PaintProbe> draw(
      WidgetTester tester, {
      required KSquiggleLook look,
      SquigglePaintCache? cache,
      Color secondary = _blue,
    }) async {
      final clock = SeekClock(tester)
        ..configure(target: 0, usesTime: false, instant: true);
      addTearDown(clock.dispose);
      return PaintProbe.of(
        tester,
        SquigglePainter(
          progress: 0.9,
          look: look,
          primary: _red,
          secondary: secondary,
          surface: Colors.white,
          cache: cache ?? SquigglePaintCache(),
          clock: clock,
          showThumb: false,
        ),
        const Size(200, 56),
      );
    }

    testWidgets('solid: the played line is colour A all along', (tester) async {
      final p = await draw(tester, look: const KSquiggleLook());
      expect(p.red(10, 28), 255);
      expect(p.blue(10, 28), 0);
      expect(p.red(170, 28), 255);
      expect(p.blue(170, 28), 0);
    });

    testWidgets('gradient: A at the start, B towards the end of the track', (
      tester,
    ) async {
      final p = await draw(tester, look: const KSquiggleLook(gradient: true));
      expect(p.red(4, 28), greaterThan(240));
      expect(p.blue(4, 28), lessThan(15));
      expect(p.blue(170, 28), greaterThan(p.red(170, 28)));
    });

    test('the shader is reused for equal width and colours', () {
      final cache = SquigglePaintCache();
      final s = cache.gradient(200, _red, _blue);
      expect(cache.gradient(200, _red, _blue), same(s));
      expect(cache.gradient(180, _red, _blue), isNot(same(s)));
      final t = cache.gradient(180, _red, _blue);
      expect(cache.gradient(180, _red, Colors.green), isNot(same(t)));
    });

    testWidgets('the widget feeds look colours to the painter', (tester) async {
      Future<SquigglePainter> pump(KSquiggleLook look) async {
        await tester.pumpWidget(
          host(
            Center(
              child: SizedBox(
                width: 200,
                child: KSquiggleSeekBar(
                  position: const Duration(seconds: 50),
                  duration: _total,
                  look: look,
                  onSeek: (_) {},
                ),
              ),
            ),
          ),
        );
        return _painterOf<SquigglePainter>(tester, KSquiggleTrack);
      }

      var p = await pump(const KSquiggleLook());
      expect((p.primary, p.secondary), (scheme.primary, scheme.tertiary));
      p = await pump(const KSquiggleLook(colors: _custom, gradient: true));
      expect((p.primary, p.secondary), (_red, _blue));
    });
  });

  group('flat', () {
    Future<FlatSeekPainter> pump(WidgetTester tester, Widget bar) async {
      await tester.pumpWidget(
        host(Center(child: SizedBox(width: 200, child: bar))),
      );
      await tester.pump(const Duration(milliseconds: 200));
      return _painterOf<FlatSeekPainter>(tester, KFlatSeekTrack);
    }

    testWidgets('colours reach the painter; none keeps the theme', (
      tester,
    ) async {
      Widget bar(KFlatLook look) => KFlatStyledSeekBar(
        position: const Duration(seconds: 50),
        duration: _total,
        look: look,
        onSeek: (_) {},
      );
      var p = await pump(tester, bar(const KFlatLook()));
      expect((p.primary, p.tertiary), (scheme.primary, scheme.tertiary));
      p = await pump(
        tester,
        bar(const KFlatLook(colors: _custom, played: KFlatPlayed.gradient)),
      );
      expect((p.primary, p.tertiary), (_red, _blue));
    });

    testWidgets('the plain bar of the mini player never takes colours', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          Center(
            child: SizedBox(
              width: 200,
              child: KSeekBar(
                position: const Duration(seconds: 50),
                duration: _total,
                onSeek: (_) {},
              ),
            ),
          ),
        ),
      );
      final p = _painterOf<FlatSeekPainter>(tester, KSeekBar);
      expect(p.look.colors, isNull);
      expect((p.primary, p.tertiary), (scheme.primary, scheme.tertiary));
    });
  });
}

extension<T> on T {
  R let<R>(R Function(T) f) => f(this);
}
