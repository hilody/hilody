part of 'k_floating_pill.dart';

/// The keyboard, and the screen edges that are not the pill's.
extension on _KFloatingPillState {
  /// A finger starting where the system takes edge swipes is not dragged.
  bool _inSystemEdge(PointerDownEvent event) {
    if (event.kind != PointerDeviceKind.touch) return false;
    final inset = _mover.media.systemGestureInsets;
    final view = View.of(context);
    final width = view.physicalSize.width / view.devicePixelRatio;
    return event.position.dx < inset.left ||
        event.position.dx > width - inset.right;
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent || _mover.area == null) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.contextMenu ||
        key == LogicalKeyboardKey.f10 &&
            HardwareKeyboard.instance.isShiftPressed) {
      if (_mover.tucked) {
        _wake();
      } else {
        _hold();
      }
      return KeyEventResult.handled;
    }
    final keys = HardwareKeyboard.instance;
    if (keys.isAltPressed || keys.isControlPressed || keys.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    var side = _mover.side;
    // Left and right change the edge only: a floor may be pushing the drawn
    // pill, which is not where the user put it.
    var height = _mover.height ?? KPillFeel.defaultHeight;
    final y = _mover.rest.y;
    final (:top, :bottom) = _mover.range;
    switch (key) {
      case LogicalKeyboardKey.arrowLeft:
        side = KPillSide.left;
      case LogicalKeyboardKey.arrowRight:
        side = KPillSide.right;
      case LogicalKeyboardKey.arrowUp:
        height = _mover.heightOf(
          pillClampY(y - KPillFeel.keyStep, top, bottom),
        );
      case LogicalKeyboardKey.arrowDown:
        height = _mover.heightOf(
          pillClampY(y + KPillFeel.keyStep, top, bottom),
        );
      default:
        return KeyEventResult.ignored;
    }
    _mover
      ..side = side
      ..height = height;
    widget.onPlaced(side, height);
    _wake();
    return KeyEventResult.handled;
  }

  void _focusChange(bool focused) {
    _focused = focused;
    if (focused && _mover.tucked && _keyboardInUse) _wake();
  }
}
