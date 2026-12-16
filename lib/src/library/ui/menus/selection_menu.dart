import 'package:hilody_ui/hilody_ui.dart';

import '../../../media/domain/play_context.dart';
import '../../../media/domain/track_art.dart';
import '../../../media/domain/track_id.dart';
import '../../domain/ask_ai_target.dart';
import '../../domain/membership/library_membership.dart';
import '../browse/library_labels.dart';
import '../membership/exclude_flow.dart';
import 'menu_items.dart';
import 'menu_model.dart';

/// The menu of the selection panel's ⋮: [ids] in selection order.
class SelectionMenuData {
  const SelectionMenuData({
    required this.ids,
    required this.durationMs,
    required this.allFavorite,
    this.kinds,
  });

  final List<TrackId> ids;
  final int durationMs;

  /// Every selected track is a favourite: the row removes them.
  final bool allFavorite;

  /// Local vs remote track counts in the selection; null when not loaded.
  final SongKinds? kinds;
}

/// Menu of the selected songs. Play all, edit and add-to-playlist are on the
/// panel itself.
MenuSpec buildSelectionMenu(SelectionMenuData data, MenuEnv env) {
  final l10n = env.l10n;
  final count = data.ids.length;
  final hide =
      data.ids.isNotEmpty &&
          data.kinds != null &&
          data.kinds!.remote == 0 &&
          data.kinds!.local > 0
      ? MenuAction.run((ctx) => excludeAndSay(ctx, data.ids))
      : null;
  final advanced = [removeRows(env, count, hide: hide)];
  return MenuSpec(
    header: MenuHeader(
      image: MenuImage.tile,
      title: l10n.libraryMenuSelectionTitle(count),
      subtitle: formatTotalDuration(l10n, data.durationMs),
      art: TrackArt.local(coverKey: null, seed: 'selection'),
      tileIcon: KIcons.multiSelect,
    ),
    groups: withAdvanced(
      [
        [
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
          MenuItemSpec(
            MenuItemId.favorite,
            icon: data.allFavorite ? KIcons.heartFilled : KIcons.heart,
            title: data.allFavorite
                ? l10n.libraryFavoriteRemove
                : l10n.libraryFavoriteAdd,
            action: MenuAction.favorite(data.ids, on: !data.allFavorite),
            enabled: count > 0,
          ),
          askAiRow(
            env,
            l10n.libraryMenuAskAiSongs,
            AskAiTarget.songs(
              askAiTracksOfIds([for (final id in data.ids) id.value]),
              total: count,
            ),
            enabled: count > 0,
          ),
        ],
      ],
      advanced,
      l10n.libraryMenuAdvanced,
    ),
    advanced: advanced,
    queueIds: data.ids,
  );
}
