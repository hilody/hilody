import 'dart:async' show scheduleMicrotask;

import 'package:flutter/services.dart'
    show KeyDownEvent, KeyEvent, KeyRepeatEvent, LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

import 'k_esc_claim.dart';

/// Esc closes the route and is consumed here, so a shortcut of the shell
/// above the route never sees it.
///
/// Keeps keyboard focus inside the route: after the first frame, when nothing
/// in the route holds focus, this scope takes it (so Esc works with a content
/// that has no focusable child). It never asks for focus up front, so an
/// `autofocus` in the first content keeps winning. Content that appears later
/// (a screen swapped in) asks for focus itself with `requestFocus`, as an
/// `autofocus` is ignored while some node of the route already has focus.
class KModalEscScope extends StatefulWidget {
  const KModalEscScope({super.key, required this.child, this.onDismiss});

  final Widget child;

  /// What Esc does; closes the route (`Navigator.maybePop`) when null. For a
  /// page that leaves in its own way (a go_router page with a lyrics screen
  /// above it).
  final VoidCallback? onDismiss;

  @override
  State<KModalEscScope> createState() => _KModalEscScopeState();
}

class _KModalEscScopeState extends State<KModalEscScope> {
  final _node = FocusNode(debugLabel: 'KModalEscScope', skipTraversal: true);

  @override
  void initState() {
    super.initState();
    // Autofocus requests of the content are applied in a microtask after the
    // first build; look only once they have been.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      scheduleMicrotask(() {
        if (!mounted) return;
        if (FocusScope.of(context).focusedChild == null) _node.requestFocus();
      });
    });
  }

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  /// The Esc press the focus tree is handling: noted here, because the
  /// `DismissIntent` action that follows gets no event to claim.
  KeyEvent? _pressed;

  /// Runs before the `Shortcuts` below: an Esc that something above this
  /// route already claimed is theirs, and is not turned into a dismissal.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event.logicalKey != LogicalKeyboardKey.escape) {
      return KeyEventResult.ignored;
    }
    // A held Esc repeats: only the press itself closes, or the route under
    // this one (focus lands there when this closes) would close on a repeat.
    if (event is KeyRepeatEvent) return KeyEventResult.handled;
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (KEscClaim.isTaken(event)) return KeyEventResult.handled;
    final focused = FocusManager.instance.primaryFocus?.context;
    // While a text field composes, Esc is the input method's: left unhandled
    // for the platform, and no shortcut above may turn it into a dismissal.
    final composing = focused
        ?.findAncestorStateOfType<EditableTextState>()
        ?.textEditingValue
        .composing;
    if (composing != null && composing.isValid && !composing.isCollapsed) {
      return KeyEventResult.skipRemainingHandlers;
    }
    _pressed = event;
    // The innermost *enabled* dismiss action from the focused widget runs. A
    // `Scaffold` registers a disabled one (for its drawer), and the shortcut
    // machinery would stop at it, so Esc was lost whenever focus was on a
    // control below a scaffold. A text field's or an autocomplete's action is
    // enabled and still passes Esc outward when it has nothing open.
    if (focused != null && _invokeEnabledDismiss(focused)) {
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  static bool _invokeEnabledDismiss(BuildContext from) {
    const intent = DismissIntent();
    var invoked = false;
    from.visitAncestorElements((element) {
      final widget = element.widget;
      if (widget is Actions) {
        final action = widget.actions[DismissIntent];
        // The focused context goes to both calls, as the SDK does, and the
        // default dispatcher avoids a dependency outside build.
        final enabled = action is ContextAction<Intent>
            ? action.isEnabled(intent, from)
            : action?.isEnabled(intent) ?? false;
        if (action != null && enabled) {
          const ActionDispatcher().invokeAction(action, intent, from);
          invoked = true;
          return false;
        }
      }
      return true;
    });
    return invoked;
  }

  Object? _dismiss(DismissIntent intent) {
    final pressed = _pressed;
    _pressed = null;
    if (pressed != null && !KEscClaim.take(pressed)) return null;
    final onDismiss = widget.onDismiss;
    onDismiss != null ? onDismiss() : Navigator.of(context).maybePop();
    return null;
  }

  /// `Shortcuts` + `DismissIntent`, so Esc reaches the innermost overlay
  /// first: a text field's context menu, an autocomplete list or a menu hide
  /// themselves, and only an Esc nobody wanted closes the route. A `Scaffold`
  /// below this scope answers `DismissIntent` itself and stops the chain: put
  /// [KEscForward] under it.
  @override
  Widget build(BuildContext context) => Shortcuts(
    shortcuts: const {
      SingleActivator(LogicalKeyboardKey.escape, includeRepeats: false):
          DismissIntent(),
    },
    child: Actions(
      actions: {
        DismissIntent: CallbackAction<DismissIntent>(onInvoke: _dismiss),
      },
      child: Focus(focusNode: _node, onKeyEvent: _onKey, child: widget.child),
    ),
  );
}

/// Under a `Scaffold` inside a [KModalEscScope] route: hands `DismissIntent`
/// on to the scope instead of letting the scaffold's disabled drawer action
/// end the chain. [from] is a context above that scaffold.
class KEscForward extends StatelessWidget {
  const KEscForward({super.key, required this.from, required this.child});

  final BuildContext from;
  final Widget child;

  @override
  Widget build(BuildContext context) => Actions(
    actions: {
      DismissIntent: CallbackAction<DismissIntent>(
        onInvoke: (intent) => Actions.invoke(from, intent),
      ),
    },
    child: child,
  );
}
