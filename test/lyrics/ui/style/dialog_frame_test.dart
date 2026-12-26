import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/ui/style/dialog_skin_art.dart';
import 'package:hilody/src/plugins/domain/package/lyrics_spec.dart';

const _green = Color(0xFF00FF00);
const _red = Color(0xFFFF0000);
const _fill = Color(0xFF000000);
const _white = Color(0xFFFFFFFF);

/// A 96 pixel frame for a slice of 18 dp: green outside, white in the middle
/// piece, and the left half of the top edge piece red.
Future<ui.Image> _picture() {
  final recorder = ui.PictureRecorder();
  Canvas(recorder)
    ..drawRect(const Rect.fromLTWH(0, 0, 96, 96), Paint()..color = _green)
    ..drawRect(const Rect.fromLTWH(36, 36, 24, 24), Paint()..color = _white)
    ..drawRect(const Rect.fromLTWH(36, 0, 12, 36), Paint()..color = _red);
  return recorder.endRecording().toImage(96, 96);
}

/// The colours of the frame drawn [size] dp large at [dpr].
Future<Color Function(int x, int y)> _painted(
  DialogFrameEdge edge, {
  Size size = const Size(200, 100),
  double dpr = 2.75,
  EdgeInsets words = EdgeInsets.zero,
}) async {
  final image = await _picture();
  addTearDown(image.dispose);
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(dpr);
  DialogFramePainter(
    frame: (
      image: 'assets/frame.png',
      darkImage: null,
      slice: 18,
      inset: 9,
      edge: edge,
    ),
    image: image,
    fill: _fill,
    dpr: dpr,
    words: words,
  ).paint(canvas, size);
  final width = (size.width * dpr).ceil();
  final height = (size.height * dpr).ceil();
  final drawn = await recorder.endRecording().toImage(width, height);
  final ByteData bytes = (await drawn.toByteData())!;
  drawn.dispose();
  return (int x, int y) {
    final at = (y * width + x) * 4;
    return Color.fromARGB(
      bytes.getUint8(at + 3),
      bytes.getUint8(at),
      bytes.getUint8(at + 1),
      bytes.getUint8(at + 2),
    );
  };
}

void main() {
  testWidgets('the middle of the picture is never drawn', (tester) async {
    await tester.runAsync(() async {
      final at = await _painted(DialogFrameEdge.stretch);
      expect(at(275, 137), _fill);
    });
  });

  testWidgets('the pieces of the frame leave no seam', (tester) async {
    await tester.runAsync(() async {
      for (final edge in DialogFrameEdge.values) {
        final at = await _painted(edge);
        // Along the left edge and the bottom edge, over both corners.
        for (var y = 0; y < 275; y++) {
          expect(at(5, y).a, 1, reason: '$edge y $y');
        }
        for (var x = 0; x < 550; x++) {
          expect(at(x, 270).a, 1, reason: '$edge x $x');
        }
      }
    });
  });

  testWidgets('every piece lands on whole device pixels', (tester) async {
    await tester.runAsync(() async {
      final image = await _picture();
      addTearDown(image.dispose);
      for (final edge in DialogFrameEdge.values) {
        final canvas = TestRecordingCanvas();
        DialogFramePainter(
          frame: (
            image: 'assets/frame.png',
            darkImage: null,
            slice: 18,
            inset: 9,
            edge: edge,
          ),
          image: image,
          fill: _fill,
          dpr: 2.75,
        ).paint(canvas, const Size(200, 100));
        final pieces = [
          for (final call in canvas.invocations)
            if (call.invocation.memberName == #drawImageRect)
              call.invocation.positionalArguments[2] as Rect,
        ];
        expect(pieces, isNotEmpty);
        for (final piece in pieces) {
          for (final at in [piece.left, piece.top, piece.right, piece.bottom]) {
            expect(at * 2.75, closeTo((at * 2.75).round(), 1e-6));
          }
        }
      }
    });
  });

  testWidgets('no part of the picture is drawn under the words', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final at = await _painted(
        DialogFrameEdge.stretch,
        words: const EdgeInsets.all(10),
      );
      // 12 dp in: inside the corner piece, and inside the room for words.
      expect(at(33, 33), _fill);
      expect(at(11, 11), _green);
    });
  });

  testWidgets('a repeated edge holds whole tiles', (tester) async {
    await tester.runAsync(() async {
      // 164 dp between the corners and a 12 dp tile: fourteen tiles.
      final at = await _painted(DialogFrameEdge.repeat, dpr: 4);
      final runs = <int>[];
      var run = 0;
      for (var x = 72; x <= 728; x++) {
        final colour = at(x, 8);
        if (x < 728 && colour.r > colour.g) {
          run++;
        } else if (run > 0) {
          runs.add(run);
          run = 0;
        }
      }
      expect(runs, hasLength(14));
      expect(runs, everyElement(inInclusiveRange(22, 25)));
    });
  });
}
