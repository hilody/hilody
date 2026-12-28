import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../ai/state/chat_return.dart';
import '../../ai/state/chat_session.dart';
import '../../ai/ui/chat_host.dart';
import '../../ai/ui/chat_return.dart';
import '../../foundation/ui/leave_root_pages.dart';
import '../../playback/state/now_playing_panel.dart';
import '../../screens/now_playing/ui/mobile/chat_queue_sheet.dart';
import '../state/chat_place.dart';
import '../state/right_panel.dart';
import 'minimised_layer.dart';
import 'minimised_look.dart';
import 'open_now_playing.dart';

/// Whether the phone's chat page is the top route.
bool chatPageOnTop(GoRouter router) =>
    router.routerDelegate.currentConfiguration.last.matchedLocation == chatPath;

/// Whether the chat page is anywhere in the stack.
bool chatPageInStack(GoRouter router) => router
    .routerDelegate
    .currentConfiguration
    .matches
    .any((m) => m.matchedLocation == chatPath);

/// System Back on the chat page with no answer running closes the chat for
/// good: nothing is left in the round button. False, and nothing changes, when
/// Back is not this: another route is on top, the chat has something to step
/// out of first (a rename, the history), or the AI is busy (the page then
/// leaves by Back's usual way and the chat is minimised).
bool closeIdleChat(WidgetRef ref, GoRouter router) {
  final navigator = router.routerDelegate.navigatorKey.currentState;
  if (navigator == null || !chatPageOnTop(router)) return false;
  final top = topRouteOf(navigator);
  if (top is! ModalRoute ||
      top.settings is! Page ||
      top.isFirst ||
      top.willHandlePopInternally ||
      top.popDisposition != RoutePopDisposition.pop) {
    return false;
  }
  if (ref.read(chatSessionProvider).turnState.isRunning) return false;
  ref.read(chatPlaceProvider.notifier).putAway();
  router.pop();
  return true;
}

/// The location of the page the chat covers: the top route while the chat page
/// is not in the stack. Null once it is (it is on top, or a page opened from
/// inside the chat sits above it): the page it was opened over was written
/// earlier and stays.
String? pageUnderChat(GoRouter router) {
  if (chatPageInStack(router)) return null;
  return router.routerDelegate.currentConfiguration.last.matchedLocation;
}

/// Whether the chat was opened from Now Playing as a page of its own. Kept from
/// the opening: Now Playing leaves by itself when the queue ends, and the pages
/// under it stay under the chat.
bool _overNowPlaying = false;

/// Shows the phone's chat page once: pushed when it is not open, brought back
/// to the top when pages or sheets are over it, left alone when it is on top.
/// A pushed page grows out of [from], a rectangle of the whole app; without one
/// it slides up.
void openChatPage(GoRouter router, {Rect? from}) {
  if (chatPageInStack(router)) {
    unawaited(_popToChat(router));
    return;
  }
  _overNowPlaying = nowPlayingRouteOpen;
  router.push(
    chatPath,
    extra: from == null ? null : [from.left, from.top, from.width, from.height],
  );
}

Future<void> _popToChat(GoRouter router) async {
  final navigator = router.routerDelegate.navigatorKey.currentState;
  // A route closed on the way may take the chat with it: stop then, or
  // everything under it would be popped too.
  while (navigator != null && navigator.mounted && chatPageInStack(router)) {
    final top = topRouteOf(navigator);
    // go_router does not list sheets and dialogs, only the navigator does.
    if (chatPageOnTop(router) && top?.settings is Page) return;
    // A route's own guard (an unsaved edit) may refuse, and maybePop answers
    // true all the same: stop when the route is still there.
    if (!await navigator.maybePop() || (top?.isActive ?? false)) return;
  }
}

/// The shell's [ChatHost]: the chat is the right panel on desktop and a page
/// on the root navigator on the phone. [router] is read when needed, so the
/// host works whichever router is current.
class ChatHostShell implements ChatHost {
  ChatHostShell(this._ref, this._router);

  final Ref _ref;
  final GoRouter Function() _router;

  @override
  // The shell decides, not the route stack: a page above the phone's chat
  // page must not make `close` shut the (closed) panel.
  bool get isPanel => _ref.read(rightPanelProvider) == RightPanelKind.chat;

  @override
  Widget get buttonIcon => const ChatMark(dimension: 28);

  @override
  Rect? placeToShrinkInto() {
    // The overlay's context: a theme or media read through the navigator's own
    // would rebuild every open route at each change.
    final context =
        _router().routerDelegate.navigatorKey.currentState?.overlay?.context;
    if (context == null ||
        // Nothing to keep: the button will not show the chat.
        _ref.read(minimisedChatProvider) == null ||
        FormFactor.of(context) != FormFactor.mobile ||
        // The button is off the screen under the player panel.
        _ref.read(nowPlayingPanelProvider).open) {
      return null;
    }
    return minimisedRectOf(context, minimisedPlaceOf(context));
  }

  @override
  void close() {
    if (isPanel) {
      _ref.read(rightPanelProvider.notifier).close();
      return;
    }
    final router = _router();
    if (router.canPop()) {
      router.pop();
    } else {
      router.go('/');
    }
  }

  @override
  void openQueue() {
    if (isPanel) {
      _ref.read(rightPanelProvider.notifier).show(RightPanelKind.queue);
      return;
    }
    final navigator = _router().routerDelegate.navigatorKey.currentState;
    if (navigator == null) return;
    // Opened over Now Playing, the chat has more pages under it, and "Go to"
    // has to leave them too.
    unawaited(
      showChatQueueSheet(
        navigator.context,
        beforeNavigate: _overNowPlaying
            ? () => leaveRootPages(navigator)
            : null,
      ),
    );
  }

  @override
  // The panel sits beside the page, so `go` swaps the page under it. On the
  // phone the chat is a page. A page outside the shell pushes over it. A
  // Settings page is a shell branch route, which cannot be pushed over a page
  // of the same shell: `go` there and remember the way back (the page the chat
  // covered, then the chat). Any other shell page (a playlist) closes the chat
  // and follows the tab's own Back rules.
  void openSettings(String location) {
    final router = _router();
    if (isPanel) {
      router.go(location);
      return;
    }
    final inShell = router.configuration
        .findMatch(Uri.parse(location))
        .matches
        .any((m) => m is ShellRouteMatch);
    if (!inShell) {
      unawaited(router.push(location));
      return;
    }
    final under = locationUnderChat(router);
    final wasOpen = _ref.read(nowPlayingPanelProvider).open;
    void go() {
      // Coming Back, the chat is straight over the shell.
      _overNowPlaying = false;
      if (under == null || !isSettingsLocation(location)) {
        _ref.read(chatReturnProvider.notifier).clear();
        _ref.read(nowPlayingPanelProvider.notifier).close();
        router.go(location);
        return;
      }
      _ref.read(nowPlayingPanelProvider.notifier).close();
      // Back shows the chat again: nothing to keep in the round button.
      _ref.read(chatPlaceProvider.notifier).putAway();
      _ref
          .read(chatReturnProvider.notifier)
          .set(
            ChatReturn(
              openedPath: Uri.parse(location).path,
              underLocation: under.location,
              underExtra: under.extra,
              nowPlayingOpen: wasOpen,
            ),
          );
      router.go(location);
      _watchReturn(router);
    }

    // The pages under Now Playing are left first, and one that asks may keep
    // the user there.
    if (_overNowPlaying) {
      fromShell(router, go);
    } else {
      go();
    }
  }

  VoidCallback? _stopWatching;

  /// Drops the remembered return once the settings page it was made for is
  /// no longer in the stack (popped, or replaced by a tab, the sidebar or a
  /// link); pages pushed above it keep it.
  void _watchReturn(GoRouter router) {
    _stopWatching?.call();
    // The first notifications may still describe the old stack: wait until
    // the opened page has been seen before treating its absence as leaving.
    var seen = false;
    void listener() {
      final pending = _ref.read(chatReturnProvider);
      if (pending == null) {
        _stopWatching?.call();
        return;
      }
      if (pathInStack(router, pending.openedPath)) {
        seen = true;
      } else if (seen) {
        _ref.read(chatReturnProvider.notifier).clear();
        _stopWatching?.call();
        // No way back through Settings any more. After the current work: a
        // route change can arrive during a build.
        scheduleMicrotask(() {
          if (!chatPageInStack(router)) {
            _ref.read(chatPlaceProvider.notifier).leaveBehind();
          }
        });
      }
    }

    router.routerDelegate.addListener(listener);
    seen = pathInStack(router, _ref.read(chatReturnProvider)?.openedPath ?? '');
    _stopWatching = () {
      router.routerDelegate.removeListener(listener);
      _stopWatching = null;
    };
  }
}
