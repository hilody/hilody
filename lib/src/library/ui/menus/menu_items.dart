import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart' show BuildContext, IconData;
import 'package:hilody_ui/hilody_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../media/domain/play_context.dart';
import '../../../media/domain/track_id.dart';
import '../../../media/domain/track_info.dart';
import '../../domain/ask_ai_target.dart';
import '../../domain/membership/library_membership.dart';
import '../../domain/playlists/playlist_models.dart';
import '../edit/tag_editor.dart';
import '../membership/exclude_flow.dart';
import '../membership/membership_texts.dart';
import '../membership/remove_from_library_flow.dart';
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

MenuItemSpec songSelectRow(AppLocalizations l10n, TrackId id, bool selected) =>
    MenuItemSpec(
      MenuItemId.select,
      icon: selected ? KIcons.deselect : KIcons.select,
      title: selected ? l10n.libraryMenuDeselect : l10n.libraryMenuSelect,
      selected: selected,
      action: MenuAction.select(id, on: !selected),
    );

/// "Edit song info": dimmed with the reason for a song whose file is gone or
/// that is not in the Library.
MenuItemSpec editSongRow(
  AppLocalizations l10n,
  TrackInfo info, {
  required bool inLibrary,
}) {
  final reason = switch (info.status) {
    TrackAvailability.missing => l10n.libraryInfoMissingTitle,
    _ when !inLibrary => l10n.libraryMenuEditNotInLibrary,
    _ => null,
  };
  return MenuItemSpec(
    MenuItemId.edit,
    icon: KIcons.edit,
    title: l10n.libraryMenuEditSong,
    subtitle: reason,
    enabled: reason == null,
    action: MenuAction.run(
      (context) => openTagEditor(context, trackIds: [info.id]),
    ),
  );
}

MenuItemSpec showLyricsRow(AppLocalizations l10n, void Function() show) =>
    MenuItemSpec(
      MenuItemId.showLyrics,
      icon: KIcons.eye,
      title: l10n.lyricsShowAgain,
      action: MenuAction.run((_) async => show()),
    );

MenuItemSpec hideLyricsRow(
  AppLocalizations l10n,
  void Function(BuildContext context) hide,
) => MenuItemSpec(
  MenuItemId.hideLyrics,
  icon: KIcons.eyeOff,
  title: l10n.lyricsHideRow,
  action: MenuAction.run((context) async => hide(context)),
);

/// "Lyrics in Now Playing…" of Now Playing, with [current] as the place in use.
MenuItemSpec lyricsPlaceRow(
  AppLocalizations l10n,
  String current,
  void Function(BuildContext context) open,
) => MenuItemSpec(
  MenuItemId.lyricsPlace,
  icon: KIcons.textSize,
  title: l10n.lyricsPlaceRow,
  subtitle: current,
  action: MenuAction.run((context) async => open(context)),
);

/// "Lyrics source": opens the lyrics modal of the song over the open menu
/// through [open] with [label] as subtitle. Without [open] (no lyrics module)
/// it is a soon row at the same place.
MenuItemSpec lyricsSourceRow(
  AppLocalizations l10n,
  String? label,
  Future<bool> Function(BuildContext context)? open, {
  ValueListenable<String>? liveLabel,
}) => open == null
    ? soonRow(MenuItemId.lyrics, KIcons.lyrics, l10n.playbackLyricsSource)
    : MenuItemSpec(
        MenuItemId.lyrics,
        icon: KIcons.lyrics,
        title: l10n.playbackLyricsSource,
        subtitle: label,
        liveSubtitle: liveLabel,
        action: MenuAction.runOver(open),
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

/// "Ask AI ...": hands [target] to the chat through the env's entry. No row
/// while the app has no entry; dimmed when [enabled] is false (nothing to ask
/// about).
MenuItemSpec? askAiRow(
  MenuEnv env,
  String title,
  AskAiTarget target, {
  MenuItemId id = MenuItemId.ai,
  bool enabled = true,
}) {
  final entry = env.askAi;
  if (entry == null) return null;
  return MenuItemSpec(
    id,
    icon: KIcons.ai,
    title: title,
    subtitle: env.aiBlockedReason,
    enabled: enabled && env.aiBlockedReason == null,
    action: MenuAction.run((ctx) => entry.ask(ctx, target)),
  );
}

/// Adds the "Advanced" row (a group of its own) to [groups] when the sub-page
/// has anything in it, followed by optional Group 5 [tail] rows ("Bỏ khỏi chỗ
/// này", always last on root).
List<List<MenuItemSpec>> withAdvanced(
  List<List<MenuItemSpec>> groups,
  List<List<MenuItemSpec>> advanced,
  String title, {
  List<MenuItemSpec> tail = const [],
}) => [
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
  if (tail.isNotEmpty) tail,
];

/// Keep every slot when empty. A disabled tile overrides the playlist
/// action so the picker cannot open with an empty request.
({MenuActionBarSpec bar, List<MenuItemSpec> tileRows}) collectionActions(
  AppLocalizations l10n, {
  required List<TrackId> ids,
  bool favoriteOn = false,
  MenuAction? favoriteAddAction,
  String? favoriteDisabledReason,
  MenuAction? playlistAction,
}) {
  final playlistDisabledReason = ids.isEmpty ? l10n.libraryNothingToPlay : null;
  return (
    bar: MenuActionBarSpec(
      playNextDisabledReason: playlistDisabledReason,
      enqueueDisabledReason: playlistDisabledReason,
      kind: MenuBarKind.collection,
      queueIds: ids,
      favoriteIds: ids,
      favoriteOn: favoriteOn,
      favoriteToggle: favoriteAddAction == null
          ? null
          : (on) =>
                on ? MenuAction.favorite(ids, on: false) : favoriteAddAction,
      favoriteDisabledReason: playlistDisabledReason ?? favoriteDisabledReason,
      playlistAction: playlistAction,
    ),
    tileRows: [
      if (playlistDisabledReason != null)
        MenuItemSpec(
          MenuItemId.playlist,
          icon: KIcons.playlistAdd,
          title: l10n.libraryMenuAddToPlaylist,
          subtitle: playlistDisabledReason,
          enabled: false,
        ),
    ],
  );
}

/// Builds a 4-slot sticky collection action bar when [ids] is non-empty, or
/// null when the collection has no playable tracks.
MenuActionBarSpec? collectionActionBar({
  required List<TrackId> ids,
  bool favoriteOn = false,
  MenuAction? favoriteAddAction,
  String? favoriteDisabledReason,
  MenuAction? playlistAction,
}) {
  if (ids.isEmpty) return null;
  return MenuActionBarSpec(
    kind: MenuBarKind.collection,
    queueIds: ids,
    favoriteIds: ids,
    favoriteOn: favoriteOn,
    favoriteToggle: favoriteAddAction == null
        ? null
        : (on) => on ? MenuAction.favorite(ids, on: false) : favoriteAddAction,
    favoriteDisabledReason: favoriteDisabledReason,
    playlistAction: playlistAction,
  );
}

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

/// The "Advanced" removal rows for local-only, mixed, or online-only tracks:
///
/// - Neither (`kinds != null && local == 0 && remote == 0`): empty list (for
///   example a selection of only remote songs outside the library).
/// - Online-only (`local == 0 && remote > 0`): one live "Remove from library"
///   row with the online song count and no delete-files row.
/// - Mixed (`local > 0 && remote > 0`): live "Remove from library" with the
///   mixed subtitle running [excludeOrRemoveAndSay], plus the delete-files row
///   counting only the local files (`kinds.local`).
/// - Local-only (or [kinds] null): hide from the library (live when [hide] is
///   passed or when local-only [ids] are given, coming soon otherwise), plus
///   the delete-files row (still coming soon).
List<MenuItemSpec> removeRows(
  MenuEnv env,
  int count, {
  MenuAction? hide,
  SongKinds? kinds,
  List<TrackId> ids = const [],
  String? groupName,
}) {
  final l10n = env.l10n;
  final local = kinds?.local ?? count;
  final remote = kinds?.remote ?? 0;

  if (kinds != null && local == 0 && remote == 0) {
    return const [];
  }

  if (kinds != null && local == 0 && remote > 0 && ids.isNotEmpty) {
    return [
      MenuItemSpec(
        MenuItemId.libraryRemove,
        icon: KIcons.removeFromLibrary,
        title: l10n.libraryMenuRemoveFromLibrary,
        subtitle: onlineSongsSubtitle(l10n, remote),
        action: MenuAction.run(
          (ctx) => removeFromLibraryAndSay(ctx, ids, groupName: groupName),
        ),
      ),
    ];
  }

  if (kinds != null && local > 0 && remote > 0 && ids.isNotEmpty) {
    return [
      MenuItemSpec(
        MenuItemId.hide,
        icon: KIcons.hideFromLibrary,
        title: l10n.libraryMenuHide,
        subtitle: mixedHideSubtitle(l10n, local: local, remote: remote),
        action: MenuAction.run((ctx) => excludeOrRemoveAndSay(ctx, ids)),
      ),
      soonRow(
        MenuItemId.delete,
        KIcons.delete,
        env.trash ? l10n.libraryMenuMoveToTrash : l10n.libraryMenuDeleteFiles,
        subtitle: l10n.libraryMenuFileCount(local),
        danger: true,
      ),
    ];
  }

  final localHide =
      hide ??
      (kinds != null && local > 0 && remote == 0 && ids.isNotEmpty
          ? MenuAction.run((ctx) => excludeAndSay(ctx, ids))
          : null);
  return [
    if (localHide != null)
      MenuItemSpec(
        MenuItemId.hide,
        icon: KIcons.hideFromLibrary,
        title: l10n.libraryMenuHide,
        subtitle: l10n.libraryMenuHideNote,
        action: localHide,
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
      subtitle: l10n.libraryMenuFileCount(local),
      danger: true,
    ),
  ];
}
