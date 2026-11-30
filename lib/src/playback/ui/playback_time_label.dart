import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../../foundation/format/duration_clock.dart';
import '../state/playback_position_provider.dart';
import '../state/playback_providers.dart';
import '../state/playback_scrub_provider.dart';

/// Elapsed or total time of the loaded entry. It selects whole seconds, so it
/// rebuilds once a second, not on every tick.
class PlaybackTimeLabel extends ConsumerWidget {
  const PlaybackTimeLabel({
    super.key,
    this.total = false,
    this.textAlign,
    this.followScrub = false,
  });

  /// Show the duration instead of the position.
  final bool total;
  final TextAlign? textAlign;

  /// The elapsed time shows the time under the finger while a Now Playing
  /// waveform bar is held or dragged ([playbackScrubProvider]), the real
  /// position otherwise. Ignored with [total].
  final bool followScrub;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (followScrub && !total) {
      final entryId = ref.watch(
        playbackPositionProvider.select((p) => p.value?.entryId),
      );
      final scrubbed = ref.watch(
        playbackScrubProvider.select((s) => scrubSecondsFor(s, entryId)),
      );
      if (scrubbed != null) return _text(context, scrubbed);
    }
    final seconds = ref.watch(
      playbackPositionProvider.select(
        (p) =>
            (total
                ? p.value?.duration?.inSeconds
                : p.value?.position.inSeconds) ??
            0,
      ),
    );
    return _text(context, seconds);
  }

  Widget _text(BuildContext context, int seconds) {
    return Text(
      formatClock(Duration(seconds: seconds)),
      textAlign: textAlign,
      style: Theme.of(context).textTheme.labelSmall?.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}

/// Flat seek bar bound to the player: position in, `seek` out.
class PlaybackSeekBar extends ConsumerWidget {
  const PlaybackSeekBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final pos = ref.watch(playbackPositionProvider).value;
    final position = pos?.position ?? Duration.zero;
    final duration = pos?.duration;
    return KSeekBar(
      track: pos?.entryId,
      position: position,
      duration: duration,
      semanticLabel: l10n.playbackSeek,
      semanticValue: duration == null
          ? null
          : l10n.playbackPositionValue(
              formatClock(position),
              formatClock(duration),
            ),
      onSeek: (to) => ref.read(playerControllerProvider).seek(to),
    );
  }
}
