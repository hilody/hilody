import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/ui/leave_root_pages.dart';
import '../../../media/domain/track_info.dart';
import '../menus/menu_action_runner.dart';
import '../menus/menu_model.dart';
import '../menus/menu_origin.dart';
import '../menus/open_menu.dart';
import 'song_info_actions.dart';
import 'song_info_hero.dart';
import 'song_info_view.dart';

/// What the info route hands back when it closes: nothing (pull, Back, Esc, ⌄, ✕) or
/// a library page to open (a link, "go to folder").
sealed class SongInfoResult {
  const SongInfoResult();

  const factory SongInfoResult.open(String location, {String? extra}) =
      SongInfoOpen;
}

class SongInfoOpen extends SongInfoResult {
  const SongInfoOpen(this.location, {this.extra});

  final String location;

  /// The name the opened page is given; null for a library page.
  final String? extra;
}

/// The info route last opened. While it is on top a second swipe or tap
/// opens nothing; one left under other pages makes way for the new one. A
/// route whose navigator is gone is not active, so this cannot stay stuck.
Route<dynamic>? _openRoute;

/// Closes the menu under [_openRoute], if it still has one.
VoidCallback? _closeOpenMenu;

/// Opens the info of [info] straight (a swipe, Alt+Enter): no menu below, so
/// its header has ⋮, which opens the song menu over it with the page's own
/// rows ([playlistGroup], [favoriteRow]) and [origin]. Back returns to where
/// the user was. [group] (an id of `buildSongInfoGroups`) is where the page
/// stands when it opens; [beforeNavigate] runs before a link, or "go to" in
/// its ⋮, opens its page (the info closes first).
Future<void> openSongInfo(
  BuildContext context,
  TrackInfo info, {
  MenuOrigin origin = const MenuOrigin.list(),
  List<MenuItemSpec> playlistGroup = const [],
  bool favoriteRow = true,
  bool viaKeyboard = false,
  String? group,
  VoidCallback? beforeNavigate,
}) => showSongInfo(
  context,
  info,
  origin: origin,
  playlistGroup: playlistGroup,
  favoriteRow: favoriteRow,
  viaKeyboard: viaKeyboard,
  group: group,
  beforeNavigate: beforeNavigate,
);

/// Shows the info route of [info] on the root navigator. With [menuBelow] the
/// song menu is the route right under it (the `›` of its header): the header
/// has no ⋮, closing returns to the menu, and a link closes the menu too.
/// [beforeNavigate] runs before a link opens its page, so whatever sits over
/// the app (Now Playing, the queue sheet) closes first: the menu passes its
/// own (with [menuBelow]), a straight open the caller's, which the ⋮ inside
/// runs after closing the info. [group] scrolls the page to that group.
Future<void> showSongInfo(
  BuildContext context,
  TrackInfo info, {
  MenuOrigin origin = const MenuOrigin.list(),
  List<MenuItemSpec> playlistGroup = const [],
  bool favoriteRow = true,
  bool menuBelow = false,
  bool viaKeyboard = false,
  VoidCallback? beforeNavigate,
  String? group,
}) async {
  final open = _openRoute;
  if (open != null && open.isActive) {
    if (open.isCurrent) return;
    // Its menu goes with it, or Back would stop there later.
    _closeOpenMenu?.call();
    open.navigator?.removeRoute(open);
  }
  final navigator = Navigator.of(context, rootNavigator: true);
  final root = navigator.context;
  final container = ProviderScope.containerOf(context, listen: false);
  final l10n = AppLocalizations.of(context);
  Route<SongInfoResult>? infoRoute;
  void closeInfo() {
    final route = infoRoute;
    if (route != null && route.isActive) navigator.removeRoute(route);
  }

  // The menu was built with the old values: a saved edit closes it, so the
  // user does not come back to them.
  var menuOpen = menuBelow;
  void closeMenu() {
    final route = infoRoute;
    if (!menuOpen || route == null || !route.isActive) return;
    menuOpen = false;
    navigator.removeRouteBelow(route);
  }

  // A link or "go to folder": the menu under the info (if any) goes first,
  // then the info closes with the location.
  void openLocation(String location, {String? extra}) {
    final route = infoRoute;
    // Not current: closing already, or covered, and the pop would take the
    // route on top instead.
    if (route == null || !route.isCurrent) return;
    closeMenu();
    navigator.pop(SongInfoResult.open(location, extra: extra));
  }

  final closed = showKOverlayPage<SongInfoResult>(
    root,
    title: l10n.libraryMenuSongInfo,
    viaKeyboard: viaKeyboard,
    closeTooltip: l10n.libraryInfoClose,
    onRoute: (route) {
      infoRoute = _openRoute = route;
      _closeOpenMenu = closeMenu;
    },
    builder: (_) => SongInfoView(
      info: info,
      onOpen: openLocation,
      onSaved: closeMenu,
      group: group,
    ),
    boxHeader: (_) => SongInfoBoxHeader(info: info),
    actions: [
      SongInfoEyeButton(id: info.id),
      if (!menuBelow)
        SongInfoMoreButton(
          onPressed: () => unawaited(
            openSongMenu(
              root,
              info,
              origin: origin,
              playlistGroup: playlistGroup,
              favoriteRow: favoriteRow,
              headerCloses: true,
              reread: true,
              beforeNavigate: beforeBoth(closeInfo, beforeNavigate),
            ),
          ),
        ),
    ],
  );
  final result = await closed;
  if (result is! SongInfoOpen || !root.mounted) return;
  await MenuActionRunner(
    container,
    root,
    beforeNavigate: beforeNavigate,
  ).run(MenuAction.go(result.location, extra: result.extra));
}
