import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody_ui/src/widgets/media/skin_overlay_painter.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

const double _bleed = seekSkinBleedPage; // 24
const double _innerWidth = 300;
const double _outerWidth = _innerWidth + 2 * _bleed; // 348
const Duration _duration = Duration(seconds: 100);
const _colours = KResolvedSkinColours(
  track: KSeekColors(a: Color(0xFF0000FF), b: Color(0xFF00FF00)),
);

/// Solid opaque red image so pixel tests in the bleed zone can detect it.
Future<ui.Image> _solidRedImage(int w, int h) async {
  final bytes = Uint8List(w * h * 4);
  for (var i = 0; i < bytes.length; i += 4) {
    bytes[i] = 255; // R
    bytes[i + 1] = 0; // G
    bytes[i + 2] = 0; // B
    bytes[i + 3] = 255; // A
  }
  final immutable = await ui.ImmutableBuffer.fromUint8List(bytes);
  final desc = ui.ImageDescriptor.raw(
    immutable,
    width: w,
    height: h,
    pixelFormat: ui.PixelFormat.rgba8888,
  );
  final codec = await desc.instantiateCodec();
  final frame = await codec.getNextFrame();
  desc.dispose();
  immutable.dispose();
  return frame.image;
}

KSeekSkinStyle _snailStyle(ui.Image image) => KSeekSkinStyle(
  skin: KSeekSkin(
    thumb: KSpriteThumb(
      image: image,
      size: const Size(32, 24),
      anchor: const Offset(0.15, 0.85),
    ),
  ),
  colours: _colours,
);

/// Walks the render tree from [leaf] up to [stopAt] (inclusive) and checks
/// that every [RenderRepaintBoundary] and [RenderClipRect] spans at least
/// [requiredBounds] in global coordinates.
List<RenderBox> _narrowLayers(
  RenderObject leaf,
  RenderObject stopAt,
  Rect requiredBounds,
) {
  final narrow = <RenderBox>[];
  RenderObject? node = leaf;
  while (node != null) {
    if (node is RenderBox &&
        (node is RenderRepaintBoundary || node is RenderClipRect)) {
      final topLeft = node.localToGlobal(Offset.zero);
      final rect = topLeft & node.size;
      if (rect.left > requiredBounds.left + 0.01 ||
          rect.right < requiredBounds.right - 0.01) {
        narrow.add(node);
      }
    }
    if (identical(node, stopAt)) break;
    node = node.parent;
  }
  return narrow;
}

/// Finds the [RenderCustomPaint] whose painter is [SkinOverlayPainter].
RenderCustomPaint _overlayRenderObject(WidgetTester tester) {
  final matches = find.byType(CustomPaint).evaluate().where((e) {
    final w = e.widget as CustomPaint;
    return w.painter is SkinOverlayPainter;
  }).toList();
  expect(matches, hasLength(1), reason: 'one SkinOverlayPainter');
  return matches.single.renderObject! as RenderCustomPaint;
}

void main() {
  late ui.Image red;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    red = await _solidRedImage(8, 8);
  });

  group('render-tree layers and snail thumb at 100 % with skinBleed 24', () {
    for (final entry in <(String, Widget Function(KSeekSkinStyle))>[
      (
        'KSeekBand via KFlatStyledSeekBar',
        (skin) => KFlatStyledSeekBar(
          position: _duration,
          duration: _duration,
          onSeek: (_) {},
          skin: skin,
          skinBleed: _bleed,
        ),
      ),
      (
        'KWaveformSeekBar with main skin',
        (skin) => KWaveformSeekBar(
          position: _duration,
          duration: _duration,
          onSeek: (_) {},
          status: KWaveformStatus.ready,
          levels: Uint8List.fromList(List.filled(40, 128)),
          skin: skin,
          skinBleed: _bleed,
        ),
      ),
      (
        'KWaveformSeekBar with ★ fallbackSkin',
        (skin) => KWaveformSeekBar(
          position: _duration,
          duration: _duration,
          onSeek: (_) {},
          status: KWaveformStatus.none,
          fallbackSkin: skin,
          skinBleed: _bleed,
        ),
      ),
    ]) {
      testWidgets(entry.$1, (tester) async {
        final skin = _snailStyle(red);
        final rootKey = GlobalKey();
        await tester.pumpWidget(
          host(
            Align(
              alignment: Alignment.topLeft,
              child: RepaintBoundary(
                key: rootKey,
                child: SizedBox(
                  width: _outerWidth,
                  height: seekBandHeight,
                  child: entry.$2(skin),
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(seconds: 1));

        final overlay = _overlayRenderObject(tester);
        final painter = overlay.painter! as SkinOverlayPainter;
        final localThumb = painter.thumbRect(overlay.size)!;
        final overlayOrigin = overlay.localToGlobal(Offset.zero);
        final globalThumb = localThumb.shift(overlayOrigin);

        // At 100 %, track end is 24 + 300 - 6 = 318; snail (32 wide, anchor
        // 0.15) extends right to 318 + 0.85 * 32 = 345.2, well into the right
        // bleed zone (324..348) and fully inside 0..348.
        expect(globalThumb.right, closeTo(345.2, 0.01));
        expect(globalThumb.right, greaterThan(_bleed + _innerWidth));
        expect(globalThumb.right, lessThanOrEqualTo(_outerWidth));
        expect(globalThumb.left, greaterThanOrEqualTo(0));

        // Walk every ancestor RepaintBoundary and ClipRect up to rootKey:
        // none may be narrower than the outer frame (0..348) or the thumb.
        final stop = rootKey.currentContext!.findRenderObject()!;
        const outerRect = Rect.fromLTWH(0, 0, _outerWidth, seekBandHeight);
        expect(_narrowLayers(overlay, stop, outerRect), isEmpty);
        expect(_narrowLayers(overlay, stop, globalThumb), isEmpty);
      });
    }
  });

  group(
    'built-in styles stay clipped to the inner frame when skinBleed > 0',
    () {
      testWidgets('KFlatStyledSeekBar without skin', (tester) async {
        await tester.pumpWidget(
          host(
            Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: _outerWidth,
                height: seekBandHeight,
                child: KFlatStyledSeekBar(
                  position: _duration,
                  duration: _duration,
                  onSeek: (_) {},
                  skinBleed: _bleed,
                ),
              ),
            ),
          ),
        );
        final clip = find.descendant(
          of: find.byType(KFlatStyledSeekBar),
          matching: find.byType(ClipRect),
        );
        expect(clip, findsOneWidget);
        expect(
          tester.getRect(clip),
          const Rect.fromLTWH(_bleed, 0, _innerWidth, seekBandHeight),
        );
      });

      testWidgets('KWaveformSeekBar without skin', (tester) async {
        await tester.pumpWidget(
          host(
            Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: _outerWidth,
                height: seekBandHeight,
                child: KWaveformSeekBar(
                  position: _duration,
                  duration: _duration,
                  onSeek: (_) {},
                  status: KWaveformStatus.ready,
                  levels: Uint8List.fromList(List.filled(40, 128)),
                  skinBleed: _bleed,
                ),
              ),
            ),
          ),
        );
        final clip = find.descendant(
          of: find.byType(KWaveformSeekBar),
          matching: find.byType(ClipRect),
        );
        expect(clip, findsOneWidget);
        expect(
          tester.getRect(clip),
          const Rect.fromLTWH(_bleed, 0, _innerWidth, seekBandHeight),
        );
      });

      testWidgets(
        'KWaveformSeekBar built-in ★ fallback under a plugin main skin',
        (tester) async {
          await tester.pumpWidget(
            host(
              Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: _outerWidth,
                  height: seekBandHeight,
                  child: KWaveformSeekBar(
                    position: _duration,
                    duration: _duration,
                    onSeek: (_) {},
                    status: KWaveformStatus.none,
                    skin: _snailStyle(red),
                    skinBleed: _bleed,
                  ),
                ),
              ),
            ),
          );
          await tester.pump(const Duration(seconds: 1));
          final fallbackClip = find.descendant(
            of: find.byKey(waveformFallbackKey),
            matching: find.byType(ClipRect),
          );
          expect(fallbackClip, findsOneWidget);
          expect(
            tester.getRect(fallbackClip),
            const Rect.fromLTWH(_bleed, 0, _innerWidth, seekBandHeight),
          );
        },
      );

      testWidgets(
        'KWaveformSeekBar built-in wave under a plugin ★ fallbackSkin',
        (tester) async {
          await tester.pumpWidget(
            host(
              Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: _outerWidth,
                  height: seekBandHeight,
                  child: KWaveformSeekBar(
                    position: _duration,
                    duration: _duration,
                    onSeek: (_) {},
                    status: KWaveformStatus.ready,
                    levels: Uint8List.fromList(List.filled(40, 128)),
                    fallbackSkin: _snailStyle(red),
                    skinBleed: _bleed,
                  ),
                ),
              ),
            ),
          );
          await tester.pump(const Duration(seconds: 1));
          final waveClip = find.ancestor(
            of: find.byKey(waveformBandKey),
            matching: find.byType(ClipRect),
          );
          expect(waveClip, findsWidgets);
          expect(
            tester.getRect(waveClip.first),
            const Rect.fromLTWH(_bleed, 0, _innerWidth, seekBandHeight),
          );
        },
      );
    },
  );

  group('touch area stays in the inner band', () {
    for (final entry in <(String, Widget Function(ValueChanged<Duration>))>[
      (
        'KSeekBand (flat)',
        (onSeek) => KFlatStyledSeekBar(
          position: const Duration(seconds: 50),
          duration: _duration,
          onSeek: onSeek,
          skin: _snailStyle(red),
          skinBleed: _bleed,
        ),
      ),
      (
        'KWaveformSeekBar',
        (onSeek) => KWaveformSeekBar(
          position: const Duration(seconds: 50),
          duration: _duration,
          onSeek: onSeek,
          status: KWaveformStatus.ready,
          levels: Uint8List.fromList(List.filled(40, 128)),
          skin: _snailStyle(red),
          skinBleed: _bleed,
        ),
      ),
    ]) {
      testWidgets('${entry.$1}: bleed taps ignored, inner 0 % seeks to 0', (
        tester,
      ) async {
        final seeks = <Duration>[];
        await tester.pumpWidget(
          host(
            Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: _outerWidth,
                height: seekBandHeight,
                child: entry.$2(seeks.add),
              ),
            ),
          ),
        );
        // Left bleed (0..24) and right bleed (324..348): ignored.
        await tester.tapAt(const Offset(10, 36));
        await tester.tapAt(const Offset(_outerWidth - 10, 36));
        expect(seeks, isEmpty);

        // Inner 0 % (x = 24 + 6 = 30, and inner edge x = 24): seeks to 0.
        await tester.tapAt(const Offset(_bleed + seekInset, 36));
        expect(seeks, [Duration.zero]);
        seeks.clear();

        await tester.tapAt(const Offset(_bleed, 36));
        expect(seeks, [Duration.zero]);
      });
    }
  });

  group('toImage() paints thumb pixels into the bleed zone', () {
    Future<int> redPixelsInRightBleed(
      WidgetTester tester,
      GlobalKey boundaryKey,
    ) async {
      final boundary =
          boundaryKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = await tester.runAsync(() => boundary.toImage());
      final data = await tester.runAsync(
        () => image!.toByteData(format: ui.ImageByteFormat.rawRgba),
      );
      image!.dispose();
      final bytes = data!.buffer.asUint8List();
      final w = _outerWidth.toInt();
      var count = 0;
      for (var y = 0; y < seekBandHeight.toInt(); y++) {
        // Right bleed zone is x in [325, 347].
        for (var x = (_bleed + _innerWidth + 1).toInt(); x < w; x++) {
          final i = (y * w + x) * 4;
          final r = bytes[i];
          final g = bytes[i + 1];
          final b = bytes[i + 2];
          final a = bytes[i + 3];
          if (r > 50 && g < 30 && b < 30 && a > 20) count++;
        }
      }
      return count;
    }

    testWidgets('opacity 1 and under KPanelFade at opacity 0.5', (
      tester,
    ) async {
      final skin = _snailStyle(red);
      final boundaryKey = GlobalKey();
      // KPanelFeel.seekFadeInStart = 0.75..1.0 -> progress 0.875 is opacity 0.5.
      final progress = ValueNotifier<double>(1.0);
      addTearDown(progress.dispose);

      await tester.pumpWidget(
        host(
          Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(
              key: boundaryKey,
              child: ColoredBox(
                color: const Color(0xFF000000),
                child: SizedBox(
                  width: _outerWidth,
                  height: seekBandHeight,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: _bleed),
                    child: KSeekBleedFrame(
                      bleed: _bleed,
                      child: KPanelFade(
                        progress: progress,
                        fadeInStart: KPanelFeel.seekFadeInStart,
                        child: KFlatStyledSeekBar(
                          position: _duration,
                          duration: _duration,
                          onSeek: (_) {},
                          skin: skin,
                          skinBleed: _bleed,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(
        await redPixelsInRightBleed(tester, boundaryKey),
        greaterThan(100),
        reason: 'thumb pixels visible in bleed zone at opacity 1',
      );

      // Half opacity via KPanelFade: still visible in bleed zone.
      progress.value = (KPanelFeel.seekFadeInStart + 1.0) / 2;
      await tester.pump();
      expect(
        KPanelFade.opacityOfRenderObject(
          tester.renderObject(find.byType(KPanelFade)),
        ),
        closeTo(0.5, 0.02),
      );
      expect(
        await redPixelsInRightBleed(tester, boundaryKey),
        greaterThan(100),
        reason: 'thumb pixels visible in bleed zone under KPanelFade 0.5',
      );
    });
  });

  testWidgets('skinBleed 0 keeps existing size and clip behaviour', (
    tester,
  ) async {
    final skin = _snailStyle(red);
    await tester.pumpWidget(
      host(
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: _innerWidth,
            height: seekBandHeight,
            child: KFlatStyledSeekBar(
              position: _duration,
              duration: _duration,
              onSeek: (_) {},
              skin: skin,
            ),
          ),
        ),
      ),
    );
    expect(
      tester.getSize(find.byType(KSeekGestureArea)),
      const Size(_innerWidth, seekBandHeight),
    );
    expect(
      tester.getSize(find.byType(KSeekSkinLayer)),
      const Size(_innerWidth, seekBandHeight),
    );
  });
}
