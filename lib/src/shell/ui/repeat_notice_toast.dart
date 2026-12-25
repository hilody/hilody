import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

/// The toast of the repeat button ("Lặp: cả hàng đợi", with Undo when a count
/// was left). Quick presses must leave the last mode on screen, and no other
/// toast may lose its completion, so this does not clear the messenger's queue
/// (a cleared toast never completes its `closed` future, and the removal
/// toasts commit their work there).
///
/// Instead it keeps track of its own toasts:
/// * a newer repeat toast replaces the repeat toast on screen at once, without
///   the exit animation, so the text is never stale and the time restarts;
/// * a repeat toast still waiting in the queue behind another toast removes
///   itself the moment it would be shown, when a newer one is already queued
///   (once per toast, however many root Scaffolds build it).
///
/// Another toast on screen is hidden the usual way (its `closed` future
/// completes, so its completion runs).
class RepeatNoticeToast {
  RepeatNoticeToast._(this._messenger);

  static final _byMessenger = Expando<RepeatNoticeToast>();

  /// Shows [text] (with [actionLabel] when [onAction] is given).
  static void show(
    ScaffoldMessengerState messenger,
    String text, {
    String? actionLabel,
    VoidCallback? onAction,
    Duration duration = const Duration(seconds: 4),
  }) {
    (_byMessenger[messenger] ??= RepeatNoticeToast._(
      messenger,
    ))._show(text, actionLabel, onAction, duration);
  }

  final ScaffoldMessengerState _messenger;

  /// The newest toast; older ones are stale.
  _Toast? _newest;

  /// The newest toast is the one on screen.
  bool _newestOnScreen = false;

  void _show(
    String text,
    String? actionLabel,
    VoidCallback? onAction,
    Duration duration,
  ) {
    final toast = _Toast();
    _newest = toast;
    if (_newestOnScreen) {
      _messenger.removeCurrentSnackBar();
    } else {
      _messenger.hideCurrentSnackBar();
    }
    _newestOnScreen = false;
    final shown = showAppSnackBarOn(
      _messenger,
      text,
      actionLabel: actionLabel,
      onAction: onAction,
      duration: duration,
      // Hidden or removed above; hiding again would hit the toast that took
      // its place.
      hideCurrent: false,
      wrapContent: (child) =>
          _OnScreen(onMounted: () => _mounted(toast), child: child),
    );
    if (shown == null) return;
    unawaited(
      shown.closed.then((_) {
        toast.handled = true;
        if (identical(_newest, toast)) _newestOnScreen = false;
      }),
    );
  }

  /// Called once per root Scaffold that builds [toast] (the messenger gives the
  /// same toast to every one of them), so only the first call acts.
  void _mounted(_Toast toast) {
    if (toast.handled) return;
    toast.handled = true;
    if (identical(toast, _newest)) {
      _newestOnScreen = true;
    } else {
      // A newer one is queued behind this one: skip this one.
      _messenger.removeCurrentSnackBar();
    }
  }
}

/// One shown repeat toast. [handled]: its first build was seen, or it closed.
class _Toast {
  bool handled = false;
}

/// Tells when its toast is first built, which happens when the toast takes the
/// screen (a queued snack bar is not built before that).
class _OnScreen extends StatefulWidget {
  const _OnScreen({required this.onMounted, required this.child});

  final VoidCallback onMounted;
  final Widget child;

  @override
  State<_OnScreen> createState() => _OnScreenState();
}

class _OnScreenState extends State<_OnScreen> {
  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onMounted();
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
