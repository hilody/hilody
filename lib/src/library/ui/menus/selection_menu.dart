import 'package:hilody_ui/hilody_ui.dart';

import '../../../media/domain/play_context.dart';
import '../../../media/domain/track_art.dart';
import '../../../media/domain/track_id.dart';
import '../../domain/ask_ai_target.dart';
import '../../domain/membership/library_membership.dart';
import '../../domain/playlists/playlist_models.dart';
import '../browse/library_labels.dart';
import 'menu_items.dart';
import 'menu_model.dart';

/// The menu of the selection panel's ⋮: [ids] in selection order.
class SelectionMenuData {
  const SelectionMenuData({
    required this.ids,
    required this.durationMs,
    required this.allFavorite,
    this.kinds,
    this.titles = const [],
    this.covers = const [],
    this.keep = const [],
    this.aiIds,
  });

  final List<TrackId> ids;

  /// What "Ask AI" carries when some of [ids] may not reach it; null = all.
  final List<TrackId>? aiIds;
  final int durationMs;

  /// Every selected track is a favourite: the toggle removes them.
  final bool allFavorite;

  /// Local vs remote track counts in the selection; null when not loaded.
  final SongKinds? kinds;

  /// Track titles in selection order, loaded for the header preview.
  final List<String> titles;

  /// Pictures of the first selected tracks, in selection order (at most 4).
  final List<TrackArt> covers;

  /// Rows of the extension for the selection, in the save group.
  final List<MenuItemSpec> keep;
}

/// Menu of the selected songs in the fixed group order.
///
/// No "Go to" and no "Copy" row (0 copyable fields). The 4-slot action bar's
/// Playlist opens the picker over the menu and ends the selection once songs
/// were added.
MenuSpec buildSelectionMenu(SelectionMenuData data, MenuEnv env) {
  final l10n = env.l10n;
  final count = data.ids.length;
  final hasRemote = (data.kinds?.remote ?? 0) > 0;
  final aiIds = data.aiIds ?? data.ids;
  final aiRow = askAiRow(
    env,
    l10n.libraryMenuAskAiSongs,
    AskAiTarget.songs(
      askAiTracksOfIds([for (final id in aiIds) id.value]),
      total: aiIds.length,
    ),
    enabled: count > 0,
  );
  final remove = removeRows(env, count, kinds: data.kinds, ids: data.ids);
  final advanced = <List<MenuItemSpec>>[if (remove.isNotEmpty) remove];
  final (:bar, :tileRows) = collectionActionBar(
    l10n,
    ids: data.ids,
    favoriteOn: data.allFavorite,
    playlistAction: MenuAction.addToPlaylist(
      AddToPlaylistRequest(
        tracks: data.ids,
        sourceLabel: '',
        fromSelection: true,
      ),
    ),
  );

  final contextGroup = <MenuItemSpec>[
    MenuItemSpec(
      MenuItemId.shuffle,
      icon: KIcons.shuffle,
      title: l10n.libraryShuffle,
      action: MenuAction.play(
        data.ids,
        shuffle: true,
        context: PlayContext(
          PlayContextKind.selection,
          label: l10n.librarySongCount(count),
        ),
      ),
      enabled: count > 0,
    ),
  ];
  final itemGroup = <MenuItemSpec>[?aiRow];

  return MenuSpec(
    header: MenuHeader(
      image: MenuImage.tile,
      title: l10n.libraryMenuSelectionTitle(count),
      subtitle: formatTotalDuration(l10n, data.durationMs),
      note: '',
      noteNames: (titles: data.titles, total: count),
      autoCovers: data.covers,
      // Without covers: a theme secondaryContainer tile (no unrelated pastel
      // color).
      tileIcon: KIcons.multiSelect,
    ),
    groups: withAdvanced(
      [contextGroup, data.keep, itemGroup],
      advanced,
      l10n.libraryMenuAdvanced,
    ),
    advanced: advanced,
    queueIds: data.ids,
    actionBar: bar,
    tileRows: tileRows,
    favoriteClosesWhenOn: hasRemote,
  );
}
