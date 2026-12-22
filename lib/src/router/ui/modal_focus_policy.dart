import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart' show KeyEvent, KeyDownEvent;
import 'package:hilody_ui/hilody_ui.dart' show KModalEscScope;
import 'package:material_ui/material_ui.dart';

/// Flutter groups the mouse and keyboard in the same highlight mode. Keep
/// the modal's initial focus (Enter and arrow keys must work immediately),
/// but hide its highlight until keyboard input resumes. Install once above
/// the navigator, where the pointer press that opens a route is still visible.
class ModalFocusPolicy extends StatefulWidget {
  const ModalFocusPolicy({super.key, required this.child});
  final Widget child;

  @override
  State<ModalFocusPolicy> createState() => _ModalFocusPolicyState();
}

class _ModalFocusPolicyState extends State<ModalFocusPolicy> {
  final _manager = FocusManager.instance;
  bool _mouse = false;
  bool _suppressed = false;

  @override
  void initState() {
    super.initState();
    _manager.addListener(_focusChanged);
    _manager.addEarlyKeyEventHandler(_key);
  }

  void _focusChanged() {
    if (!_mouse) return;
    final target = _manager.primaryFocus?.context;
    if (target == null ||
        !target.mounted ||
        target.findAncestorWidgetOfExactType<KModalEscScope>() == null) {
      _restore();
    } else if (_manager.highlightStrategy == FocusHighlightStrategy.automatic) {
      _suppressed = true;
      _manager.highlightStrategy = FocusHighlightStrategy.alwaysTouch;
    }
  }

  KeyEventResult _key(KeyEvent event) {
    if (event is KeyDownEvent) {
      _mouse = false;
      _restore();
    }
    return KeyEventResult.ignored;
  }

  void _restore() {
    if (_suppressed &&
        _manager.highlightStrategy == FocusHighlightStrategy.alwaysTouch) {
      _manager.highlightStrategy = FocusHighlightStrategy.automatic;
    }
    _suppressed = false;
  }

  @override
  void dispose() {
    _manager.removeEarlyKeyEventHandler(_key);
    _manager.removeListener(_focusChanged);
    _restore();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (event) {
      _mouse = event.kind == PointerDeviceKind.mouse;
      if (!_mouse) _restore();
    },
    child: widget.child,
  );
}
