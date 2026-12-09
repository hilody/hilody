import 'package:flutter_test/flutter_test.dart';

/// A finger that moves in timed steps, so the release has a velocity like a
/// real one. Each step moves the pointer and runs a frame of the same length.
class TimedFinger {
  TimedFinger(this.tester, this.gesture, this.x, this.y);

  final WidgetTester tester;
  final TestGesture gesture;
  double x;
  final double y;
  var _clock = 0;

  static Future<TimedFinger> down(
    WidgetTester tester,
    double x, {
    double y = 400,
  }) async =>
      TimedFinger(tester, await tester.startGesture(Offset(x, y)), x, y);

  Future<void> move(double dx, {int steps = 10, int ms = 100}) async {
    for (var i = 0; i < steps; i++) {
      _clock += ms;
      x += dx / steps;
      await gesture.moveTo(
        Offset(x, y),
        timeStamp: Duration(milliseconds: _clock),
      );
      await tester.pump(Duration(milliseconds: ms));
    }
  }

  Future<void> up() => gesture.up(timeStamp: Duration(milliseconds: _clock));

  /// The system takes the touch away (another widget or the OS claimed it).
  Future<void> cancel() =>
      gesture.cancel(timeStamp: Duration(milliseconds: _clock));
}
