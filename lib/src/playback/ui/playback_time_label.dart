import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../../foundation/format/duration_clock.dart';
import '../domain/playback_views.dart';
import '../state/playback_position_provider.dart';
import '../state/playback_providers.dart';
import '../state/playback_scrub_provider.dart';
import '../state/track_info_providers.dart';

/// The total time while the length of the entry is not known.
const _unknownClock = '–:––';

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
    if (total) return _total(context, ref);
    final seconds = ref.watch(
      playbackPositionProvider.select((p) => p.value?.position.inSeconds ?? 0),
    );
    return _text(context, seconds);
  }

  /// The length (see [watchPlayingLength]), else [_unknownClock] while an
  /// entry is current. Nothing current reads 0:00.
  Widget _total(BuildContext context, WidgetRef ref) {
    final length = watchPlayingLength(ref);
    if (length != null) return _text(context, length.inSeconds);
    final none = ref.watch(
      playbackPositionProvider.select((p) => p.value?.entryId == null),
    );
    return _text(context, none ? 0 : null);
  }

  Widget _text(BuildContext context, int? seconds) {
    return Text(
      seconds == null ? _unknownClock : formatClock(Duration(seconds: seconds)),
      textAlign: textAlign,
      style: Theme.of(context).textTheme.labelSmall?.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}

/// The length of what is current: the published one, else the track's own (the
/// player drops its length for a few milliseconds when a new entry starts).
Duration? watchPlayingLength(WidgetRef ref) {
  final (entryId, published) = ref.watch(
    playbackPositionProvider.select(
      (p) => (p.value?.entryId, p.value?.duration),
    ),
  );
  if (published != null || entryId == null) return published;
  final track = ref.watch(nowPlayingProvider.select((n) => n.value?.trackId));
  if (track == null) return null;
  final ms = ref.watch(
    trackInfoProvider(track).select((i) => i.value?.durationMs),
  );
  return ms == null ? null : Duration(milliseconds: ms);
}

/// The position report for a bar at most [widthPx] physical pixels wide. The
/// caller rebuilds only when the head has moved that far, not on every report.
/// The steps split each second evenly, so whole seconds (the spoken value) are
/// never late. An infinite width follows every report.
PlaybackPosition? watchBarPosition(WidgetRef ref, double widthPx) {
  ref.watch(
    playbackPositionProvider.select((report) {
      final p = report.value;
      if (p == null || widthPx.isInfinite) return p;
      final length = p.seekDuration?.inMicroseconds ?? 0;
      // Steps a second: at most one a pixel, at least one.
      final steps = length <= 0 ? 1 : math.max(1, widthPx * 1e6 ~/ length);
      return (
        p.entryId,
        p.seekDuration,
        p.position.inMicroseconds * steps ~/ Duration.microsecondsPerSecond,
      );
    }),
  );
  return ref.read(playbackPositionProvider).value;
}

/// Flat seek bar bound to the player: position in, `seek` out.
class PlaybackSeekBar extends ConsumerWidget {
  const PlaybackSeekBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final pos = watchBarPosition(ref, kWindowPixelWidth(context));
    final position = pos?.position ?? Duration.zero;
    final duration = pos?.seekDuration;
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
