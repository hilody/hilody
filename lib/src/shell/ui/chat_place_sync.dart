import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../ai/state/chat_return.dart';
import '../../foundation/ui/leave_root_pages.dart';
import '../state/chat_place.dart';
import 'chat_host_shell.dart';

/// Follows the phone's chat page in the router's stack and says where the
/// chat is. Every way out ends with `/chat` leaving that stack, so leaving is
/// seen here once, whoever asked for it.
class ChatPlaceSync {
  ChatPlaceSync(this._ref);

  final WidgetRef _ref;

  /// The route of the chat page, to see when its way out ends.
  TransitionRoute<dynamic>? _route;

  /// The animation of a page on its way out, and what waits for its end.
  Animation<double>? _animation;
  AnimationStatusListener? _onEnd;

  /// Call after a route change, not during a build.
  void sync(GoRouter router, {required bool desktop}) {
    final notifier = _ref.read(chatPlaceProvider.notifier);
    if (chatPageInStack(router)) {
      if (_ref.read(chatPlaceProvider) != ChatPlace.open) {
        // The page before may still be on its way out.
        dispose();
        _route = null;
        notifier.opened();
      }
      _remember(router);
      return;
    }
    if (_ref.read(chatPlaceProvider) != ChatPlace.open) return;
    final animation = _route?.animation;
    _route = null;
    // The desktop has the panel, and a chat that opened Settings comes back
    // by Back.
    if (desktop || _ref.read(chatReturnProvider) != null) {
      notifier.putAway();
      return;
    }
    notifier.left();
    if (animation == null || animation.status == AnimationStatus.dismissed) {
      notifier.landed();
      return;
    }
    dispose();
    _animation = animation;
    animation.addStatusListener(
      _onEnd = (status) {
        if (status != AnimationStatus.dismissed) return;
        dispose();
        // A page dropped by `go` is dismissed during a build.
        scheduleMicrotask(() {
          if (_ref.context.mounted) notifier.landed();
        });
      },
    );
  }

  /// Remembers the chat's route once it is on top. Sheets and Now Playing over
  /// it are not in the router's stack: only a page can be the chat.
  void _remember(GoRouter router) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_ref.context.mounted || !chatPageOnTop(router)) return;
      final navigator = router.routerDelegate.navigatorKey.currentState;
      if (navigator == null) return;
      final top = topRouteOf(navigator);
      if (top is TransitionRoute && top.settings is Page) _route = top;
    });
  }

  /// Stops waiting for a page on its way out.
  void dispose() {
    final onEnd = _onEnd;
    if (onEnd != null) _animation?.removeStatusListener(onEnd);
    _animation = null;
    _onEnd = null;
  }
}
