import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../k_esc_claim.dart';

/// Esc in the text field below: runs [onEscape] once per press. While text
/// is being composed Esc is the input method's; a held key does nothing
/// more. While [canEscape] is false every Esc, held or not, goes to
/// whatever is above.
class KFieldEscape extends StatelessWidget {
  const KFieldEscape({
    super.key,
    required this.controller,
    required this.onEscape,
    this.canEscape,
    required this.child,
  });

  final TextEditingController controller;
  final VoidCallback onEscape;
  final bool Function()? canEscape;
  final Widget child;

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event.logicalKey != LogicalKeyboardKey.escape ||
        event is KeyUpEvent ||
        !(canEscape?.call() ?? true)) {
      return KeyEventResult.ignored;
    }
    final composing = controller.value.composing;
    if (composing.isValid && !composing.isCollapsed) {
      return KeyEventResult.skipRemainingHandlers;
    }
    if (event is KeyDownEvent && KEscClaim.take(event)) onEscape();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    onKeyEvent: _onKey,
    child: child,
  );
}
