import 'package:material_ui/material_ui.dart';

import '../../domain/online/lyrics_candidate.dart';
import '../../../library/domain/duration_delta.dart';
import '../../../library/ui/duration_delta_label.dart';
import '../../../foundation/format/duration_clock.dart';

/// "4:12 −2 s · artist · album"; the difference is always signed: "±0 s",
/// "−2 s" / "+1 s" in `onSurfaceVariant` within 3 s, "+5 s" / "−5 s" in bold
/// `error` beyond it, with a tooltip (beyond: it may be another version). Parts that are unknown are left out. [lead] words ("LRCLIB",
/// "Đồng bộ") come first, and [showAlbum] false drops the album (the preview
/// page).
class PickerResultDetail extends StatelessWidget {
  const PickerResultDetail({
    super.key,
    required this.candidate,
    required this.songDuration,
    this.lead = const [],
    this.showAlbum = true,
    this.maxLines = 1,
  });

  final LyricsCandidate candidate;
  final Duration? songDuration;
  final List<String> lead;
  final bool showAlbum;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final length = candidate.duration;
    final delta = durationDelta(length, songDuration);
    final segments = <InlineSpan>[
      for (final word in lead) TextSpan(text: word),
      if (length != null)
        TextSpan(
          children: [
            TextSpan(text: formatClock(length)),
            if (delta != null) ...[
              const TextSpan(text: ' '),
              WidgetSpan(
                alignment: PlaceholderAlignment.baseline,
                baseline: TextBaseline.alphabetic,
                child: DurationDeltaLabel(delta: delta),
              ),
            ],
          ],
        ),
      for (final word in [candidate.artist, if (showAlbum) candidate.album])
        if (word != null && word.trim().isNotEmpty) TextSpan(text: word),
    ];
    return Text.rich(
      TextSpan(
        children: [
          for (var i = 0; i < segments.length; i++) ...[
            if (i > 0) const TextSpan(text: ' · '),
            segments[i],
          ],
        ],
      ),
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
    );
  }
}
