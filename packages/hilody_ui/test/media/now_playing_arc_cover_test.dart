import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

final _g = ArcGeometry(width: 360);

double _contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

void main() {
  testWidgets('the resting line can be read on a white cover', (tester) async {
    final key = GlobalKey();
    await tester.pumpWidget(
      host(
        RepaintBoundary(
          key: key,
          child: SizedBox(
            width: _g.width,
            height: _g.barHeight,
            child: Stack(
              children: [
                Positioned(
                  top: 0,
                  left: 0,
                  width: _g.width,
                  height: _g.coverHeight,
                  child: CustomPaint(
                    foregroundPainter: _Rim(),
                    child: Container(color: Colors.white),
                  ),
                ),
                KArcSeekBar(
                  geometry: _g,
                  position: const Duration(seconds: 50),
                  duration: const Duration(seconds: 100),
                  timeLabel: (at) => '',
                  onSeek: (_) {},
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final track = _g.track(0);
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final colours = await tester.runAsync(() async {
      final image = await boundary.toImage();
      final data = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      Color at(Offset p) {
        final i = (p.dy.round() * image.width + p.dx.round()) * 4;
        return Color.fromARGB(
          255,
          data.getUint8(i),
          data.getUint8(i + 1),
          data.getUint8(i + 2),
        );
      }

      final out = (at(track.point(0.25)), at(track.point(0.75)));
      image.dispose();
      return out;
    });
    final (played, rest) = colours!;
    expect(_contrast(played, rest), greaterThanOrEqualTo(1.5));
  });
}

class _Rim extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) => paintArcRim(canvas, _g);

  @override
  bool shouldRepaint(_Rim old) => false;
}
