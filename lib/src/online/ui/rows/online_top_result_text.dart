import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/format/duration_clock.dart';
import '../../domain/contract/online_card.dart';
import 'online_card_lines.dart';

/// The two lines under the title of the top result card, no kind word, from
/// [onlineCardLines]: a track shows its artist (unknown when the plugin gave
/// none) then its subtitle, else its album, else its length; an album,
/// playlist or artist shows its artist, else subtitle, else
/// "`<kind> · <source>`", then the subtitle when it did not go up. A missing
/// line is dropped (the card has no reserved room).
List<String> onlineTopResultLines(
  AppLocalizations l10n,
  OnlineCard card, {
  required String sourceName,
}) {
  final lines = onlineCardLines(l10n, card, sourceName: sourceName);
  var line3 = lines.line3;
  if (card.kind == OnlineCardKind.track && line3 == null) {
    final duration = card.duration;
    line3 = duration == null ? null : formatClock(duration);
  }
  return [lines.line2, ?line3];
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
