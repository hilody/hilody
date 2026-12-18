import 'package:material_ui/material_ui.dart';

import '../../icons/k_icons.dart';
import '../../tokens/k_space.dart';

/// Height of the title line of a [KSeekStyleCard]: the same on every card, so
/// cards with and without a ★ or ⚙ stay the same height.
const double seekStyleTitleLineHeight = 32;

/// Height of the picture slot of a card (the preview of the seek band, 72 dp
/// at 78 %), which an unreadable card's error tile keeps.
const double seekStylePreviewSlot = 56;

/// Size of the ★ before the title (a passive mark, not a button).
const double seekStyleStarSize = 16;

/// Size of the ⚙ at the end of the chosen card's title line.
const double seekStyleOptionsSize = 18;

/// The ★ of the style that stands in while a track has no waveform: a filled
/// `primary` star, not pressable, not focusable, no tooltip. Excluded from
/// semantics: the card node says "fallback" itself.
class SeekStyleFallbackStar extends StatelessWidget {
  const SeekStyleFallbackStar({super.key});

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsetsDirectional.only(end: KSpace.x1 + 2),
        child: Icon(
          KIcons.fallbackStarFilled,
          size: seekStyleStarSize,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }
}

/// Row-level alignment hint provided by `KPreviewCardGroup` so sibling cards in
/// the same row match height when one card carries a one-line status.
class SeekCardRowMetrics extends InheritedWidget {
  const SeekCardRowMetrics({
    super.key,
    required this.reserveStatusLine,
    required super.child,
  });

  final bool reserveStatusLine;

  static bool reserveStatusLineOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<SeekCardRowMetrics>()
          ?.reserveStatusLine ??
      false;

  @override
  bool updateShouldNotify(SeekCardRowMetrics old) =>
      old.reserveStatusLine != reserveStatusLine;
}

/// The ⚙ at the end of the chosen card's title line: a mark only, the whole
/// card is the button.
class SeekStyleOptionsMark extends StatelessWidget {
  const SeekStyleOptionsMark({super.key});

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: KSpace.x2),
        child: Icon(
          KIcons.customise,
          size: seekStyleOptionsSize,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }
}
