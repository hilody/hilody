import 'package:material_ui/material_ui.dart';

import 'k_marquee_text_loop.dart';

/// A one-line label that shows a long text in full by looping it one way.
///
/// - Text that fits is a plain [Text]: no fade, no ticker.
/// - Text that overflows is clipped with a fade on the right edge (and on the
///   left while the start of the text is away from the left edge). It waits
///   (`KMotion.marqueeWait`), slides left at `KMotion.marqueeSpeed`, and a copy
///   follows after `KMotion.marqueeGap`, so when the copy reaches the start the
///   loop snaps back unseen and waits again.
/// - [active] false keeps the text at its start with no ticker running.
/// - A new text, width, style or text scale starts again from the start.
/// - A mouse pointer over the label pauses it in place (the remaining wait
///   too); touch has no hover, so nothing changes there.
/// - With animations disabled (`MediaQuery.disableAnimationsOf`) an
///   overflowing text is a static single-line ellipsis.
///
/// Left-to-right layout only: the fade and the direction of travel do not
/// follow `Directionality`.
class KMarqueeText extends StatelessWidget {
  const KMarqueeText(this.text, {this.style, this.active = true, super.key});

  final String text;
  final TextStyle? style;

  /// Whether the label may move. Has no effect while the text fits.
  final bool active;

  @override
  Widget build(BuildContext context) {
    final defaults = DefaultTextStyle.of(context);
    var effectiveStyle = defaults.style.merge(style);
    if (MediaQuery.boldTextOf(context)) {
      effectiveStyle = effectiveStyle.merge(
        const TextStyle(fontWeight: FontWeight.bold),
      );
    }
    final locale = Localizations.maybeLocaleOf(context);
    final direction = Directionality.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final noAnimation = MediaQuery.disableAnimationsOf(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(text: text, style: effectiveStyle),
          textDirection: direction,
          textScaler: scaler,
          locale: locale,
          maxLines: 1,
          textHeightBehavior: defaults.textHeightBehavior,
          textWidthBasis: defaults.textWidthBasis,
        )..layout();
        final textWidth = painter.width;
        final textHeight = painter.height;
        painter.dispose();

        final boxWidth = constraints.maxWidth;
        if (!boxWidth.isFinite || textWidth <= boxWidth) {
          return Text(text, style: style, maxLines: 1, softWrap: false);
        }
        if (noAnimation) {
          return Text(
            text,
            style: style,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
          );
        }
        return RepaintBoundary(
          child: KMarqueeLoop(
            text: text,
            style: style,
            active: active,
            boxWidth: boxWidth,
            boxHeight: textHeight,
            textWidth: textWidth,
          ),
        );
      },
    );
  }
}
