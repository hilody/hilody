import 'package:flutter/widgets.dart' show BuildContext, Navigator;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';

import '../../../../l10n/gen/app_localizations.dart';
// reuse-ok: ui-no-data: appDatabaseProvider, passed on for the selected ids
import '../../../database/state/database_providers.dart';
import '../../../media/domain/play_context.dart';
import '../../../media/domain/track_art.dart';
import '../../../media/domain/track_id.dart';
import '../../domain/ask_ai_target.dart';
import '../../domain/membership/library_membership.dart';
import '../../domain/playlists/playlist_models.dart';
import '../../state/browse/selection_providers.dart';
import '../browse/library_labels.dart';
import '../edit/tag_editor.dart';
import 'menu_action_runner.dart';
import 'menu_layout.dart';
import 'menu_items.dart';
import 'menu_model.dart';

/// The menu of selected songs: [ids] in selection order.
class SelectionMenuData {
  const SelectionMenuData({
    required this.ids,
    required this.durationMs,
    required this.allFavorite,
    this.canEdit = true,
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
  final bool canEdit;

  /// Local vs remote track counts in the selection; null when not loaded.
  final SongKinds? kinds;

  /// Track titles in selection order, loaded for the header preview.
  final List<String> titles;

  /// Pictures of the first selected tracks, in selection order (at most 4).
  final List<TrackArt> covers;

  /// Rows of the extension for the selection, in the save group.
  final List<MenuItemSpec> keep;
}

/// Recheck the current selection before playing in panel order.
Future<void> playSelection(BuildContext context) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final l10n = AppLocalizations.of(context);
  final selection = container.read(librarySelectionProvider.notifier);
  var ids = container.read(librarySelectionProvider).ids;
  try {
    final measured = await container.read(selectionDurationReaderProvider)(
      container.read(appDatabaseProvider),
      ids,
    );
    if (measured.absent.isNotEmpty) {
      selection.removeAll(measured.absent);
      final gone = measured.absent.toSet();
      ids = [
        for (final id in ids)
          if (!gone.contains(id)) id,
      ];
    }
  } on Object catch (e, s) {
    Logger('library.selection').warning('checking the selection failed', e, s);
  }
  if (!context.mounted) return;
  if (ids.isEmpty) {
    showAppSnackBar(context, l10n.librarySelectionGone);
    return;
  }

  final root = Navigator.of(context, rootNavigator: true).context;
  await MenuActionRunner(container, root).run(
    MenuAction.play(
      ids,
      shuffle: false,
      context: PlayContext(
        PlayContextKind.selection,
        label: l10n.librarySongCount(ids.length),
      ),
    ),
  );
}

Future<void> editSelection(BuildContext context) async {
  final container = ProviderScope.containerOf(context, listen: false);
  await openTagEditor(
    context,
    trackIds: container.read(librarySelectionProvider).ids,
  );
}

/// Menu of the selected songs in the fixed group order.
///
/// No "Go to" and no "Copy" row (0 copyable fields). The footer's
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
  final editable = count > 0 && data.canEdit;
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
      MenuItemId.play,
      icon: KIcons.play,
      title: l10n.libraryPlay,
      enabled: count > 0,
      action: MenuAction.run(playSelection),
    ),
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
  final itemGroup = <MenuItemSpec>[
    ?aiRow,
    MenuItemSpec(
      MenuItemId.edit,
      icon: KIcons.edit,
      title: l10n.libraryPanelEdit,
      subtitle: editable ? l10n.librarySongCount(count) : l10n.tagEditNothing,
      enabled: editable,
      action: MenuAction.run(editSelection),
    ),
  ];

  final spec = MenuSpec(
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
    groups: [contextGroup, data.keep, itemGroup, remove],
    queueIds: data.ids,
    actionBar: bar,
    tileRows: tileRows,
    favoriteClosesWhenOn: hasRemote,
  );
  return placeMenu(spec, MenuKind.selection);
}
