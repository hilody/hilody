import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// F5 and Ctrl+R reload the page on desktop.
///
/// While focus is inside the page, the shortcut map takes the key. When focus
/// stayed outside (a click on the sidebar item), a keyboard handler takes it,
/// but only while the page is visible (its tickers run) and no other route or
/// sheet covers it. The handler is removed when the page is paused or gone.
class RefreshKeys extends StatefulWidget {
  const RefreshKeys({super.key, required this.onRefresh, required this.child});

  final VoidCallback onRefresh;
  final Widget child;

  @override
  State<RefreshKeys> createState() => _RefreshKeysState();
}

class _RefreshKeysState extends State<RefreshKeys> {
  final _focus = FocusNode(debugLabel: 'online source page');
  bool _attached = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync(TickerMode.valuesOf(context).enabled);
  }

  void _sync(bool visible) {
    if (visible == _attached) return;
    _attached = visible;
    if (visible) {
      HardwareKeyboard.instance.addHandler(_onKey);
    } else {
      HardwareKeyboard.instance.removeHandler(_onKey);
    }
  }

  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent || !mounted) return false;
    final key = event.logicalKey;
    final ctrlR =
        key == LogicalKeyboardKey.keyR &&
        HardwareKeyboard.instance.isControlPressed;
    if (key != LogicalKeyboardKey.f5 && !ctrlR) return false;
    // Focus inside the page: the shortcut map below handles it.
    if (_focus.hasFocus || ModalRoute.isCurrentOf(context) == false) {
      return false;
    }
    widget.onRefresh();
    return true;
  }

  @override
  void dispose() {
    if (_attached) HardwareKeyboard.instance.removeHandler(_onKey);
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.f5): widget.onRefresh,
      const SingleActivator(LogicalKeyboardKey.keyR, control: true):
          widget.onRefresh,
    },
    child: Focus(focusNode: _focus, skipTraversal: true, child: widget.child),
  );
}
