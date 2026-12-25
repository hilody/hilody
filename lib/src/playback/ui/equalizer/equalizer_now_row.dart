import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../media/domain/cover_files.dart';
import '../../../media/domain/track_art.dart';
import '../../../media/domain/track_id.dart';
import '../../state/playback_providers.dart';
import '../../state/track_info_providers.dart';
import '../play_pause_button.dart';
import '../track_cover.dart';

/// The song being played, to try the equalizer without leaving the page.
class EqualizerNowRow extends ConsumerWidget {
  const EqualizerNowRow({super.key, required this.trackId});

  final TrackId trackId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(trackInfoProvider(trackId)).value;
    final theme = Theme.of(context);
    final large = isLargeText(context);
    Widget line(String text, TextStyle? style) => Text(
      text,
      maxLines: large ? 2 : 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
    return Container(
      margin: const EdgeInsets.only(top: KSpace.x1),
      padding: const EdgeInsets.only(top: KSpace.x3),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      child: Row(
        spacing: KSpace.x3,
        children: [
          TrackCover(
            art: TrackArt.ofOrNone(info),
            size: CoverSize.thumb,
            dimension: 48,
            radius: KRadius.sm,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                line(info?.title ?? '', theme.textTheme.bodyLarge),
                if (info?.artist case final artist?)
                  line(
                    artist,
                    theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          const PlayPauseButton(),
        ],
      ),
    );
  }
}

/// The track of the current entry, or null; asking never creates the player.
final equalizerTrackProvider = Provider.autoDispose<TrackId?>(
  (ref) => ref.watch(hasCurrentTrackProvider)
      ? ref.watch(nowPlayingProvider.select((n) => n.value?.trackId))
      : null,
);
