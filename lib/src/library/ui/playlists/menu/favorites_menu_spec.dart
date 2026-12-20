import 'package:hilody_ui/hilody_ui.dart';

import '../../../domain/playlists/playlist_models.dart';
import '../../add_to_playlist/add_to_playlist.dart';
import '../../library_locations.dart';
import '../../menus/copy_menu.dart';
import '../../menus/go_to_menu.dart';
import '../../menus/menu_items.dart';
import '../../menus/menu_model.dart';
import '../../menus/menu_origin.dart';
import '../../playlist_common/playlist_labels.dart';
import '../dialogs/playlist_confirm_flows.dart';
import 'playlist_menu_actions.dart';
import 'playlist_menu_rows.dart';

/// Menu of Favorites in the fixed group order.
///
/// No edit, delete, cover button or "Ask AI"; the 4-slot action bar keeps
/// "Like all" in place, dimmed ("Already in Favorites"). [onOwnPage] hides
/// "Go to Favorites", Play and Shuffle.
MenuSpec buildFavoritesMenu(
  PlaylistDetail detail,
  MenuEnv env, {
  required bool onOwnPage,
  required bool desktop,
  required DateTime today,
}) {
  final l10n = env.l10n;
  final summary = detail.summary;
  final name = playlistDisplayName(l10n, summary);
  final playable = detail.playableIds;
  final count = detail.entries.length;
  final copyName = l10n.playlistFavoritesCopyName(
    playlistMenuDate(l10n, today),
  );

  final goResult = buildGoToRow(l10n, [
    if (!onOwnPage)
      GoDestination(
        kind: GoDestKind.playlist,
        name: name,
        directIcon: KIcons.favorites,
        directTitle: l10n.playlistMenuGoToFavorites,
        action: MenuAction.go(LibraryLocations.playlist(summary.uid)),
      ),
  ]);
  final copyResult = buildCopyRow(l10n, [
    CopyField(kind: CopyFieldKind.playlistName, value: name),
  ]);

  final advanced = [
    [
      MenuItemSpec(
        MenuItemId.playlistSaveAs,
        icon: KIcons.duplicate,
        title: l10n.playlistMenuSaveAs,
        subtitle: copyName,
        action: MenuAction.run(
          (ctx) => saveFavoritesAsPlaylist(ctx, summary.uid, copyName),
        ),
      ),
      ...playlistExportRows(detail, l10n, withRelative: false),
    ],
    [
      if (detail.unavailableCount > 0) playlistRemoveMissingRow(detail, l10n),
      MenuItemSpec(
        MenuItemId.playlistClearFavorites,
        icon: KIcons.heartOff,
        title: l10n.playlistMenuClearFavorites,
        subtitle: l10n.playlistMenuClearFavoritesHint(count),
        danger: true,
        enabled: count > 0,
        action: MenuAction.run((ctx) => clearFavoritesFlow(ctx, detail)),
      ),
    ],
  ];

  final copyRequest = playlistCopyRequest(detail, l10n);
  final bar = collectionActionBar(
    ids: playable,
    favoriteDisabledReason: l10n.libraryMenuBarAlreadyFavorites,
    playlistAction: MenuAction.run(
      (ctx) => showAddToPlaylist(ctx, copyRequest),
    ),
  );
  final contextGroup = playRows(
    l10n,
    playable,
    playlistPlayContext(l10n, summary),
    own: onOwnPage,
  );
  final saveGroup = bar != null
      ? const <MenuItemSpec>[]
      : [playlistCopyToRow(detail, l10n)];
  final goCopyGroup = <MenuItemSpec>[?goResult.row, ?copyResult.row];

  return MenuSpec(
    header: playlistMenuHeader(summary, l10n, desktop: desktop),
    groups: withAdvanced(
      [contextGroup, saveGroup, goCopyGroup],
      advanced,
      l10n.libraryMenuAdvanced,
    ),
    advanced: advanced,
    queueIds: playable,
    actionBar: bar,
    origin: MenuOrigin.playlist(summary.uid),
  );
}
