import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

/// Adds "hold to repeat" around a button that stays untouched: the button's
/// own `onPressed` does the single step (tap, Enter, Space, screen reader) and
/// keeps its hover, pressed, focus and tooltip.
///
/// A press held for [delay] is a long press: it takes the first repeated step
/// at that moment and one more every [interval] after it. [onEnd] runs once
/// when the press is over, whichever way: the finger lifted (also away from
/// the child), the pointer was cancelled, the app left the foreground, or the
/// widget went away. A caller that applies its value in [onEnd] therefore
/// applies it once. A press that moves beyond the touch slop before [delay]
/// is no long press at all (the drag belongs to the sheet or scroll view
/// around it) and nothing changes.
///
/// [enabled] false stops new long presses; one already under way keeps
/// repeating and ends normally, so a button that is dimmed at a bound while
/// held does not lose the end of the gesture. The long press wins the arena
/// from the button's tooltip, so the tooltip does not show during the hold.
class KHoldRepeat extends StatefulWidget {
  const KHoldRepeat({
    super.key,
    required this.child,
    required this.onStep,
    required this.onEnd,
    this.enabled = true,
    this.delay = const Duration(milliseconds: 400),
    this.interval = const Duration(milliseconds: 100),
  });

  final Widget child;
  final VoidCallback onStep;
  final VoidCallback onEnd;
  final bool enabled;
  final Duration delay;
  final Duration interval;

  @override
  State<KHoldRepeat> createState() => _KHoldRepeatState();
}

class _KHoldRepeatState extends State<KHoldRepeat> with WidgetsBindingObserver {
  bool _holding = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _finish();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _finish();
  }

  void _start() {
    if (!widget.enabled || _holding) return;
    _holding = true;
    widget.onStep();
    _timer = Timer.periodic(widget.interval, (_) => widget.onStep());
  }

  void _finish() {
    _timer?.cancel();
    _timer = null;
    if (!_holding) return;
    _holding = false;
    widget.onEnd();
  }

  @override
  Widget build(BuildContext context) => RawGestureDetector(
    behavior: HitTestBehavior.translucent,
    gestures: {
      LongPressGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
            () => LongPressGestureRecognizer(
              duration: widget.delay,
              allowedButtonsFilter: (buttons) => buttons == kPrimaryButton,
            ),
            (r) => r
              ..onLongPressStart = ((_) => _start())
              ..onLongPressEnd = ((_) => _finish())
              ..onLongPressCancel = _finish,
          ),
    },
    child: widget.child,
  );
}
