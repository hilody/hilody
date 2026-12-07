import 'package:material_ui/material_ui.dart';

import '../../icons/k_icons.dart';
import '../../tokens/k_icon_size.dart';
import '../../tokens/k_motion.dart';
import '../../tokens/k_shape.dart';
import '../../tokens/k_space.dart';
import '../k_check_mark.dart';
import '../k_gap.dart';
import 'k_seek_style_card_parts.dart';

/// Gap under the preview well (the mockup's 6 px; the scale has no 6).
const double _wellGap = 6;

/// What a [KSeekStyleCard] shows inside its frame: the preview well, the title
/// and the caption line. Seek style look: the title line is [★] title [⚙], one
/// line with an ellipsis, and the chosen card has a tick badge in the top-right
/// corner. Plain look: the name wraps, with the tick at its end. Excludes the text from semantics: the card node carries the label.
class SeekStyleCardBody extends StatelessWidget {
  const SeekStyleCardBody({
    super.key,
    required this.preview,
    required this.title,
    required this.selected,
    this.caption,
    this.customisable = true,
    this.nameLines = 1,
    required this.fallback,
    this.unreadable = false,
  });

  final Widget preview;
  final String title;
  final String? caption;
  final bool selected;

  /// See [KSeekStyleCard.customisable].
  final bool customisable;

  /// Plain look only ([customisable] false): lines of room kept for the name,
  /// so cards side by side stay equally tall. The name itself wraps freely.
  final int nameLines;
  final bool fallback;

  /// An error tile with `error_circle` replaces [preview]; the caption is in
  /// the `error` colour.
  final bool unreadable;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final animate = !MediaQuery.disableAnimationsOf(context);
    final titleStyle = text.bodyLarge!.copyWith(
      fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
    );
    final captionStyle = text.bodySmall!.copyWith(
      color: unreadable ? scheme.error : scheme.onSurfaceVariant,
    );
    // Height of two caption lines at the current text scale.
    // (a laid-out line is a whole number of logical pixels tall).
    final captionLines = caption == null
        ? 0.0
        : 2 *
              (MediaQuery.textScalerOf(context).scale(captionStyle.fontSize!) *
                      (captionStyle.height ?? 1))
                  .ceilToDouble();
    final column = Padding(
      // The mockup's 10 / 10 / 12 inside its 2 px border: the border here
      // is paint only, so it is part of the padding.
      padding: const EdgeInsets.fromLTRB(
        KSpace.x3,
        KSpace.x3,
        KSpace.x3,
        KSpace.x3 + 2,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The well: a lighter inset box the picture sits in.
          ExcludeSemantics(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: unreadable ? scheme.errorContainer : scheme.surface,
                borderRadius: KRadius.md,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: KSpace.x1),
                child: Center(
                  child: unreadable
                      // Same height as the picture it replaces, so the card
                      // is as tall as the others.
                      ? SizedBox(
                          height: seekStylePreviewSlot,
                          child: Center(
                            child: Icon(
                              KIcons.errorCircle,
                              size: KIconSize.lg,
                              color: scheme.onErrorContainer,
                            ),
                          ),
                        )
                      : preview,
                ),
              ),
            ),
          ),
          const KGap(_wellGap),
          // Every title line is the same height, so cards with and without
          // marks stay equal.
          if (customisable)
            ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: seekStyleTitleLineHeight,
              ),
              child: Row(
                children: [
                  if (fallback) const SeekStyleFallbackStar(),
                  Expanded(
                    child: ExcludeSemantics(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: KSpace.x1,
                        ),
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          softWrap: false,
                          style: titleStyle,
                          // A fixed line height: stacked Vietnamese marks never
                          // make one card taller than the others.
                          strutStyle: StrutStyle.fromTextStyle(
                            titleStyle,
                            forceStrutHeight: true,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (selected) const SeekStyleOptionsMark(),
                ],
              ),
            )
          else
            _PlainName(
              title: title,
              selected: selected,
              lines: nameLines,
              animate: animate,
            ),
          if (caption != null)
            Row(
              children: [
                Expanded(
                  child: ConstrainedBox(
                    // Two caption lines are always reserved, so cards of one
                    // row stay as tall as each other whether their caption
                    // takes one line or two; a longer one is clamped to two lines
                    // with an ellipsis so no card grows taller.
                    constraints: BoxConstraints(minHeight: captionLines),
                    child: ExcludeSemantics(
                      child: Text(
                        caption!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: captionStyle,
                        strutStyle: StrutStyle.fromTextStyle(
                          captionStyle,
                          forceStrutHeight: true,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
    // The tick badge sits in the card's top-right corner, as drawn.
    return Stack(
      children: [
        column,
        if (customisable)
          PositionedDirectional(
            top: KSpace.x2,
            end: KSpace.x2,
            child: AnimatedScale(
              scale: selected ? 1 : 0,
              duration: animate ? KMotion.fast : Duration.zero,
              curve: KMotion.emphasized,
              child: const KCheckMark(
                state: KCheckState.on,
                size: 22,
                style: KCheckMarkStyle.cover,
              ),
            ),
          ),
      ],
    );
  }
}

/// Size of the tick at the end of a plain card's name line.
const double _plainTickSize = 18;

/// Gap between a plain card's name and its tick.
const double _plainTickGap = KSpace.x2;

/// Vertical room above and below a plain card's name.
const double _plainNameInset = KSpace.x1;

/// Width a plain card's name is laid out in, for a card [cardWidth] wide: the
/// card's padding, the gap and the tick come off. The one place the layout and
/// [plainNameLineCount] both take it from.
double plainNameWidth(double cardWidth) =>
    cardWidth - 2 * KSpace.x3 - _plainTickGap - _plainTickSize;

/// The style a plain card's name is drawn in (`bodyMedium`, w400, w700 when
/// [selected]).
TextStyle plainNameStyle(BuildContext context, {required bool selected}) =>
    Theme.of(context).textTheme.bodyMedium!
        .copyWith(fontWeight: selected ? FontWeight.w700 : FontWeight.w400);

/// Lines [title] takes in a plain card [cardWidth] wide, measured in the bold
/// style so choosing the card never changes it. Uses the same inherited text
/// style, strut, text scaler and direction as the drawn name.
int plainNameLineCount(BuildContext context, String title, double cardWidth) {
  final style = plainNameStyle(context, selected: true);
  final painter = TextPainter(
    text: TextSpan(
      text: title,
      style: DefaultTextStyle.of(context).style.merge(style),
    ),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    strutStyle: StrutStyle.fromTextStyle(style, forceStrutHeight: true),
  );
  try {
    painter.layout(maxWidth: plainNameWidth(cardWidth));
    return painter.computeLineMetrics().length.clamp(1, 1000);
  } finally {
    painter.dispose();
  }
}

/// The name line of a plain choice card ([KSeekStyleCard.customisable] false):
/// `bodyMedium`, w400 (w700 when chosen), wrapping freely, with the 18 dp tick
/// centred on its last line. [lines] lines of room are kept (the group sets it
/// from the longest name of a row); a name right at the wrap limit is measured
/// bold, so choosing never moves anything.
class _PlainName extends StatelessWidget {
  const _PlainName({
    required this.title,
    required this.selected,
    required this.lines,
    required this.animate,
  });

  final String title;
  final bool selected;
  final int lines;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final style = plainNameStyle(context, selected: selected);
    // A laid-out line is a whole number of logical pixels tall.
    final line =
        (MediaQuery.textScalerOf(context).scale(style.fontSize!) *
                (style.height ?? 1))
            .ceilToDouble();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: _plainNameInset),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: lines * line),
                child: Text(
                  title,
                  style: style,
                  strutStyle: StrutStyle.fromTextStyle(
                    style,
                    forceStrutHeight: true,
                  ),
                ),
              ),
            ),
          ),
        ),
        Padding(
          // Centred on the last name line at every text scale.
          padding: EdgeInsetsDirectional.only(
            start: _plainTickGap,
            bottom: _plainNameInset + (line - _plainTickSize) / 2,
          ),
          // Only the chosen card shows the tick; its room stays so the name
          // never moves.
          child: ExcludeSemantics(
            child: AnimatedOpacity(
              opacity: selected ? 1 : 0,
              duration: animate ? KMotion.fast : Duration.zero,
              child: const KCheckMark(
                state: KCheckState.on,
                size: _plainTickSize,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
