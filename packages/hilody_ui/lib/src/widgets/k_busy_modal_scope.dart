import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

/// Blocks closing a modal while [busy] is true: Back, Esc, scrim taps (via
/// [PopScope]), and when [blockDrag] is true, vertical drag-to-dismiss on a
/// bottom sheet (whose drag calls `Navigator.pop` directly, bypassing
/// [PopScope]).
///
/// Descendants such as `KSheetGrip` and modal close buttons read [of] to
/// disable their dismiss controls while [busy] is true.
class KBusyModalScope extends StatelessWidget {
  const KBusyModalScope({
    super.key,
    required this.busy,
    required this.child,
    this.blockDrag = false,
  });

  final ValueListenable<bool> busy;
  final Widget child;

  /// Swallows vertical drags on non-scrollable areas while [busy] is true,
  /// preventing a `BottomSheet` ancestor from dragging the route away.
  /// Scrollable children deeper in the tree still win the gesture arena.
  final bool blockDrag;

  /// True while an enclosing [KBusyModalScope] is busy; false when none
  /// exists or it is idle. Subscribes the caller to busy changes.
  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_KBusyModalData>()?.isBusy ??
      false;

  @override
  Widget build(BuildContext context) {
    final parentBusy = of(context);
    return ValueListenableBuilder<bool>(
      valueListenable: busy,
      builder: (context, isBusy, child) {
        final locked = isBusy || parentBusy;
        Widget body = _KBusyModalData(
          isBusy: locked,
          child: PopScope(canPop: !locked, child: child!),
        );
        if (blockDrag) {
          // Keep GestureDetector mounted across busy flips so child state is
          // preserved; with null callbacks it registers no recognizers.
          // BottomSheet's drag calls Navigator.pop directly (bypassing
          // PopScope), so winning the vertical drag arena here blocks dragging
          // on both the content and the grip while deeper scrollables still win.
          body = GestureDetector(
            behavior: locked
                ? HitTestBehavior.opaque
                : HitTestBehavior.deferToChild,
            onVerticalDragStart: locked ? (_) {} : null,
            onVerticalDragUpdate: locked ? (_) {} : null,
            onVerticalDragEnd: locked ? (_) {} : null,
            child: body,
          );
        }
        return body;
      },
      child: child,
    );
  }
}

class _KBusyModalData extends InheritedWidget {
  const _KBusyModalData({required this.isBusy, required super.child});

  final bool isBusy;

  @override
  bool updateShouldNotify(_KBusyModalData oldWidget) =>
      isBusy != oldWidget.isBusy;
}
