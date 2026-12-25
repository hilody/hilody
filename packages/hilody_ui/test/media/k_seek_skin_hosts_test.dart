import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';

import 'dart:ui' show ImageFilter;

import 'dart:typed_data';

import 'dart:typed_data';

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:hilody_ui/src/widgets/media/skin_overlay_painter.dart';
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
  testWidgets('every bar hands the loudness at the position, or at the finger, '
      'to a skin that follows the music', (tester) async {
    final image = (await tester.runAsync(() => skinTestImage(4, 4)))!;
    final follows = KSeekSkinStyle(
      skin: KSeekSkin(
        emitter: KSkinEmitter(
          image: image,
          size: const Size(4, 4),
          followMusic: true,
        ),
      ),
      colours: _style.colours,
    );
    // A quiet first half and a loud second one.
    final levels = Uint8List.fromList([
      for (var i = 0; i < 100; i++) i < 50 ? 40 : 220,
    ]);
    const at = Duration(seconds: 20);
    const length = Duration(seconds: 100);
    final bars = <Widget Function(KSeekSkinStyle, Uint8List?)>[
      (skin, levels) => KSquiggleSeekBar(
        position: at,
        duration: length,
        onSeek: (_) {},
        skin: skin,
        levels: levels,
      ),
      (skin, levels) => KStrandsSeekBar(
        position: at,
        duration: length,
        onSeek: (_) {},
        skin: skin,
        levels: levels,
      ),
      (skin, levels) => KFlatStyledSeekBar(
        position: at,
        duration: length,
        onSeek: (_) {},
        skin: skin,
        levels: levels,
      ),
      (skin, levels) => KWaveformSeekBar(
        position: at,
        duration: length,
        onSeek: (_) {},
        skin: skin,
        levels: levels,
        status: KWaveformStatus.ready,
      ),
    ];
    double? loudness() =>
        tester.widget<KSeekSkinLayer>(find.byType(KSeekSkinLayer)).loudness;
    for (final bar in bars) {
      final reason = '${bar(follows, levels).runtimeType}';
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(_wrap(bar(follows, levels)));
      expect(loudness(), closeTo(0, 0.01), reason: reason);
      final finger = await tester.startGesture(const Offset(60, 36));
      await finger.moveBy(const Offset(40, 0));
      await finger.moveTo(const Offset(280, 36));
      await tester.pump();
      expect(loudness(), closeTo(1, 0.01), reason: reason);
      await finger.cancel();
      await tester.pumpWidget(_wrap(bar(follows, null)));
      expect(loudness(), isNull, reason: reason);
      await tester.pumpWidget(_wrap(bar(_style, levels)));
      expect(loudness(), isNull, reason: reason);
    }
  });

  testWidgets('every bar hands the loudness at the position, or at the finger, '
      'to a skin that follows the music', (tester) async {
    final image = (await tester.runAsync(() => skinTestImage(4, 4)))!;
    final follows = KSeekSkinStyle(
      skin: KSeekSkin(
        emitter: KSkinEmitter(
          image: image,
          size: const Size(4, 4),
          followMusic: true,
        ),
      ),
      colours: _style.colours,
    );
    // A quiet first half and a loud second one.
    final levels = Uint8List.fromList([
      for (var i = 0; i < 100; i++) i < 50 ? 40 : 220,
    ]);
    const at = Duration(seconds: 20);
    const length = Duration(seconds: 100);
    final bars = <Widget Function(KSeekSkinStyle, Uint8List?)>[
      (skin, levels) => KSquiggleSeekBar(
        position: at,
        duration: length,
        onSeek: (_) {},
        skin: skin,
        levels: levels,
      ),
      (skin, levels) => KStrandsSeekBar(
        position: at,
        duration: length,
        onSeek: (_) {},
        skin: skin,
        levels: levels,
      ),
      (skin, levels) => KFlatStyledSeekBar(
        position: at,
        duration: length,
        onSeek: (_) {},
        skin: skin,
        levels: levels,
      ),
      (skin, levels) => KWaveformSeekBar(
        position: at,
        duration: length,
        onSeek: (_) {},
        skin: skin,
        levels: levels,
        status: KWaveformStatus.ready,
      ),
    ];
    double? loudness() =>
        tester.widget<KSeekSkinLayer>(find.byType(KSeekSkinLayer)).loudness;
    for (final bar in bars) {
      final reason = '${bar(follows, levels).runtimeType}';
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(_wrap(bar(follows, levels)));
      expect(loudness(), closeTo(0, 0.01), reason: reason);
      final finger = await tester.startGesture(const Offset(60, 36));
      await finger.moveBy(const Offset(40, 0));
      await finger.moveTo(const Offset(280, 36));
      await tester.pump();
      expect(loudness(), closeTo(1, 0.01), reason: reason);
      await finger.cancel();
      await tester.pumpWidget(_wrap(bar(follows, null)));
      expect(loudness(), isNull, reason: reason);
      await tester.pumpWidget(_wrap(bar(_style, levels)));
      expect(loudness(), isNull, reason: reason);
    }
  });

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

  testWidgets('a skinned bar shows the focus ring around the whole band', (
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
    final ring = find.byType(KFocusRing);
    expect(ring, findsOneWidget);
    expect(tester.widget<KFocusRing>(ring).visible, isTrue);
    // Around the band, not inside the skin's baseline shift.
    expect(
      find.ancestor(of: ring, matching: find.byType(Transform)),
      findsNothing,
    );
    expect(tester.getSize(ring).height, seekBandHeight);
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
