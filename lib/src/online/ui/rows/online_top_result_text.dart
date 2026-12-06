import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/format/duration_clock.dart';
import '../../domain/contract/online_card.dart';

/// The two lines under the title of the top result card, no kind word:
/// a track shows its artist (unknown when the plugin gave none) then its
/// subtitle, else its album, else its length; an album, playlist or artist
/// shows its `artist` then its `subtitle`. A missing line is dropped.
List<String> onlineTopResultLines(AppLocalizations l10n, OnlineCard card) {
  final String? line2;
  final String? line3;
  if (card.kind == OnlineCardKind.track) {
    final duration = card.duration;
    line2 = card.artist ?? l10n.libraryInfoUnknownArtist;
    line3 =
        card.subtitle ??
        card.album?.name ??
        (duration == null ? null : formatClock(duration));
  } else {
    line2 = card.artist;
    line3 = card.subtitle;
  }
  return [
    if (line2 != null && line2.isNotEmpty) line2,
    if (line3 != null && line3.isNotEmpty) line3,
  ];
}

/// Title and the [lines] (0 to 2) under it, one line each.
class OnlineTopResultText extends StatelessWidget {
  const OnlineTopResultText(this.title, this.lines, {super.key});

  final String title;
  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleLarge?.copyWith(
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        for (final line in lines)
          Text(
            line,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    );
  }
}
