import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../media/domain/track_art.dart';
import '../../../media/domain/track_id.dart';
import '../../../media/domain/track_playable.dart';
import '../../domain/history/history_models.dart';
import '../../domain/history/history_ranges.dart';
import '../../domain/playlists/playlist_models.dart';
import '../../state/history/history_actions.dart';
import '../history/history_export_rows.dart';
import '../menus/favorite_all.dart';
import '../menus/menu_items.dart';
import '../menus/menu_model.dart';
import '../menus/open_menu.dart';
import 'most_played_labels.dart';

/// Plays [entries] in rank order (shuffled when [shuffle]), songs that cannot
/// play left out, and says so when nothing played. [context] belongs to a
/// page or the root navigator (a menu action's), so the toast outlives the
/// menu.
Future<void> playMostPlayedOrToast(
  BuildContext context,
  List<TopEntry> entries, {
  bool shuffle = false,
}) async {
  final l10n = AppLocalizations.of(context);
  final actions = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(historyActionsProvider);
  final ok = await actions.playTop(
    entries,
    shuffle: shuffle,
    label: l10n.libraryNavMostPlayed,
  );
  if (!ok && context.mounted) {
    showAppSnackBar(context, l10n.historyMostPlayedPlayFailed);
  }
}

/// Opens the ⋮ menu of the Most played page (sheet on mobile, dropdown on
/// desktop) for the list as it is now: [entries] in rank order, [range] and
/// [today] to name it. [stale] (the list is reloading) dims every row.
Future<void> openMostPlayedMenu(
  BuildContext context, {
  required MostPlayed data,
  required MostPlayedRange range,
  required DateTime today,
  required bool stale,
  bool viaKeyboard = false,
}) => openMenu(
  context,
  (container, env) async => buildMostPlayedMenu(
    env.l10n,
    data: data,
    range: range,
    today: today,
    stale: stale,
  ),
  viaKeyboard: viaKeyboard,
);

/// The page menu: play by rank, shuffle, add to a playlist (named after the
/// range), add all to Favorites, export as M3U: one group, as drawn. Every row
/// waits while the list reloads ([stale]); all but export stay dim for a list
/// with nothing to play.
MenuSpec buildMostPlayedMenu(
  AppLocalizations l10n, {
  required MostPlayed data,
  required MostPlayedRange range,
  required DateTime today,
  required bool stale,
}) {
  final queue = PlayableQueue(data.entries.map((e) => e.track));
  final enabled = !stale && queue.ids.isNotEmpty;
  final exportEnabled = !stale && data.entries.isNotEmpty;
  final name = mostPlayedListName(l10n, range, today);
  return MenuSpec(
    header: MenuHeader(
      image: MenuImage.tile,
      tileIcon: KIcons.mostPlayed,
      art: TrackArt.local(coverKey: null, seed: 'most-played'),
      title: l10n.libraryNavMostPlayed,
      subtitle: mostPlayedRangeLine(l10n, range, today).split(' · ').first,
      note: mostPlayedRangeLine(l10n, range, today).contains(' · ')
          ? mostPlayedRangeLine(
              l10n,
              range,
              today,
            ).split(' · ').skip(1).join(' · ')
          : '',
    ),
    groups: [
      [
        MenuItemSpec(
          MenuItemId.play,
          icon: KIcons.play,
          title: l10n.historyMostPlayedMenuPlay,
          enabled: enabled,
          action: MenuAction.run(
            (ctx) => playMostPlayedOrToast(ctx, data.entries),
          ),
        ),
        MenuItemSpec(
          MenuItemId.shuffle,
          icon: KIcons.shuffle,
          title: l10n.libraryShuffle,
          enabled: enabled,
          action: MenuAction.run(
            (ctx) => playMostPlayedOrToast(ctx, data.entries, shuffle: true),
          ),
        ),
        MenuItemSpec(
          MenuItemId.playlist,
          icon: KIcons.playlistAdd,
          title: l10n.libraryMenuAddToPlaylist,
          enabled: enabled,
          action: MenuAction.addToPlaylist(
            AddToPlaylistRequest(tracks: queue.ids, sourceLabel: name),
          ),
        ),
        favoriteAllRow(
          l10n,
          enabled: enabled,
          add: (c, _) => addTracksToFavorites(c, queue.ids),
        ),
        trackListExportRow(
          l10n,
          name: name,
          fallback: l10n.libraryNavMostPlayed,
          // Rows whose file is gone keep their old path, as in a playlist.
          enabled: exportEnabled,
          tracks: () async => mostPlayedExportTracks(data.entries),
        ),
      ],
    ],
  );
}

/// The songs of [entries] by rank, for the M3U export: songs whose file is
/// gone included (an M3U keeps their old path).
List<TrackId> mostPlayedExportTracks(List<TopEntry> entries) => [
  for (final e in ([...entries]..sort((a, b) => a.rank.compareTo(b.rank))))
    e.track.id,
];
