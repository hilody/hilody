import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../state/chat_return.dart';
import '../../library/domain/library_tabs.dart';
import '../../library/ui/library_locations.dart';
import '../../library/ui/router_top_location.dart';
import '../../playback/state/now_playing_panel.dart';
import 'chat_host.dart';

/// Whether Back at [path] leads to the phone chat (a settings page the chat
/// opened, at exactly that page).
bool chatReturnAt(ChatReturn? pending, String path) =>
    pending != null && pending.openedPath == path;

/// Back from a settings page the phone chat opened: shows the page the chat
/// covered, then the chat on top of it (its conversation and draft live in
/// providers, so the chat comes back as it was). The page below changes
/// without a transition, so only the chat slides in; for a library detail the
/// pages below also move, as the list and then the detail are put back while
/// the chat comes up. Returns false when
/// nothing is pending at the router's top page.
bool returnToChatIfPending(WidgetRef ref, GoRouter router) {
  final pending = ref.read(chatReturnProvider);
  final path = routerTopPath(router);
  if (!chatReturnAt(pending, path)) return false;
  final panel = ref.read(nowPlayingPanelProvider.notifier);
  ref.read(chatReturnProvider.notifier).clear();
  unawaited(_showChatOver(router, pending!, panel));
  return true;
}

Future<void> _showChatOver(
  GoRouter router,
  ChatReturn target,
  NowPlayingPanel panel,
) async {
  // A library detail restored with `go` would be alone in its tab, with no
  // page to leave to: put the library list below it and push the detail.
  final detail = isLibraryDetail(target.underLocation);
  if (detail) {
    router.go(LibraryLocations.root);
  } else {
    router.go(target.underLocation, extra: target.underExtra);
  }
  if (Uri.parse(target.underLocation).path != target.openedPath) {
    await _untilLeft(router, target.openedPath);
  }
  if (detail) {
    // Let the list lay out before it is covered (its tab bar centres itself
    // after the frame and needs a size).
    await WidgetsBinding.instance.endOfFrame;
    unawaited(
      router.push<void>(target.underLocation, extra: target.underExtra),
    );
  }
  final shown = router.push<void>(chatPath);
  await WidgetsBinding.instance.endOfFrame;
  if (target.nowPlayingOpen &&
      router.routerDelegate.currentConfiguration.last.matchedLocation ==
          chatPath) {
    panel.open(animate: false);
  }
  await shown;
}

/// A page below a library list (album, artist, genre, language and their
/// see-all pages), as opposed to the list pages themselves.
@visibleForTesting
bool isLibraryDetail(String location) {
  final segments = Uri.parse(location).pathSegments;
  if (segments.length < 2 || '/${segments.first}' != LibraryLocations.root) {
    return false;
  }
  return segments.length > 2 ||
      !LibraryTab.values.any((t) => t.name == segments[1]);
}

/// Completes once the top page is no longer [path] (the `go` took effect), or
/// after a safety timeout so Back never hangs. Only the top page counts: a
/// page below it with the same path or an ancestor path does not hold it.
Future<void> _untilLeft(GoRouter router, String path) {
  if (routerTopPath(router) != path) return Future.value();
  final done = Completer<void>();
  void listener() {
    if (routerTopPath(router) != path && !done.isCompleted) done.complete();
  }

  router.routerDelegate.addListener(listener);
  return done.future
      .timeout(const Duration(seconds: 2), onTimeout: () {})
      .whenComplete(() => router.routerDelegate.removeListener(listener));
}

/// Where the page below the chat page is (null: chat not in the stack or its
/// first page).
({String location, Object? extra})? locationUnderChat(GoRouter router) =>
    routerLocationBelow(router, chatPath);

/// Whether [location] is a Settings page (the only pages whose Back leads to
/// the chat; the library's own back arrows cannot know about the chat).
bool isSettingsLocation(String location) {
  final path = Uri.parse(location).path;
  return path == '/settings' || path.startsWith('/settings/');
}

/// Deepest location of [match] (a shell match stands for the page inside it).
String leafLocation(RouteMatchBase match) =>
    match is ShellRouteMatch && match.matches.isNotEmpty
    ? leafLocation(match.matches.last)
    : match.matchedLocation;

/// Path of the page on top, pushed pages included (the router's own `uri`
/// keeps the base location of a push).
String routerTopPath(GoRouter router) => Uri.parse(
  leafLocation(router.routerDelegate.currentConfiguration.matches.last),
).path;

/// Whether the page at [path] is anywhere in the router's stack (pages pushed
/// above it, wherever their paths live, keep it there).
bool pathInStack(GoRouter router, String path) {
  bool inMatch(RouteMatchBase m) =>
      Uri.parse(m.matchedLocation).path == path ||
      (m is ShellRouteMatch && m.matches.any(inMatch));
  return router.routerDelegate.currentConfiguration.matches.any(inMatch);
}
