import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../playback/state/now_playing_panel.dart';

/// F5 reloads the page on desktop (Ctrl+R is the Repeat key of the shell).
///
/// The page stays in the tree under the Now Playing overlay, so F5 does
/// nothing while that is open.
///
/// While focus is inside the page, the shortcut map takes the key. When focus
/// stayed outside (a click on the sidebar item), a keyboard handler takes it,
/// but only while the page is visible (its tickers run) and no other route or
/// sheet covers it. The handler is removed when the page is paused or gone.
class RefreshKeys extends ConsumerStatefulWidget {
  const RefreshKeys({super.key, required this.onRefresh, required this.child});

  final VoidCallback onRefresh;
  final Widget child;

  @override
  ConsumerState<RefreshKeys> createState() => _RefreshKeysState();
}

class _RefreshKeysState extends ConsumerState<RefreshKeys> {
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
    if (event.logicalKey != LogicalKeyboardKey.f5) return false;
    // Focus inside the page: the shortcut map below handles it.
    if (_focus.hasFocus || ModalRoute.isCurrentOf(context) == false) {
      return false;
    }
    return _refresh();
  }

  /// Runs the refresh unless Now Playing covers the page; true when it ran.
  bool _refresh() {
    if (ref.read(nowPlayingPanelProvider).open) return false;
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
    bindings: {const SingleActivator(LogicalKeyboardKey.f5): _refresh},
    child: Focus(focusNode: _focus, skipTraversal: true, child: widget.child),
  );
}
