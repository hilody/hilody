import 'package:flutter/widgets.dart' show BuildContext, IconData;
import 'package:hilody_ui/hilody_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../media/domain/play_context.dart';
import '../../../media/domain/track_id.dart';
import '../../domain/ask_ai_target.dart';
import '../../domain/playlists/playlist_models.dart';
import 'favorite_all.dart';
import 'menu_model.dart';

/// A row that is not built yet: dimmed, labelled "coming soon", inert.
MenuItemSpec soonRow(
  MenuItemId id,
  IconData icon,
  String title, {
  String? subtitle,
  bool danger = false,
}) => MenuItemSpec(
  id,
  icon: icon,
  title: title,
  subtitle: subtitle,
  soon: true,
  danger: danger,
);

MenuItemSpec showLyricsRow(AppLocalizations l10n, void Function() show) =>
    MenuItemSpec(
      MenuItemId.showLyrics,
      icon: KIcons.eye,
      title: l10n.lyricsShowAgain,
      action: MenuAction.run((_) async => show()),
    );

/// "Lyrics source": opens the lyrics modal of the song through [open] with
/// [label] as subtitle. Without [open] (no lyrics module) it is a soon row at
/// the same place.
MenuItemSpec lyricsSourceRow(
  AppLocalizations l10n,
  String? label,
  Future<void> Function(BuildContext context)? open,
) => open == null
    ? soonRow(MenuItemId.lyrics, KIcons.lyrics, l10n.playbackLyricsSource)
    : MenuItemSpec(
        MenuItemId.lyrics,
        icon: KIcons.lyrics,
        title: l10n.playbackLyricsSource,
        subtitle: label,
        action: MenuAction.run(open),
      );

/// "Add to playlist...": opens the picker for [ids], listed as coming from
/// [sourceLabel]; [excludePlaylistUid] is the playlist the tracks are shown
/// in, which the picker leaves out. Disabled without tracks.
MenuItemSpec addToPlaylistRow(
  AppLocalizations l10n,
  List<TrackId> ids,
  String sourceLabel, {
  String? excludePlaylistUid,
}) => MenuItemSpec(
  MenuItemId.playlist,
  icon: KIcons.playlistAdd,
  title: l10n.libraryMenuAddToPlaylist,
  action: MenuAction.addToPlaylist(
    AddToPlaylistRequest(
      tracks: ids,
      sourceLabel: sourceLabel,
      excludePlaylistUid: excludePlaylistUid,
    ),
  ),
  enabled: ids.isNotEmpty,
);

/// "Ask AI ...": hands [target] to the chat through the env's entry. A soon
/// row (dimmed, inert) while the app has no entry; dimmed but not "soon" when
/// [enabled] is false (nothing to ask about).
MenuItemSpec askAiRow(
  MenuEnv env,
  String title,
  AskAiTarget target, {
  MenuItemId id = MenuItemId.ai,
  bool enabled = true,
}) {
  final entry = env.askAi;
  if (entry == null) {
    return soonRow(id, KIcons.ai, title);
  }
  return MenuItemSpec(
    id,
    icon: KIcons.ai,
    title: title,
    enabled: enabled,
    action: MenuAction.run((ctx) => entry.ask(ctx, target)),
  );
}

/// Adds the "Advanced" row (a group of its own, last) to [groups] when the
/// sub-page has anything in it.
List<List<MenuItemSpec>> withAdvanced(
  List<List<MenuItemSpec>> groups,
  List<List<MenuItemSpec>> advanced,
  String title,
) => [
  for (final g in groups)
    if (g.isNotEmpty) g,
  if (advanced.any((g) => g.isNotEmpty))
    [
      MenuItemSpec(
        MenuItemId.advanced,
        icon: KIcons.advanced,
        title: title,
        page: advancedPageKey,
      ),
    ],
];

/// "Play" and "Shuffle" of a set of tracks; none on the item's own page,
/// where the page has the buttons.
List<MenuItemSpec> playRows(
  AppLocalizations l10n,
  List<TrackId> ids,
  PlayContext context, {
  required bool own,
  String? playSubtitle,
}) => [
  if (!own) ...[
    MenuItemSpec(
      MenuItemId.play,
      icon: KIcons.play,
      title: l10n.libraryPlay,
      subtitle: playSubtitle,
      action: MenuAction.play(ids, shuffle: false, context: context),
      enabled: ids.isNotEmpty,
    ),
    MenuItemSpec(
      MenuItemId.shuffle,
      icon: KIcons.shuffle,
      title: l10n.libraryShuffle,
      action: MenuAction.play(ids, shuffle: true, context: context),
      enabled: ids.isNotEmpty,
    ),
  ],
];

/// The "Add all to favorites" row. [add] gets the container and returns the
/// result (null: it already said why). The playlist and saved queue menus pass
/// [MenuItemId.playlistFavoriteAll].
MenuItemSpec favoriteAllRow(
  AppLocalizations l10n, {
  required bool enabled,
  required FavoriteAdd add,
  MenuItemId id = MenuItemId.favorite,
}) => MenuItemSpec(
  id,
  icon: KIcons.heart,
  title: l10n.libraryMenuFavoriteAll,
  enabled: enabled,
  action: MenuAction.run((ctx) => addAllToFavoritesAndSay(ctx, add)),
);

/// The two "Advanced" rows: hide from the library (live when [hide] is passed,
/// coming soon otherwise), and delete the files ([count] of them; the Trash on
/// desktop, still coming soon).
List<MenuItemSpec> removeRows(MenuEnv env, int count, {MenuAction? hide}) {
  final l10n = env.l10n;
  return [
    if (hide != null)
      MenuItemSpec(
        MenuItemId.hide,
        icon: KIcons.hideFromLibrary,
        title: l10n.libraryMenuHide,
        subtitle: l10n.libraryMenuHideNote,
        action: hide,
      )
    else
      soonRow(
        MenuItemId.hide,
        KIcons.hideFromLibrary,
        l10n.libraryMenuHide,
        subtitle: l10n.libraryMenuHideNote,
      ),
    soonRow(
      MenuItemId.delete,
      KIcons.delete,
      env.trash ? l10n.libraryMenuMoveToTrash : l10n.libraryMenuDeleteFiles,
      subtitle: l10n.libraryMenuFileCount(count),
      danger: true,
    ),
  ];
}
