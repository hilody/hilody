import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../../extension/state/registry_entries.dart';

List<RouteMatchBase> _innerMatches(GoRouter router) {
  var matches = router.routerDelegate.currentConfiguration.matches;
  while (matches.isNotEmpty && matches.last is ShellRouteMatch) {
    matches = (matches.last as ShellRouteMatch).matches;
  }
  return matches;
}

/// How many pushed pages of the innermost shell lie from the lowest footer
/// (Settings) page that does not belong to [current] up to the top: a Settings
/// page opened with `push` from another tab lands inside this tab's branch,
/// and pages pushed above it go with it. Zero when the pushed pages are the
/// tab's own, another tab's (a library page opened from Home stays with its
/// tab) or nothing is pushed.
int foreignPushedCount(
  GoRouter router,
  NavItem? current,
  Iterable<NavItem> items,
) {
  if (current == null) return 0;
  final matches = _innerMatches(router);
  var lowest = -1;
  for (var i = matches.length - 1; i >= 0; i--) {
    final m = matches[i];
    // reuse-ok: router-top-location: walks every pushed page of the inner shell
    if (m is! ImperativeRouteMatch) break;
    final path = m.matches.uri.path;
    if (!current.containsLocation(path) &&
        items.any((n) => n.footer && n.containsLocation(path))) {
      lowest = i;
    }
  }
  return lowest < 0 ? 0 : matches.length - lowest;
}

/// The top page and the depth, to tell whether a pop took effect.
(int, Object?) _topOf(GoRouter router) {
  final matches = _innerMatches(router);
  return (matches.length, matches.isEmpty ? null : matches.last.pageKey);
}

/// The newest leave wins: a nav tap while an older leave still waits (for a
/// frame or for a page's exit question) makes the older one end without
/// switching.
int _generation = 0;

/// The frame after the latest pop: a leave that finds nothing to pop still
/// waits for it before it switches. Cleared when that frame ended.
Future<void>? _popFrame;

/// Leaves the current tab through the nav: first pops the footer (Settings)
/// pages other tabs pushed into it (a visit, not the tab's own place, so the
/// tab shows its own page when the user comes back), then runs [switchBranch].
/// Pages of other regular tabs pushed into it stay with the tab.
///
/// go_router saves a branch's location from the widget when it rebuilds, so
/// switching in the same frame as the pop would still restore the popped
/// page: after popping, the switch waits for the next frame. With nothing to
/// pop the switch runs at once.
///
/// A page with an `onExit` (the prompt editor) does not leave at once: the
/// pop waits for its answer, including a dialog the page opened. When the page
/// stays (the user keeps the edits) the tab switch is cancelled. A newer call
/// (any nav tap) cancels an older one that still waits.
Future<void> leaveBranch(
  BuildContext context,
  GoRouter router,
  NavItem? current,
  Iterable<NavItem> items,
  VoidCallback switchBranch,
) async {
  final generation = ++_generation;
  if (foreignPushedCount(router, current, items) == 0) {
    final frame = _popFrame;
    if (frame != null) {
      await frame;
      if (generation != _generation || !context.mounted) return;
    }
    switchBranch();
    return;
  }
  final root = Navigator.of(context, rootNavigator: true);
  // Each pop removes one page (or the loop ends): bounded by the depth.
  for (
    var left = foreignPushedCount(router, current, items);
    left > 0;
    left = foreignPushedCount(router, current, items)
  ) {
    final before = _topOf(router);
    router.pop();
    final frame = WidgetsBinding.instance.endOfFrame;
    _popFrame = frame;
    // Cleared once that frame ended, so a later leave switches at once.
    unawaited(
      frame.whenComplete(() {
        if (identical(_popFrame, frame)) _popFrame = null;
      }),
    );
    if (!await _left(router, root, before, generation)) return;
  }
  await WidgetsBinding.instance.endOfFrame;
  if (generation != _generation || !context.mounted) return;
  switchBranch();
}

/// Whether the pop that started at [before] took effect and this leave is
/// still the newest. False when the page stayed (its exit question was
/// answered "keep") or another leave started.
Future<bool> _left(
  GoRouter router,
  NavigatorState root,
  (int, Object?) before,
  int generation,
) async {
  bool stayed() => _topOf(router) == before;
  // An `onExit` answers in a microtask or two.
  for (var i = 0; i < 3 && stayed(); i++) {
    await Future<void>.delayed(Duration.zero);
  }
  // A dialog over the shell is the page asking the user.
  while (stayed() &&
      root.mounted &&
      root.canPop() &&
      generation == _generation) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  return !stayed() && generation == _generation;
}
