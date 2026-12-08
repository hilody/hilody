import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// The pixels the whole window shows right now (device pixel ratio 1).
class WindowShot {
  const WindowShot(this._data, this.width, this.height);

  final ByteData _data;
  final int width;
  final int height;

  /// The colour at logical point ([x], [y]).
  Color at(num x, num y) {
    final i = (y.floor() * width + x.floor()) * 4;
    return Color.fromARGB(
      _data.getUint8(i + 3),
      _data.getUint8(i),
      _data.getUint8(i + 1),
      _data.getUint8(i + 2),
    );
  }
}

Future<WindowShot> captureWindow(WidgetTester tester) async {
  final layer = tester.binding.renderViews.single.debugLayer! as OffsetLayer;
  final size = tester.view.physicalSize / tester.view.devicePixelRatio;
  final shot = await tester.runAsync(() async {
    final image = await layer.toImage(Offset.zero & size);
    final data = (await image.toByteData())!;
    final out = WindowShot(data, image.width, image.height);
    image.dispose();
    return out;
  });
  return shot!;
}

/// Whether [a] and [b] differ by at most [tolerance] per channel (0..255).
bool sameColor(Color a, Color b, {int tolerance = 3}) =>
    ((a.r - b.r).abs() * 255).round() <= tolerance &&
    ((a.g - b.g).abs() * 255).round() <= tolerance &&
    ((a.b - b.b).abs() * 255).round() <= tolerance;
