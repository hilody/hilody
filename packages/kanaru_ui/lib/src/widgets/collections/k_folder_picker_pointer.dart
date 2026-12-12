import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';

/// Tells whether a pointer press is in progress. A tap on the scrim of a sheet
/// or dialog reaches the route as a plain "pop" request, the same as the
/// system Back; this tells the two apart (a tap is a pointer press, Back is
/// not). The flag stays up until the next frame: the route asks to pop a few
/// microtasks after the tap.
class KFolderPickerPointerWatch {
  KFolderPickerPointerWatch() {
    GestureBinding.instance.pointerRouter.addGlobalRoute(_route);
  }

  bool _active = false;

  /// True while a pointer is pressed, and until the frame after it was
  /// released.
  bool get active => _active;

  void _route(PointerEvent event) {
    if (event is PointerDownEvent) {
      _active = true;
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      SchedulerBinding.instance
        ..addPostFrameCallback((_) => _active = false)
        ..ensureVisualUpdate();
    }
  }

  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_route);
  }
}
