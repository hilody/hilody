import 'package:flutter/gestures.dart'
    show DragStartBehavior, PointerDeviceKind, VerticalDragGestureRecognizer;
import 'package:flutter/widgets.dart';

import 'k_pull_controller.dart';

const Set<PointerDeviceKind> _defaultDevices = {
  PointerDeviceKind.touch,
  PointerDeviceKind.stylus,
  PointerDeviceKind.invertedStylus,
  PointerDeviceKind.mouse,
};

/// Vertical drag area (`DragStartBehavior.down`, no slop lost) that feeds a
/// [KPullDrag]. Holds the live drag in its [State] so a parent rebuild mid-drag
/// never drops it.
class KPullArea extends StatefulWidget {
  const KPullArea({
    super.key,
    required this.onStart,
    this.devices,
    required this.child,
  });

  /// Called when a vertical drag starts; returns the drag to feed (may be
  /// [KPullDrag.dead]).
  final KPullDrag Function() onStart;

  /// Allowed pointer kinds; defaults to touch, stylus, inverted stylus and
  /// mouse (trackpad is never included).
  final Set<PointerDeviceKind>? devices;

  final Widget child;

  @override
  State<KPullArea> createState() => _KPullAreaState();
}

class _KPullAreaState extends State<KPullArea> {
  KPullDrag? _drag;

  @override
  void dispose() {
    final drag = _drag;
    _drag = null;
    drag?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final supported = widget.devices ?? _defaultDevices;
    return RawGestureDetector(
      // Pulls move the page. Leave semantic scrolling to its scrollables.
      excludeFromSemantics: true,
      behavior: HitTestBehavior.opaque,
      gestures: {
        VerticalDragGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<VerticalDragGestureRecognizer>(
              () => VerticalDragGestureRecognizer(supportedDevices: supported),
              (recognizer) => recognizer
                ..dragStartBehavior = DragStartBehavior.down
                ..onStart = (_) {
                  _drag = widget.onStart();
                }
                ..onUpdate = (details) {
                  _drag?.update(-(details.primaryDelta ?? 0));
                }
                ..onEnd = (details) {
                  final drag = _drag;
                  _drag = null;
                  drag?.end(-(details.primaryVelocity ?? 0));
                }
                ..onCancel = () {
                  final drag = _drag;
                  _drag = null;
                  drag?.cancel();
                },
            ),
      },
      child: widget.child,
    );
  }
}
