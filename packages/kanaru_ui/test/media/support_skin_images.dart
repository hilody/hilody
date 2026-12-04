import 'dart:ui' as ui;

/// A solid [w] x [h] image for skin tests; call inside `tester.runAsync`.
Future<ui.Image> skinTestImage(int w, int h) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(
    ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
    ui.Paint()..color = const ui.Color(0xFFFFFFFF),
  );
  return recorder.endRecording().toImage(w, h);
}
