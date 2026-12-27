import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../../foundation/format/duration_clock.dart';
import '../state/playback_position_provider.dart';
import '../state/playback_providers.dart';
import '../state/playback_scrub_provider.dart';
import 'playback_time_label.dart';
import 'seek_settling.dart';

/// The turntable's arm bound to the player, as the seek bar it replaces. A
/// moved head rebuilds this alone.
class PlaybackTonearm extends ConsumerStatefulWidget {
  const PlaybackTonearm({
    super.key,
    required this.geometry,
    this.lift,
    this.onHeld,
  });

  final TurntableGeometry geometry;

  /// 0 to 1: the arm is lifted from outside, as while the records move.
  final ValueListenable<double>? lift;

  /// Told while a drag of the arm shows a time.
  final ValueChanged<bool>? onHeld;

  @override
  ConsumerState<PlaybackTonearm> createState() => _PlaybackTonearmState();
}

class _PlaybackTonearmState extends ConsumerState<PlaybackTonearm>
    with SeekSettling {
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    ref.listen(playbackPositionProvider, (_, next) => landed(next.value));
    final pos = watchBarPosition(ref, kWindowPixelWidth(context));
    final duration = pos?.seekDuration;
    final entryId = pos?.entryId;
    final scrubbed = ref.watch(
      playbackScrubProvider.select((s) => scrubSecondsFor(s, entryId)),
    );
    // Also the settling target, so a release does not step back.
    final shown = scrubbed != null
        ? Duration(seconds: scrubbed)
        : pos?.position ?? Duration.zero;
    final entry = ref.watch(nowPlayingProvider.select((n) => n.value?.entryId));
    return KTonearm(
      geometry: widget.geometry,
      track: entry ?? entryId,
      position: shown,
      duration: duration,
      length: watchPlayingLength(ref),
      lift: widget.lift,
      timeLabel: formatClock,
      semanticLabel: l10n.playbackSeek,
      semanticValue: duration == null
          ? null
          : l10n.playbackPositionValue(
              formatClock(shown),
              formatClock(duration),
            ),
      onScrub: (at) {
        widget.onHeld?.call(at != null);
        scrubbing(entryId, at);
      },
      onSeek: (to) => seekTo(entryId, to),
    );
  }
}
