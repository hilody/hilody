import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../state/playback_providers.dart';
import 'play_mark_for.dart';
import '../state/track_info_providers.dart';
import 'playback_time_label.dart';
import 'track_format_lines.dart';

/// Elapsed time, format of the playing track and total, in one row. The
/// elapsed time follows the finger while the seek bar is scrubbed.
///
/// Only the track's format fields are watched here; the two labels select
/// whole seconds themselves, so a position tick never rebuilds this widget
/// or measures the format again.
class PlaybackTimeRow extends ConsumerWidget {
  const PlaybackTimeRow({super.key});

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
    // While the loading shape shows, the details line says so instead of the
    // format; the times keep their room.
    final loading = ref.watch(loadingShownProvider);
    final lines = loading
        ? [l10n.playbackLoadingText]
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
      start: const PlaybackTimeLabel(followScrub: true),
      end: const PlaybackTimeLabel(total: true, textAlign: TextAlign.end),
      details: lines,
    );
  }
}
