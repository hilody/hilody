import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../foundation/ui/leave_root_pages.dart';
import '../../playback/state/now_playing_panel.dart';
import '../state/now_playing_cover_away.dart';
import 'now_playing_route.dart';

NowPlayingRoute? _route;

/// Whether Now Playing is open as a page of its own, under whatever covers it.
bool get nowPlayingRouteOpen => _route?.isActive ?? false;

/// Shows Now Playing from wherever the user is: the shell's panel when the
/// shell is on top, back down to whichever Now Playing is already open, and a
/// page of its own over anything else. Never two of them.
void openNowPlaying(WidgetRef ref, GoRouter router) {
  final navigator = router.routerDelegate.navigatorKey.currentState;
  if (navigator == null) return;
  final own = _route;
  if (own != null && own.isActive) {
    // It may leave by itself while a page above asks first: stop there then.
    unawaited(popRootUntil(navigator, (top) => top == own || !own.isActive));
    return;
  }
  final config = router.routerDelegate.currentConfiguration;
  final overShell = config.matches.first is ShellRouteMatch;
  final panel = ref.read(nowPlayingPanelProvider);
  if (overShell && (topRouteOf(navigator)?.isFirst ?? false)) {
    ref.read(nowPlayingPanelProvider.notifier).open();
  } else if (panel.open) {
    unawaited(popRootUntil(navigator, (top) => top.isFirst));
  } else {
    // The field under the page must not bring the keyboard back on close.
    FocusManager.instance.primaryFocus?.unfocus();
    final route = _route = NowPlayingRoute(
      router,
      ref.read(nowPlayingCoverAwayProvider),
    );
    unawaited(navigator.push(route));
  }
}
