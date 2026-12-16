import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

class _RecordingDrag implements KPullDrag {
  final List<double> updates = [];
  double? endedVelocity;
  int cancels = 0;
  bool _alive = true;

  @override
  bool get alive => _alive;

  @override
  double update(double dp) {
    if (!_alive) return 0;
    updates.add(dp);
    return dp;
  }

  @override
  void end(double dpPerSecond) {
    if (!_alive) return;
    _alive = false;
    endedVelocity = dpPerSecond;
  }

  @override
  void cancel() {
    if (!_alive) return;
    _alive = false;
    cancels++;
  }
}

void main() {
  testWidgets('touch drag feeds updates with dp = -dy and end velocity', (
    tester,
  ) async {
    _RecordingDrag? drag;
    await tester.pumpWidget(
      host(
        KPullArea(
          onStart: () => drag = _RecordingDrag(),
          child: const SizedBox.expand(),
        ),
      ),
    );

    final g = await tester.startGesture(const Offset(150, 300));
    await g.moveBy(const Offset(0, -40));
    await g.moveBy(const Offset(0, -30));
    await g.up();
    await tester.pump();

    expect(drag, isNotNull);
    expect(drag!.updates.fold<double>(0, (a, b) => a + b), closeTo(70, 1e-6));
    expect(drag!.endedVelocity, isNotNull);
  });

  testWidgets('devices: {mouse} ignores touch and accepts mouse', (
    tester,
  ) async {
    var starts = 0;
    await tester.pumpWidget(
      host(
        KPullArea(
          devices: const {PointerDeviceKind.mouse},
          onStart: () {
            starts++;
            return _RecordingDrag();
          },
          child: const SizedBox.expand(),
        ),
      ),
    );

    final touch = await tester.startGesture(const Offset(150, 300));
    await touch.moveBy(const Offset(0, 60));
    await touch.up();
    await tester.pump();
    expect(starts, 0);

    final mouse = await tester.startGesture(
      const Offset(150, 300),
      kind: PointerDeviceKind.mouse,
    );
    await mouse.moveBy(const Offset(0, 60));
    await mouse.up();
    await tester.pump();
    expect(starts, 1);
  });

  testWidgets('trackpad never triggers KPullArea', (tester) async {
    var starts = 0;
    await tester.pumpWidget(
      host(
        KPullArea(
          onStart: () {
            starts++;
            return _RecordingDrag();
          },
          child: const SizedBox.expand(),
        ),
      ),
    );

    final g = await tester.startGesture(
      const Offset(150, 300),
      kind: PointerDeviceKind.trackpad,
    );
    await g.moveBy(const Offset(0, 80));
    await g.up();
    await tester.pump();
    expect(starts, 0);
  });

  testWidgets('parent rebuilds mid-drag keep feeding the same drag', (
    tester,
  ) async {
    final drags = <_RecordingDrag>[];
    late StateSetter rebuild;
    var count = 0;

    await tester.pumpWidget(
      host(
        StatefulBuilder(
          builder: (context, setState) {
            rebuild = setState;
            return KPullArea(
              onStart: () {
                final d = _RecordingDrag();
                drags.add(d);
                return d;
              },
              child: SizedBox.expand(child: Text('$count')),
            );
          },
        ),
      ),
    );

    final g = await tester.startGesture(const Offset(150, 300));
    await g.moveBy(const Offset(0, 40));
    rebuild(() => count++);
    await tester.pump();
    await g.moveBy(const Offset(0, 50));
    rebuild(() => count++);
    await tester.pump();
    await g.up();
    await tester.pump();

    expect(drags.length, 1);
    expect(
      drags.single.updates.fold<double>(0, (a, b) => a + b),
      closeTo(-90, 1e-6),
    );
    expect(drags.single.endedVelocity, isNotNull);
    expect(drags.single.cancels, 0);
  });
}
