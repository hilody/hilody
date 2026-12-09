import 'dart:async' show scheduleMicrotask;

import 'package:flutter/services.dart'
    show KeyDownEvent, KeyEvent, LogicalKeyboardKey;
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

  /// A `Focus` key handler, not `Shortcuts` + `DismissIntent`: a `Scaffold`
  /// (the toast host of a sheet has one) answers `DismissIntent` itself with a
  /// disabled drawer action, which swallowed Esc whenever focus was on a
  /// control below it. The key handler sees the key before any such action.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape) {
      return KeyEventResult.ignored;
    }
    // Esc that already closed something above this route is not for it.
    if (KEscClaim.take(event)) {
      final onDismiss = widget.onDismiss;
      onDismiss != null ? onDismiss() : Navigator.of(context).maybePop();
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) =>
      Focus(focusNode: _node, onKeyEvent: _onKey, child: widget.child);
}
