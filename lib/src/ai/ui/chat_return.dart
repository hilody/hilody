import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../state/chat_return.dart';
import 'chat_host.dart';

/// Whether Back at [path] leads to the phone chat (a settings page the chat
/// opened, at exactly that page).
bool chatReturnAt(ChatReturn? pending, String path) =>
    pending != null && pending.settingsPath == path;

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
  unawaited(_showChatOver(router, pending!.underLocation));
  return true;
}

Future<void> _showChatOver(GoRouter router, String under) async {
  router.go(under);
  // `go` applies its location asynchronously; push on the new stack.
  await Future<void>.delayed(Duration.zero);
  await router.push<void>(chatPath);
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
