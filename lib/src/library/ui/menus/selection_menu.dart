import 'package:hilody_ui/hilody_ui.dart';

import '../../../media/domain/play_context.dart';
import '../../../media/domain/track_id.dart';
import '../../domain/ask_ai_target.dart';
import '../../domain/membership/library_membership.dart';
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
  });

  final List<TrackId> ids;
  final int durationMs;

  /// Every selected track is a favourite: the toggle removes them.
  final bool allFavorite;

  /// Local vs remote track counts in the selection; null when not loaded.
  final SongKinds? kinds;

  /// Track titles in selection order, loaded for the header preview.
  final List<String> titles;
}

/// Menu of the selected songs in the fixed group order.
///
/// No "Go to" and no "Copy" row (0 copyable fields). The 4-slot action bar
/// keeps Playlist in place, dimmed with "In the selection bar".
MenuSpec buildSelectionMenu(SelectionMenuData data, MenuEnv env) {
  final l10n = env.l10n;
  final count = data.ids.length;
  final hasRemote = (data.kinds?.remote ?? 0) > 0;
  final aiRow = askAiRow(
    env,
    l10n.libraryMenuAskAiSongs,
    AskAiTarget.songs(
      askAiTracksOfIds([for (final id in data.ids) id.value]),
      total: count,
    ),
    enabled: count > 0,
  );
  final remove = removeRows(env, count, kinds: data.kinds, ids: data.ids);
  final advanced = <List<MenuItemSpec>>[
    if (aiRow.soon) [aiRow],
    if (remove.isNotEmpty) remove,
  ];
  final bar = collectionActionBar(
    ids: data.ids,
    favoriteOn: data.allFavorite,
    playlistDisabledReason: l10n.libraryMenuBarInSelectionBar,
  );

  // Root groups: 1 Context (Shuffle) · 2 Save (only without bar) · 3 This item (Ask AI) · 4 Advanced.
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
  final saveGroup = bar != null
      ? const <MenuItemSpec>[]
      : [
          MenuItemSpec(
            MenuItemId.favorite,
            icon: data.allFavorite ? KIcons.heartFilled : KIcons.heart,
            title: data.allFavorite
                ? l10n.libraryFavoriteRemove
                : l10n.libraryFavoriteAdd,
            action: MenuAction.favorite(data.ids, on: !data.allFavorite),
            enabled: count > 0,
          ),
        ];
  final itemGroup = <MenuItemSpec>[if (!aiRow.soon) aiRow];

  return MenuSpec(
    header: MenuHeader(
      image: MenuImage.tile,
      title: l10n.libraryMenuSelectionTitle(count),
      subtitle: formatTotalDuration(l10n, data.durationMs),
      note: '',
      noteTitles: data.titles,
      noteTotal: count,
      noteExcludeSemantics: true,
      // Theme secondaryContainer tile (no unrelated pastel color).
      tileIcon: KIcons.multiSelect,
    ),
    groups: withAdvanced(
      [contextGroup, saveGroup, itemGroup],
      advanced,
      l10n.libraryMenuAdvanced,
    ),
    advanced: advanced,
    queueIds: data.ids,
    actionBar: bar,
    favoriteClosesWhenOn: hasRemote,
  );
}
