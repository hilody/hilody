import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody_ui/src/widgets/media/scene_painter.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

const _dpr = 2.75;
const _red = Color(0xFFFF0000);
const _blue = Color(0xFF0000FF);
const _green = Color(0xFF00FF00);
const _white = Color(0xFFFFFFFF);
const _halfWhite = Color(0x80FFFFFF);
const _duration = Duration(seconds: 100);

/// A tile whose left half is [left] and right half [right].
Future<ui.Image> _tile(Color left, Color right) {
  final recorder = ui.PictureRecorder();
  Canvas(recorder)
    ..drawRect(const Rect.fromLTWH(0, 0, 56, 72), Paint()..color = left)
    ..drawRect(const Rect.fromLTWH(56, 0, 56, 72), Paint()..color = right);
  return recorder.endRecording().toImage(112, 72);
}

void main() {
  late ui.Image solidRed;
  late ui.Image redBlue;
  late ui.Image solid;
  late ui.Image striped;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    solidRed = await _tile(_red, _red);
    redBlue = await _tile(_red, _blue);
    solid = await _tile(_white, _white);
    striped = await _tile(_white, _halfWhite);
  });

  KSeekSkinStyle style({
    ui.Image? rest,
    ui.Image? played,
    bool pending = false,
    double baseline = 0.5,
    KSkinThumb? thumb,
  }) => KSeekSkinStyle(
    skin: KSeekSkin(
      baseline: baseline,
      thumb: thumb,
      scenePending: pending,
      scene: pending
          ? null
          : KSeekScene(
              rest: rest ?? solid,
              played: played ?? solidRed,
              tileWidth: 112,
            ),
    ),
    colours: const KResolvedSkinColours(
      track: KSeekColors(a: _red, b: _blue),
      sceneRest: _green,
    ),
  );

  final boundary = GlobalKey();

  Widget box(double width, Widget child) => host(
    Align(
      alignment: Alignment.topLeft,
      child: RepaintBoundary(
        key: boundary,
        child: SizedBox(width: width, height: seekBandHeight, child: child),
      ),
    ),
  );

  Widget layer(
    KSeekSkinStyle skin, {
    double width = 312,
    double progress = 0.5,
    bool seekable = true,
    double inset = 0,
    Offset? head,
    bool playing = false,
  }) => box(
    width,
    KSeekSkinLayer(
      style: skin,
      state: KSeekState(
        progress: progress,
        width: width,
        active: false,
        seekable: seekable,
      ),
      inset: inset,
      head: head,
      playing: playing,
      track: const SizedBox.expand(key: ValueKey('track')),
    ),
  );

  Widget bar(
    KSeekSkinStyle skin, {
    Duration position = const Duration(seconds: 50),
    double bleed = 0,
  }) => box(
    300 + 2 * bleed,
    KFlatStyledSeekBar(
      position: position,
      duration: _duration,
      onSeek: (_) {},
      cancelLabel: 'Cancel',
      skin: skin,
      skinBleed: bleed,
    ),
  );

  Future<void> pump(WidgetTester tester, Widget widget) async {
    tester.view.devicePixelRatio = _dpr;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(widget);
  }

  /// Reads the colour at a device pixel column of the middle row.
  Future<Color Function(int column)> row(WidgetTester tester) async {
    final render =
        boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    late ByteData data;
    late int width;
    late int y;
    await tester.runAsync(() async {
      final image = await render.toImage(pixelRatio: _dpr);
      width = image.width;
      y = image.height ~/ 2;
      data = (await image.toByteData())!;
      image.dispose();
    });
    return (int column) {
      final i = (y * width + column) * 4;
      return Color.fromARGB(
        data.getUint8(i + 3),
        data.getUint8(i),
        data.getUint8(i + 1),
        data.getUint8(i + 2),
      );
    };
  }

  int px(double dp) => (dp * _dpr).floor();

  final scene = find.byWidgetPredicate(
    (w) => w is CustomPaint && w.painter is ScenePainter,
  );
  final flat = find.byType(KFlatSeekTrack);

  testWidgets('played left of the position, tinted rest right of it', (
    tester,
  ) async {
    await pump(tester, layer(style()));
    final at = await row(tester);
    expect(at(px(20)), _red);
    expect(at(px(140)), _red);
    expect(at(px(172)), _green);
    expect(at(px(300)), _green);
  });

  for (final (width, tiles) in [(312.0, 3), (352.0, 3), (601.0, 5)]) {
    testWidgets('$width dp holds $tiles whole tiles without a gap', (
      tester,
    ) async {
      final tile = width / tiles;
      for (final (progress, a, b) in [
        (1.0, _red, _blue),
        (0.0, _green, null),
      ]) {
        await pump(
          tester,
          layer(
            style(rest: striped, played: redBlue),
            width: width,
            progress: progress,
          ),
        );
        final at = await row(tester);
        for (var i = 0; i < tiles; i++) {
          expect(at(px(tile * i + tile * 0.25)), a, reason: 'tile $i left');
          final right = at(px(tile * i + tile * 0.75));
          if (b != null) {
            expect(right, b, reason: 'tile $i right');
          } else {
            expect(right.a, closeTo(0.5, 0.01), reason: 'tile $i right');
          }
          // Around the edge between two tiles nothing shows through.
          for (var d = -2; d <= 2; d++) {
            final column = px(tile * i) + d;
            if (column < 0) continue;
            expect(at(column).a, greaterThan(0.45), reason: 'column $column');
          }
        }
        expect(at((width * _dpr).floor() - 1).a, greaterThan(0.45));
      }
    });
  }

  testWidgets('no faint line where the soft edge starts', (tester) async {
    for (final progress in [0.3137, 0.5, 0.6183, 0.7771]) {
      // An inset of 6 dp is 16.5 device pixels: the box is off the grid.
      await pump(
        tester,
        layer(style(), width: 312, inset: 6, progress: progress),
      );
      final at = await row(tester);
      final join = px(6 + 300 * progress - 8);
      for (var column = join - 3; column <= join + 1; column++) {
        // The fade itself starts here (2 % a column); a seam is 25 %.
        expect(at(column).g, lessThan(0.1), reason: '$progress column $column');
      }
    }
  });

  testWidgets('no track while the pictures decode; an arc keeps its line', (
    tester,
  ) async {
    await pump(tester, bar(style(pending: true)));
    expect(flat, findsNothing);
    expect(scene, findsNothing);
    await pump(tester, bar(style()));
    expect(scene, findsOneWidget);
    expect(flat, findsNothing);
    await pump(
      tester,
      layer(style(pending: true), head: const Offset(100, 36)),
    );
    expect(find.byKey(const ValueKey('track')), findsOneWidget);
  });

  testWidgets('a bent track is drawn instead of the scene', (tester) async {
    await pump(tester, layer(style(), head: const Offset(100, 36)));
    expect(find.byKey(const ValueKey('track')), findsOneWidget);
    expect(scene, findsNothing);
  });

  for (final bleed in [24.0, 12.0, 8.0]) {
    testWidgets('with skinBleed $bleed the scene starts at bleed + 6', (
      tester,
    ) async {
      await pump(tester, bar(style(), bleed: bleed));
      final rect = tester.getRect(scene);
      expect(rect.left, closeTo(bleed + seekInset, 0.001));
      expect(rect.width, closeTo(300 - 2 * seekInset, 0.001));
    });
  }

  testWidgets('a bar that cannot seek shows the rest picture only', (
    tester,
  ) async {
    await pump(tester, layer(style(), seekable: false));
    final at = await row(tester);
    expect(at(px(20)), _green);
  });

  testWidgets('a cancelled drag goes back to the position', (tester) async {
    await pump(tester, bar(style()));
    final gesture = await tester.startGesture(const Offset(150, 36));
    await gesture.moveTo(const Offset(280, 36));
    await tester.pump();
    var at = await row(tester);
    expect(at(px(250)), _red);
    await gesture.moveTo(const Offset(280, -40));
    await tester.pump();
    at = await row(tester);
    expect(at(px(250)), _green);
    expect(at(px(100)), _red);
    await gesture.up();
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('the edge is soft in the middle and gone at both ends', (
    tester,
  ) async {
    await pump(tester, layer(style()));
    var at = await row(tester);
    final middle = at(px(156));
    expect(middle.r, closeTo(0.5, 0.08));
    expect(middle.g, closeTo(0.5, 0.08));
    await pump(tester, layer(style(), progress: 0));
    at = await row(tester);
    expect(at(0), _green);
    await pump(tester, layer(style(), progress: 1));
    at = await row(tester);
    expect(at(px(312) - 1), _red);
  });

  testWidgets('the scene takes no touch or semantics, in its own layer', (
    tester,
  ) async {
    await pump(tester, layer(style()));
    for (final type in [RepaintBoundary, IgnorePointer, ExcludeSemantics]) {
      expect(
        find.descendant(
          of: find.byType(KSeekSkinLayer),
          matching: find.ancestor(of: scene, matching: find.byType(type)),
        ),
        findsOneWidget,
        reason: '$type',
      );
    }
  });

  testWidgets('the baseline moves the thumb, not the scene', (tester) async {
    final thumb = KSpriteThumb(image: solid, size: const Size(16, 16));
    await pump(tester, layer(style(baseline: 0.86, thumb: thumb)));
    expect(tester.getTopLeft(scene).dy, 0);
    final overlay = find.byWidgetPredicate(
      (w) =>
          w is CustomPaint && w.painter != null && w.painter is! ScenePainter,
    );
    expect(
      tester
          .getTopLeft(
            find.descendant(of: find.byType(KSeekSkinLayer), matching: overlay),
          )
          .dy,
      closeTo(0.36 * seekBandHeight, 0.001),
    );
  });

  testWidgets('the scene repaints for the position, not for the thumb', (
    tester,
  ) async {
    var paints = 0;
    final thumb = KSpriteThumb(
      image: solid,
      size: const Size(16, 16),
      frames: 4,
      fps: 10,
    );
    final skin = style(thumb: thumb);
    debugOnProfilePaint = (object) {
      if (object is RenderCustomPaint && object.painter is ScenePainter) {
        paints++;
      }
    };
    try {
      await pump(tester, layer(skin, playing: true));
      paints = 0;
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(paints, 0);
      await tester.pumpWidget(layer(skin, playing: true, progress: 0.6));
      expect(paints, 1);
      // A rebuild that changes nothing.
      await tester.pumpWidget(layer(skin, playing: true, progress: 0.6));
      expect(paints, 1);
    } finally {
      debugOnProfilePaint = null;
    }
  });

  testWidgets('another skin mid-play draws its own pictures', (tester) async {
    await pump(tester, layer(style(), playing: true));
    await tester.pumpWidget(layer(style(played: redBlue), playing: true));
    final at = await row(tester);
    expect(at(px(80)), _blue);
  });

  testWidgets('the ★ layer of a waveform bar draws the scene', (tester) async {
    await pump(
      tester,
      box(
        312,
        KWaveformSeekBar(
          position: const Duration(seconds: 50),
          duration: _duration,
          onSeek: (_) {},
          status: KWaveformStatus.none,
          fallbackSkin: style(),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(scene, findsOneWidget);
    expect(flat, findsNothing);
  });
}
