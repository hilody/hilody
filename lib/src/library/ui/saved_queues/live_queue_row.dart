import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../playback/state/playback_providers.dart';
import '../../../playback/state/queue_view_provider.dart';
import '../../../playback/state/track_info_providers.dart';
import '../browse/library_list_scaffold.dart';

/// How the Queue page opens the queue that is playing. The shell provides it:
/// the queue is a sheet on one shell and a side panel on the other.
class LiveQueueScope extends InheritedWidget {
  const LiveQueueScope({super.key, required this.open, required super.child});

  final VoidCallback open;

  static VoidCallback? of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<LiveQueueScope>()?.open;

  @override
  bool updateShouldNotify(LiveQueueScope old) => false;
}

/// The row above the saved queues that leads to the live one: playing or
/// paused, how many songs, and the current song. Nothing without a queue.
class LiveQueueRow extends ConsumerWidget {
  const LiveQueueRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Also keeps a widget build from creating the player.
    if (!ref.watch(hasCurrentTrackProvider)) return const SizedBox.shrink();
    final (length, id) = ref.watch(
      queueViewProvider.select(
        (v) => (v.value?.length ?? 0, v.value?.currentTrack),
      ),
    );
    if (id == null) return const SizedBox.shrink();
    final playing = ref.watch(isPlayingProvider);
    final info = ref.watch(trackInfoProvider(id)).value;
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final songs = l10n.librarySongCount(length);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        libraryRowGutter(context),
        0,
        libraryRowGutter(context),
        KSpace.x2,
      ),
      child: KMediaCard(
        title: playing
            ? l10n.savedQueueLivePlaying(songs)
            : l10n.savedQueueLivePaused(songs),
        // At big text the count would be cut: let it wrap.
        titleWraps: MediaQuery.textScalerOf(context).scale(10) >= 15,
        line2: info == null ? null : [info.title, ?info.artist].join(' · '),
        leading: Container(
          width: KMediaCard.coverSize,
          height: KMediaCard.coverSize,
          decoration: BoxDecoration(
            color: scheme.primary.withValues(alpha: 0.16),
            borderRadius: KMediaCard.coverRadius,
          ),
          child: Icon(KIcons.queueMusic, color: scheme.primary),
        ),
        trailing: Padding(
          padding: const EdgeInsets.symmetric(horizontal: KSpace.x2),
          child: Icon(KIcons.chevronRight, color: scheme.onSurfaceVariant),
        ),
        onTap: LiveQueueScope.of(context),
      ),
    );
  }
}
