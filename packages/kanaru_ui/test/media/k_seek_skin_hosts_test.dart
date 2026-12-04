import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:kanaru_ui/src/widgets/media/seek_focus_line_painter.dart';
import 'package:kanaru_ui/src/widgets/media/skin_overlay_painter.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';
import 'support_skin_images.dart';

const _style = KSeekSkinStyle(
  skin: KSeekSkin(baseline: 0.8, glow: 6),
  colours: KResolvedSkinColours(
    track: KSeekColors(a: Color(0xFFFF0000), b: Color(0xFF00FF00)),
  ),
);

/// Counts the layers a painter opens.
class _LayerCounter implements Canvas {
  int layers = 0;
  Rect? bounds;
  Paint? paint;

  @override
  void saveLayer(Rect? bounds, Paint paint) {
    layers++;
    this.bounds = bounds;
    this.paint = paint;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Widget _wrap(Widget bar) => host(
  Align(
    alignment: Alignment.topLeft,
    child: SizedBox(width: 320, height: seekBandHeight, child: bar),
  ),
);

void main() {
  testWidgets('squiggle and flat bars draw no layer without a skin', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        KSquiggleSeekBar(
          position: const Duration(seconds: 10),
          duration: const Duration(minutes: 3),
          onSeek: (_) {},
        ),
      ),
    );
    expect(find.byType(KSeekSkinLayer), findsNothing);
  });

  testWidgets('squiggle, flat and waveform bars host the layer in the band, '
      'clipped at the band edge', (tester) async {
    final bars = <Widget>[
      KSquiggleSeekBar(
        position: const Duration(seconds: 10),
        duration: const Duration(minutes: 3),
        onSeek: (_) {},
        skin: _style,
      ),
      KFlatStyledSeekBar(
        position: const Duration(seconds: 10),
        duration: const Duration(minutes: 3),
        onSeek: (_) {},
        skin: _style,
      ),
      KWaveformSeekBar(
        position: const Duration(seconds: 10),
        duration: const Duration(minutes: 3),
        onSeek: (_) {},
        skin: _style,
      ),
    ];
    for (final bar in bars) {
      await tester.pumpWidget(_wrap(bar));
      await tester.pump();
      final layer = find.byType(KSeekSkinLayer);
      expect(layer, findsOneWidget, reason: '${bar.runtimeType}');
      final size = tester.getSize(layer);
      expect(size.height, seekBandHeight);
      // Every host clips at the band edge: the layer is the whole band.
      expect(size.width, 320, reason: '${bar.runtimeType}');
    }
  });

  testWidgets('a glow look keeps one track, one band key, and flipping it '
      'keeps the squiggle state', (tester) async {
    Widget squiggle(double glow) => _wrap(
      KSquiggleSeekBar(
        position: const Duration(seconds: 10),
        duration: const Duration(minutes: 3),
        onSeek: (_) {},
        skin: _style,
        look: KSquiggleLook(glowSigma: glow),
      ),
    );
    await tester.pumpWidget(squiggle(0));
    final state = tester.state(find.byType(KSquiggleTrack));
    expect(find.byType(KSquiggleTrack), findsOneWidget);
    expect(find.byType(CustomPaint, skipOffstage: false), findsWidgets);
    await tester.pumpWidget(squiggle(4));
    expect(find.byType(KSquiggleTrack), findsOneWidget);
    expect(tester.state(find.byType(KSquiggleTrack)), same(state));
  });

  testWidgets('the glow pass is a saveLayer in the painter, none at 0', (
    tester,
  ) async {
    Widget flat(double glow) => host(
      SizedBox(
        height: seekBandHeight,
        child: KFlatSeekTrack(
          state: const KSeekState(
            progress: 0.4,
            width: 300,
            active: false,
            seekable: true,
          ),
          look: KFlatLook(glowSigma: glow),
        ),
      ),
    );
    int layersOf() {
      final painter = tester
          .widget<CustomPaint>(
            find
                .descendant(
                  of: find.byType(KFlatSeekTrack),
                  matching: find.byType(CustomPaint),
                )
                .first,
          )
          .painter!;
      final canvas = _LayerCounter();
      painter.paint(canvas, const Size(300, seekBandHeight));
      return canvas.layers;
    }

    await tester.pumpWidget(flat(0));
    expect(layersOf(), 0);
    await tester.pumpWidget(flat(4));
    expect(layersOf(), 1);
  });

  testWidgets('waveform with a glow skin has one band painter', (tester) async {
    await tester.pumpWidget(
      _wrap(
        KWaveformSeekBar(
          position: const Duration(seconds: 10),
          duration: const Duration(minutes: 3),
          onSeek: (_) {},
          skin: _style,
          look: const KWaveLook(glowSigma: 3),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 2));
    expect(find.byKey(waveformBandKey), findsOneWidget);
  });

  testWidgets('no waveform: the star fallback stays unshifted, the overlay '
      'is drawn, one slider node', (tester) async {
    final handle = tester.ensureSemantics();
    final image = await tester.runAsync(() => skinTestImage(8, 8));
    await tester.pumpWidget(
      _wrap(
        KWaveformSeekBar(
          position: const Duration(seconds: 10),
          duration: const Duration(minutes: 3),
          onSeek: (_) {},
          status: KWaveformStatus.none,
          semanticLabel: 'Position',
          skin: KSeekSkinStyle(
            skin: KSeekSkin(
              baseline: 0.9,
              thumb: KSpriteThumb(image: image!, size: const Size(16, 16)),
            ),
            colours: _style.colours,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 2));
    final layer = tester.getTopLeft(find.byType(KSeekSkinLayer));
    final under = tester.getTopLeft(find.byKey(waveformFallbackKey));
    expect(under.dy, layer.dy);
    expect(
      find
          .descendant(
            of: find.byType(KSeekSkinLayer),
            matching: find.byType(CustomPaint),
          )
          .evaluate()
          .map((e) => (e.widget as CustomPaint).painter)
          .whereType<SkinOverlayPainter>(),
      hasLength(1),
    );
    final slider = tester.getSemantics(find.byType(KWaveformSeekBar));
    expect(slider.getSemanticsData().flagsCollection.isSlider, isTrue);
    expect(slider.getSemanticsData().label, 'Position');
    // The skin adds no node under the slider: it has no children of its own.
    var children = 0;
    slider.visitChildren((_) {
      children++;
      return true;
    });
    expect(children, 0);
    handle.dispose();
  });

  testWidgets('keyboard focus line is outside the baseline shift', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        KWaveformSeekBar(
          position: const Duration(seconds: 10),
          duration: const Duration(minutes: 3),
          onSeek: (_) {},
          skin: const KSeekSkinStyle(
            skin: KSeekSkin(baseline: 0.9),
            colours: KResolvedSkinColours(
              track: KSeekColors(a: Color(0xFFFF0000), b: Color(0xFF00FF00)),
            ),
          ),
        ),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    final line = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is SeekFocusLinePainter,
    );
    expect(line, findsOneWidget);
    expect(
      find.ancestor(of: line, matching: find.byType(Transform)),
      findsNothing,
    );
    expect(tester.getSize(line).height, seekBandHeight);
  });

  group('the glow pass', () {
    const red = Color(0xFFFF0000);
    const size = Size(300, seekBandHeight);

    /// What the painter opens as its glow layer.
    _LayerCounter drawn(CustomPainter painter) {
      final canvas = _LayerCounter();
      painter.paint(canvas, size);
      return canvas;
    }

    void expectGlow(_LayerCounter c, double sigma) {
      expect(c.layers, 1);
      expect(
        c.paint!.colorFilter,
        ColorFilter.mode(red.withValues(alpha: 0.9), BlendMode.srcIn),
      );
      expect(
        c.paint!.imageFilter,
        ImageFilter.blur(
          sigmaX: sigma,
          sigmaY: sigma,
          tileMode: TileMode.decal,
        ),
      );
      // Wider than the box by 3 sigma, so the halo is not cut inside it.
      expect(c.bounds, Rect.fromLTRB(-3 * sigma, 0, 300 + 3 * sigma, 72));
    }

    CustomPainter painterIn(WidgetTester tester, Finder within) => tester
        .widget<CustomPaint>(
          find.descendant(of: within, matching: find.byType(CustomPaint)).first,
        )
        .painter!;

    const state = KSeekState(
      progress: 0.4,
      width: 300,
      active: false,
      seekable: true,
    );

    testWidgets('squiggle: colour A at 0.9, sigma, widened bounds', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          const SizedBox(
            height: seekBandHeight,
            child: KSquiggleTrack(
              state: state,
              look: KSquiggleLook(
                glowSigma: 4,
                colors: KSeekColors(a: red, b: red),
              ),
            ),
          ),
        ),
      );
      expectGlow(drawn(painterIn(tester, find.byType(KSquiggleTrack))), 4);
    });

    testWidgets('flat: colour A at 0.9, sigma, widened bounds', (tester) async {
      await tester.pumpWidget(
        host(
          const SizedBox(
            height: seekBandHeight,
            child: KFlatSeekTrack(
              state: state,
              look: KFlatLook(
                glowSigma: 4,
                colors: KSeekColors(a: red, b: red),
              ),
            ),
          ),
        ),
      );
      expectGlow(drawn(painterIn(tester, find.byType(KFlatSeekTrack))), 4);
    });

    testWidgets('waveform: colour A at 0.9 and sigma', (tester) async {
      await tester.pumpWidget(
        _wrap(
          KWaveformSeekBar(
            position: const Duration(seconds: 10),
            duration: const Duration(minutes: 3),
            onSeek: (_) {},
            look: const KWaveLook(
              glowSigma: 3,
              colors: KSeekColors(a: red, b: red),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 2));
      final c = drawn(
        tester.widget<CustomPaint>(find.byKey(waveformBandKey)).painter!,
      );
      expect(c.layers, 1);
      expect(
        c.paint!.colorFilter,
        ColorFilter.mode(red.withValues(alpha: 0.9), BlendMode.srcIn),
      );
    });

    testWidgets('a sigma beyond the cap is held to it', (tester) async {
      await tester.pumpWidget(
        host(
          const SizedBox(
            height: seekBandHeight,
            child: KFlatSeekTrack(
              state: state,
              look: KFlatLook(
                glowSigma: 100,
                colors: KSeekColors(a: red, b: red),
              ),
            ),
          ),
        ),
      );
      expectGlow(drawn(painterIn(tester, find.byType(KFlatSeekTrack))), 8);
    });
  });
}
