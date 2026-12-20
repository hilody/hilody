import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../media/domain/track_info.dart' show TrackAvailability;
import '../../../domain/ask_ai_target.dart';
import '../../../domain/playlists/playlist_models.dart';
import '../../../domain/playlists/playlist_text_rules.dart';
import '../../../state/playlists/playlist_providers.dart';
import '../../add_to_playlist/add_to_playlist.dart';
import '../../library_locations.dart';
import '../../menus/copy_menu.dart';
import '../../menus/favorite_all.dart';
import '../../menus/go_to_menu.dart';
import '../../menus/menu_items.dart';
import '../../menus/menu_model.dart';
import '../../menus/menu_origin.dart';
import '../../playlist_common/playlist_labels.dart';
import '../dialogs/duplicate_playlist_dialog.dart';
import '../dialogs/edit_playlist_dialog.dart';
import '../dialogs/playlist_confirm_flows.dart';
import 'playlist_menu_actions.dart';
import 'playlist_menu_rows.dart';

/// Menu of a playlist (not Favorites) in the fixed group order.
///
/// [onOwnPage] hides "Go to playlist", Play and Shuffle (the page has them);
/// [pageRoute] is handed to the delete flow so the page leaves before the
/// playlist goes.
MenuSpec buildPlaylistMenu(
  PlaylistDetail detail,
  MenuEnv env, {
  required bool onOwnPage,
  required bool desktop,
  ModalRoute<Object?>? pageRoute,
}) {
  final l10n = env.l10n;
  final summary = detail.summary;
  final name = playlistDisplayName(l10n, summary);
  final playable = detail.playableIds;
  final duplicates = detail.duplicateCount;
  final missing = detail.unavailableCount;
  final hasRemote = detail.entries.any(
    (e) => e.available && e.info.status == TrackAvailability.remote,
  );

  final goResult = buildGoToRow(l10n, [
    if (!onOwnPage)
      GoDestination(
        kind: GoDestKind.playlist,
        name: name,
        action: MenuAction.go(LibraryLocations.playlist(summary.uid)),
      ),
  ]);
  final copyResult = buildCopyRow(l10n, [
    CopyField(kind: CopyFieldKind.playlistName, value: name),
  ]);

  final aiRow = askAiRow(
    env,
    l10n.playlistMenuAskAi,
    AskAiTarget.playlist(summary.uid, name),
    id: MenuItemId.playlistAskAi,
  );

  // Advanced: A3 Edit (Edit playlist · Duplicate · Export M3U) · A4 Remove / Delete.
  final advanced = <List<MenuItemSpec>>[
    [
      MenuItemSpec(
        MenuItemId.playlistEdit,
        icon: KIcons.edit,
        title: l10n.playlistMenuEdit,
        hint: l10n.playlistMenuEditHint,
        action: MenuAction.run((ctx) => showEditPlaylistDialog(ctx, summary)),
      ),
      MenuItemSpec(
        MenuItemId.playlistDuplicate,
        icon: KIcons.duplicate,
        title: l10n.playlistMenuDuplicate,
        subtitle: capPlaylistName(l10n.playlistCopyName(name)),
        action: MenuAction.run(
          (ctx) => showDuplicatePlaylistDialog(ctx, summary),
        ),
      ),
      ...playlistExportRows(detail, l10n, withRelative: true),
      if (aiRow.soon) aiRow,
    ],
    [
      if (duplicates > 0)
        MenuItemSpec(
          MenuItemId.playlistRemoveDuplicates,
          icon: KIcons.removeDuplicates,
          title: l10n.playlistMenuRemoveDuplicates,
          subtitle: l10n.playlistMenuRemoveDuplicatesHint(duplicates),
          action: MenuAction.run(
            (ctx) => removeDuplicateEntries(ctx, summary.uid),
          ),
        ),
      if (missing > 0) playlistRemoveMissingRow(detail, l10n),
      MenuItemSpec(
        MenuItemId.playlistDelete,
        icon: KIcons.delete,
        title: l10n.playlistMenuDelete,
        subtitle: l10n.playlistMenuDeleteHint,
        danger: true,
        action: MenuAction.run(
          (ctx) => deletePlaylistFlow(
            ctx,
            summary,
            pageRoute: onOwnPage ? pageRoute : null,
          ),
        ),
      ),
    ],
  ];

  final copyRequest = playlistCopyRequest(detail, l10n);
  final bar = collectionActionBar(
    ids: playable,
    favoriteClosesWhenOn: hasRemote,
    favoriteAddAction: MenuAction.run(
      (ctx) => addAllToFavoritesAndSay(
        ctx,
        (c, _) => c.read(playlistStoreProvider).addAllToFavorites(summary.uid),
      ),
    ),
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
      : [
          favoriteAllRow(
            l10n,
            id: MenuItemId.playlistFavoriteAll,
            enabled: playable.isNotEmpty,
            add: (c, _) =>
                c.read(playlistStoreProvider).addAllToFavorites(summary.uid),
          ),
          playlistCopyToRow(detail, l10n),
        ];
  final itemGroup = <MenuItemSpec>[if (!aiRow.soon) aiRow];
  final goCopyGroup = <MenuItemSpec>[?goResult.row, ?copyResult.row];

  final nonEmptyAdvanced = [
    for (final g in advanced)
      if (g.isNotEmpty) g,
  ];
  return MenuSpec(
    header: playlistMenuHeader(summary, l10n, desktop: desktop),
    groups: withAdvanced(
      [contextGroup, saveGroup, itemGroup, goCopyGroup],
      nonEmptyAdvanced,
      l10n.libraryMenuAdvanced,
    ),
    advanced: nonEmptyAdvanced,
    queueIds: playable,
    actionBar: bar,
    origin: MenuOrigin.playlist(summary.uid),
  );
}
