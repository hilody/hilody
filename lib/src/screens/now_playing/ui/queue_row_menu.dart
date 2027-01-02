import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/state/browse/selection_providers.dart';
import '../../../library/ui/menus/menu_layout.dart';
import '../../../library/ui/menus/menu_model.dart';
import '../../../library/ui/menus/open_menu.dart';
import '../../../media/domain/remote_sources.dart';
import '../../../media/domain/track_info.dart';
import '../../../playback/state/playback_data_providers.dart';
import '../../../playback/domain/queue_state.dart';
import '../../../playback/state/playback_providers.dart';
import '../../../playback/ui/queue/queue_remove_action.dart';
import '../../../playback/ui/track_block.dart';
import '../../../plugins/state/remote_sources_provider.dart';
import '../state/queue_selection.dart';
import 'queue_host.dart';

final _log = Logger('QueueRowMenu');

/// Removal leads the queue menu. Play and Move up next are tiles, and
/// Select acts on queue entries.
///
/// Every queue action checks the entry is still queued (else a toast). A song
/// that is not in the library ([info] null) shows the "not in your library"
/// toast. [beforeNavigate] closes what covers the library before a "Go to"
/// row opens its page. Never throws: failures are logged and toasted by the
/// menu.
void openQueueRowMenu(
  BuildContext context,
  QueueItem item,
  TrackInfo? info, {
  required QueueHost host,
  VoidCallback? beforeNavigate,
  VoidCallback? onEmptied,
  bool viaKeyboard = false,
}) {
  final l10n = AppLocalizations.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  final root = Navigator.of(context, rootNavigator: true).context;
  if (info == null) {
    showAppSnackBar(root, l10n.libraryNotFoundMessage);
    return;
  }
  final controller = container.read(playerControllerProvider);

  // Runs [act] unless the entry left the queue meanwhile.
  Future<void> Function(BuildContext) guarded(Future<void> Function() act) =>
      (_) async {
        if (controller.queueState.indexOfEntry(item.entryId) < 0) {
          if (root.mounted) showAppSnackBar(root, l10n.playbackQueueStale);
          return;
        }
        await act();
      };

  // A song whose source is removed or locked cannot start: playing it or
  // playing it next would only skip it. A local song has no source to read.
  final source = info.remote == null
      ? null
      : trackSourceOf(container.read(remoteSourcesProvider), info);
  final block =
      source?.state == TrackSourceState.locked &&
          container.read(playsLockedCopyProvider(info.id.value))
      ? null
      : trackBlockOf(l10n, info, source);
  final playable = block == null;
  final selected = container.read(isSelectedProvider(item.trackId));
  final initialQueue = controller.queueState;
  final initialIndex = initialQueue.indexOfEntry(item.entryId);
  final initialCurrent = initialQueue.current;
  final alreadyPlaying =
      initialCurrent != null && initialIndex == initialCurrent;
  final alreadyNext =
      initialCurrent != null && initialIndex == initialCurrent + 1;
  final canMoveUpNext = playable && !alreadyPlaying && !alreadyNext;
  final moveUpNextReason = block != null
      ? block.message
      : alreadyPlaying
      ? l10n.playbackNowPlaying
      : alreadyNext
      ? l10n.playbackRowAlreadyNext
      : null;
  unawaited(
    openSongMenu(
      context,
      info,
      viaKeyboard: viaKeyboard,
      beforeNavigate: beforeNavigate,
      kind: MenuKind.queueSong,
      queueEntryId: item.entryId,
      leadingGroup: [
        MenuItemSpec(
          MenuItemId.playThis,
          icon: KIcons.play,
          title: l10n.playbackRowPlay,
          subtitle: block?.message,
          enabled: playable,
          action: MenuAction.run(
            guarded(() async => controller.playEntry(item.entryId)),
          ),
        ),
        MenuItemSpec(
          MenuItemId.playNext,
          icon: KIcons.playlistPlay,
          title: l10n.playbackRowMoveUpNext,
          subtitle: moveUpNextReason,
          enabled: canMoveUpNext,
          action: MenuAction.run(
            guarded(() async {
              final q = controller.queueState;
              final from = q.indexOfEntry(item.entryId);
              final current = q.current;
              if (current != null && (from == current || from == current + 1)) {
                return;
              }
              final toIndex = current == null
                  ? 0
                  : from < current
                  ? current
                  : current + 1;
              if (toIndex == from) return;
              try {
                await controller.move(item.entryId, toIndex);
              } on Object catch (e, st) {
                _log.warning('could not move up next: $e', e, st);
                if (root.mounted) {
                  showAppSnackBar(root, l10n.libraryMenuQueueFailed);
                }
                return;
              }
              if (root.mounted) {
                showAppSnackBar(root, l10n.libraryMenuPlayingNext);
              }
            }),
          ),
        ),
      ],
      selectReplacement: MenuItemSpec(
        MenuItemId.select,
        icon: selected ? KIcons.deselect : KIcons.select,
        title: selected ? l10n.libraryMenuDeselect : l10n.libraryMenuSelect,
        action: MenuAction.run(
          guarded(
            () async =>
                container.read(queueSelectionProvider.notifier).toggle(item),
          ),
        ),
      ),
      tailGroup: [
        MenuItemSpec(
          MenuItemId.removeFromQueue,
          icon: KIcons.remove,
          title: l10n.playbackRemoveFromQueue,
          shortcut: host == QueueHost.panel ? 'Delete' : null,
          action: MenuAction.run(
            guarded(
              () async => removeQueueEntries(
                root,
                controller,
                {item.entryId},
                title: info.title,
                onEmptied: onEmptied,
              ),
            ),
          ),
        ),
      ],
    ),
  );
}
