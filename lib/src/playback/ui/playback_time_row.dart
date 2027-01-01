import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../state/play_failure_providers.dart';
import '../state/playback_providers.dart';
import 'play_mark_for.dart';
import '../state/track_info_providers.dart';
import 'playback_time_label.dart';
import 'track_block.dart';
import 'track_format_lines.dart';

/// Elapsed time, format of the playing track and total, in one row. The
/// elapsed time follows the finger while the seek bar is scrubbed.
///
/// Only the track's format fields are watched here; the two labels select
/// whole seconds themselves, so a position tick never rebuilds this widget
/// or measures the format again.
///
/// With [onFormat] the format line is a button (it opens the song info); the
/// empty line and the loading text never react. [tail] is the room under the
/// row that belongs to the button.
class PlaybackTimeRow extends ConsumerWidget {
  const PlaybackTimeRow({
    super.key,
    this.onFormat,
    this.tail = 0,
    this.times = true,
  });

  /// False: the format line alone, without the two times.
  final bool times;

  /// Tap on the format line; null keeps it plain text.
  final VoidCallback? onFormat;

  /// Height under the row that is part of the format line's tap area.
  final double tail;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = ref.watch(nowPlayingProvider.select((n) => n.value?.trackId));
    final fields = id == null
        ? null
        : ref.watch(
            trackInfoProvider(id).select((a) {
              final i = a.value;
              return i == null
                  ? null
                  : (i.format, i.bitDepth, i.sampleRate, i.bitrate);
            }),
          );
    final l10n = AppLocalizations.of(context);
    // While the loading ring shows, the details line says so instead of the
    // format; the times keep their room.
    final loading = ref.watch(loadingVisibleProvider);
    // Why the song stopped takes the format's place; it is not a button.
    final failure = loading ? null : ref.watch(currentFailureProvider);
    final why = failure == null
        ? null
        : currentFailureBlock(ref, l10n, failure);
    final lines = loading
        ? [l10n.playbackLoadingText]
        : why != null
        ? [why.line]
        : fields == null
        ? const <String>[]
        : trackFormatLines(
            l10n,
            format: fields.$1,
            bitDepth: fields.$2,
            sampleRate: fields.$3,
            bitrate: fields.$4,
          );
    return KTimeRow(
      start: times ? const PlaybackTimeLabel(followScrub: true) : null,
      end: times
          ? const PlaybackTimeLabel(total: true, textAlign: TextAlign.end)
          : null,
      details: lines,
      detailsColor: why?.colorOn(Theme.of(context).colorScheme),
      onDetails: loading || why != null ? null : onFormat,
      detailsActionLabel: l10n.playbackOpenSongInfo,
      tail: tail,
    );
  }
}
