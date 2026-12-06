import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../state/chat_return.dart';
import 'chat_host.dart';

/// Whether Back at [path] leads to the phone chat (a settings page the chat
/// opened, at exactly that page).
bool chatReturnAt(ChatReturn? pending, String path) =>
    pending != null && pending.openedPath == path;

/// Back from a settings page the phone chat opened: shows the page the chat
/// covered, then the chat on top of it (its conversation and draft live in
/// providers, so the chat comes back as it was). The page below changes
/// without a transition, so only the chat slides in. Returns false when
/// nothing is pending at the router's top page.
bool returnToChatIfPending(WidgetRef ref, GoRouter router) {
  final pending = ref.read(chatReturnProvider);
  final path = routerTopPath(router);
  if (!chatReturnAt(pending, path)) return false;
  ref.read(chatReturnProvider.notifier).clear();
  unawaited(_showChatOver(router, pending!));
  return true;
}

Future<void> _showChatOver(GoRouter router, ChatReturn target) async {
  router.go(target.underLocation, extra: target.underExtra);
  await _untilLeft(router, target.openedPath);
  await router.push<void>(chatPath);
}

/// Completes once [path] is no longer in the stack (the `go` took effect), or
/// after a safety timeout so Back never hangs.
Future<void> _untilLeft(GoRouter router, String path) {
  if (!pathInStack(router, path)) return Future.value();
  final done = Completer<void>();
  void listener() {
    if (!pathInStack(router, path) && !done.isCompleted) done.complete();
  }

  router.routerDelegate.addListener(listener);
  return done.future
      .timeout(const Duration(seconds: 2), onTimeout: () {})
      .whenComplete(() => router.routerDelegate.removeListener(listener));
}

/// Where the page below the chat page is: its full location and `extra`
/// (a pushed page keeps its own, a page reached with `go` is the router's
/// base). Null when the chat is not in the stack or is its first page.
({String location, Object? extra})? locationUnderChat(GoRouter router) {
  final config = router.routerDelegate.currentConfiguration;
  final chat = config.matches.indexWhere((m) => m.matchedLocation == chatPath);
  if (chat <= 0) return null;
  var under = config.matches[chat - 1];
  while (under is ShellRouteMatch && under.matches.isNotEmpty) {
    under = under.matches.last;
  }
  return under is ImperativeRouteMatch
      ? (location: under.matches.uri.toString(), extra: under.matches.extra)
      : (location: config.uri.toString(), extra: config.extra);
}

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
