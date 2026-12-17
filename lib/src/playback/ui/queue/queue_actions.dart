import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/cleanup_kind.dart';
import '../../domain/queue_cleanup.dart';
import '../../domain/queue_state.dart';
import '../../state/playback_providers.dart';
import '../../state/queue_view_provider.dart';
import 'queue_remove_action.dart';

/// The queue's icon-only action buttons: Shuffle, Add tracks (soon), Clean up
/// and, unless the host places it elsewhere, Save as playlist.
///
/// [onSave] is what Save does: the host supplies it (`playback/` does not know
/// the playlists); without it the button is dimmed "Coming soon".
/// [menuUp]: the clean-up dropdown opens upward (mobile floating pill); desktop
/// opens it downward.
/// [buttonPadding]: optional padding forwarded to each pill action button; null
/// keeps [KIconButton]'s default.
class QueueActions extends StatelessWidget {
  const QueueActions({
    super.key,
    this.menuUp = false,
    this.includeSave = true,
    this.gap = 0,
    this.buttonPadding,
    this.onSave,
  });

  final bool menuUp;
  final bool includeSave;
  final VoidCallback? onSave;

  /// Space between two buttons (the panel head keeps 8 dp between targets).
  final double gap;

  /// Padding for the action buttons; null keeps [KIconButton]'s default.
  final EdgeInsets? buttonPadding;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: gap,
      children: [
        QueueShuffleButton(padding: buttonPadding),
        QueueSoonButton.add(padding: buttonPadding),
        QueueCleanupButton(menuUp: menuUp, padding: buttonPadding),
        if (includeSave) QueueSaveButton(onSave: onSave),
      ],
    );
  }
}

KIconButton _queueActionButton({
  required IconData icon,
  required String tooltip,
  required VoidCallback? onPressed,
  EdgeInsets? padding,
}) => padding == null
    ? KIconButton(icon: icon, tooltip: tooltip, onPressed: onPressed)
    : KIconButton(
        icon: icon,
        tooltip: tooltip,
        padding: padding,
        onPressed: onPressed,
      );

/// Shuffles the upcoming tracks and turns shuffle on.
class QueueShuffleButton extends ConsumerWidget {
  const QueueShuffleButton({super.key, this.padding});

  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) => _queueActionButton(
    icon: KIcons.shuffle,
    tooltip: AppLocalizations.of(context).playbackShuffle,
    padding: padding,
    onPressed: () => ref.read(playerControllerProvider).reshuffleUpcoming(),
  );
}

/// Save the queue as a playlist. Enabled while the queue has a track and the
/// host gave an [onSave]; without it, dimmed with "Coming soon".
class QueueSaveButton extends ConsumerWidget {
  const QueueSaveButton({super.key, this.onSave});

  final VoidCallback? onSave;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final filled = ref.watch(
      queueViewProvider.select((v) => (v.value?.length ?? 0) > 0),
    );
    final label = l10n.playbackQueueSavePlaylist;
    return KIconButton(
      icon: KIcons.playlistAdd,
      tooltip: onSave == null ? '$label · ${l10n.appComingSoon}' : label,
      onPressed: filled ? onSave : null,
    );
  }
}

/// Add tracks to the queue: not built yet, dimmed, "Soon" in the tooltip.
class QueueSoonButton extends StatelessWidget {
  const QueueSoonButton.add({super.key, this.padding});

  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return _queueActionButton(
      icon: KIcons.libraryAdd,
      tooltip: '${l10n.playbackQueueAddTracks} · ${l10n.appComingSoon}',
      padding: padding,
      onPressed: null,
    );
  }
}

/// "Remove from queue" dropdown with four choices and the number each
/// removes; a choice that removes nothing is dimmed. The current track is
/// never removed.
class QueueCleanupButton extends ConsumerStatefulWidget {
  const QueueCleanupButton({super.key, this.menuUp = false, this.padding});

  final bool menuUp;
  final EdgeInsets? padding;

  @override
  ConsumerState<QueueCleanupButton> createState() => _QueueCleanupButtonState();
}

class _QueueCleanupButtonState extends ConsumerState<QueueCleanupButton> {
  final _menu = MenuController();
  CleanupCounts? _counts;

  /// Counts are worked out when the menu opens, not on every queue change.
  void _measure() {
    final view = ref.read(queueViewProvider).value;
    if (view == null) return;
    setState(() {
      _counts = cleanupCounts(
        QueueState(items: view.items, current: view.current),
      );
    });
  }

  void _toggle() {
    if (_menu.isOpen) {
      _menu.close();
      return;
    }
    _measure();
    _menu.open();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    // Keeps the queue view subscribed, so it has a value when the menu opens.
    ref.watch(queueViewProvider.select((v) => v.hasValue));
    final counts = _counts;
    Widget item(IconData icon, String label, CleanupKind kind, int? n) {
      final count = n ?? 0;
      return SelectionRow.action(
        dense: true,
        leading: Icon(icon, size: KIconSize.sm),
        title: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text('$count'),
        enabled: count > 0,
        onTap: count > 0
            ? () {
                _menu.close();
                unawaited(
                  cleanupQueue(
                    context,
                    ref.read(playerControllerProvider),
                    kind,
                  ),
                );
              }
            : null,
      );
    }

    return KEdgeInsetMenu(
      controller: _menu,
      color: scheme.surfaceContainerHighest,
      above: widget.menuUp,
      menu: KMenuWidth(
        child: Padding(
          padding: const EdgeInsets.all(KSpace.x2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: KSpace.x3,
                  vertical: KSpace.x2,
                ),
                child: Text(
                  l10n.playbackQueueCleanupTitle,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              item(
                KIcons.removeDuplicates,
                l10n.playbackCleanupDuplicates,
                CleanupKind.duplicates,
                counts?.duplicates,
              ),
              item(
                KIcons.arrowUp,
                l10n.playbackCleanupBefore,
                CleanupKind.before,
                counts?.before,
              ),
              item(
                KIcons.arrowDown,
                l10n.playbackCleanupAfter,
                CleanupKind.after,
                counts?.after,
              ),
              item(
                KIcons.delete,
                l10n.playbackCleanupAll,
                CleanupKind.allButCurrent,
                counts?.allButCurrent,
              ),
            ],
          ),
        ),
      ),
      builder: (context, controller, _) => _queueActionButton(
        icon: KIcons.cleaning,
        tooltip: l10n.playbackQueueCleanup,
        padding: widget.padding,
        onPressed: _toggle,
      ),
    );
  }
}
