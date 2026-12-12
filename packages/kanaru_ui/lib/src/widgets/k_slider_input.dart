part of 'k_slider.dart';

/// Values: snapping, key / wheel / screen reader steps (each commits).
extension _KSliderInput on _KSliderState {
  double _snap(double v) {
    var out = v.clamp(widget.min, widget.max);
    final divisions = widget.divisions;
    if (divisions != null) {
      // Multiply before dividing, as the SDK slider does: stops like 0.55
      // stay exact literals.
      final n = ((out - widget.min) * divisions / _range).round();
      out = widget.min + (n * _range) / divisions;
    }
    return out.clamp(widget.min, widget.max);
  }

  void _step(double target) {
    if (!_enabled) return;
    final next = _snap(target);
    if (next == (_pending ?? widget.value)) return;
    _pending = next;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => _pending = null)
      ..scheduleFrame();
    widget.onChanged!(next);
    widget.onCommitted?.call(next);
  }

  KeyEventResult _onKey(KeyEvent event) {
    if (!_enabled || event is KeyUpEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    if (keys.isAltPressed || keys.isControlPressed || keys.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    final page = math.max(_keyStep, _range / 10);
    final target = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowLeft ||
      LogicalKeyboardKey.arrowDown => _origin - _keyStep,
      LogicalKeyboardKey.arrowRight ||
      LogicalKeyboardKey.arrowUp => _origin + _keyStep,
      LogicalKeyboardKey.pageDown => _origin - page,
      LogicalKeyboardKey.pageUp => _origin + page,
      LogicalKeyboardKey.home => widget.min,
      LogicalKeyboardKey.end => widget.max,
      _ => null,
    };
    if (target == null) return KeyEventResult.ignored;
    _tracker.keyboardDrove();
    _step(target);
    return KeyEventResult.handled;
  }

  /// Gathers [dy] (down is positive); one step once it adds up to the wheel
  /// distance the same way, up raising the value.
  void _scrollBy(double dy) {
    if (dy == 0 || _finger != null || !_enabled || !widget.wheel) return;
    if (_scroll != 0 && (_scroll < 0) != (dy < 0)) _scroll = 0;
    _scroll += dy;
    if (_scroll.abs() < _KSliderState._wheelScroll) return;
    final up = _scroll < 0;
    // The rest stays for the next step: a fine wheel does not drift.
    _scroll -= (up ? -1 : 1) * _KSliderState._wheelScroll;
    _step(_origin + (up ? _wheelStep : -_wheelStep));
  }

  void _onWheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent ||
        !widget.wheel ||
        !_enabled ||
        event.scrollDelta.dy == 0) {
      return;
    }
    GestureBinding.instance.pointerSignalResolver.register(
      event,
      (_) => _scrollBy(event.scrollDelta.dy),
    );
  }
}
