import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../icons/k_icons.dart';
import '../../layout/form_factor.dart';
import '../../tokens/k_icon_size.dart';
import '../../tokens/k_motion.dart';
import '../../tokens/k_shape.dart';
import '../../theme/k_row_colors.dart';
import '../../tokens/k_space.dart';
import '../k_check_mark.dart';
import '../k_gap.dart';
import '../k_row_fade.dart';
import 'k_seek_style_card_parts.dart';

/// Gap under the preview well (the mockup's 6 px; the scale has no 6).
const double _wellGap = 6;

/// What a [KSeekStyleCard] shows inside its frame: the preview well, the title
/// and either a one-line [status] or a two-line [caption]. Seek style look: the
/// title line is [★] title [⚙], one line with an ellipsis, and the chosen card
/// has a tick badge in the top-right corner. Plain look: the name wraps, with
/// the tick at its end. Excludes the text from semantics: the card node carries
/// the label.
class SeekStyleCardBody extends StatelessWidget {
  const SeekStyleCardBody({
    super.key,
    required this.preview,
    required this.title,
    required this.selected,
    this.status,
    this.caption,
    this.customisable = true,
    required this.fallback,
    this.fullPicture = false,
    this.enabled = true,
    this.unreadable = false,
    this.retryLabel,
    this.onRetry,
  });

  final Widget preview;
  final String title;
  final String? status;
  final String? caption;
  final bool selected;

  /// See [KSeekStyleCard.customisable].
  final bool customisable;

  /// See [KSeekStyleCard.fullPicture].
  final bool fullPicture;

  /// False: dimmed, as a disabled row is (opaque ink for the words, the
  /// picture at half).
  final bool enabled;

  final bool fallback;

  /// An error tile with `error_circle` replaces [preview]; the caption is in
  /// the `error` colour.
  final bool unreadable;

  /// Optional retry action offered under the unreadable status line.
  final String? retryLabel;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final animate = !MediaQuery.disableAnimationsOf(context);
    // A full picture card is narrow and its name is long: smaller, and never
    // cut.
    final titleStyle = (fullPicture ? text.bodyMedium! : text.bodyLarge!)
        .copyWith(
          fontWeight: selected || fullPicture
              ? FontWeight.w700
              : FontWeight.w600,
          color: enabled
              ? null
              : KRowColors.disabledTitle(scheme, scheme.brightness),
        );
    final captionStyle = text.bodySmall!.copyWith(
      color: !enabled
          ? KRowColors.disabledSubtitle(scheme, scheme.brightness)
          : unreadable
          ? scheme.error
          : scheme.onSurfaceVariant,
    );
    final statusStyle = text.bodySmall!.copyWith(
      color: unreadable ? scheme.error : scheme.primary,
      fontWeight: unreadable ? FontWeight.w400 : FontWeight.w700,
    );
    final oneSmallLine =
        (MediaQuery.textScalerOf(context).scale(captionStyle.fontSize!) *
                (captionStyle.height ?? 1))
            .ceilToDouble();
    // Height of two caption lines at the current text scale.
    // (a laid-out line is a whole number of logical pixels tall).
    final captionLines = caption == null ? 0.0 : 2 * oneSmallLine;
    final showStatus = caption == null && status != null;
    final column = Padding(
      // The mockup's 10 / 10 / 12 inside its 2 px border: the border here
      // is paint only, so it is part of the padding. The plain look is 10 / 10
      // / 12 as well (2 px border + 8 / 8 / 10).
      padding: customisable
          ? const EdgeInsets.fromLTRB(
              KSpace.x3,
              KSpace.x3,
              KSpace.x3,
              KSpace.x3 + 2,
            )
          : const EdgeInsets.fromLTRB(
              _plainSide,
              _plainSide,
              _plainSide,
              _plainSide + 2,
            ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The well: a lighter inset box the picture sits in. The plain look
          // has none: its picture lies directly on the card.
          if (!customisable || fullPicture)
            ExcludeSemantics(
              child: KRowFade(off: !enabled, child: preview),
            )
          else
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
          KGap(customisable ? _wellGap : _plainGap),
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
                          maxLines: fullPicture ? null : 1,
                          overflow: fullPicture ? null : TextOverflow.ellipsis,
                          softWrap: fullPicture,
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
                  if (selected && !fullPicture) const SeekStyleOptionsMark(),
                ],
              ),
            )
          else
            _PlainName(title: title, selected: selected, animate: animate),
          if (showStatus)
            Row(
              children: [
                Expanded(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: oneSmallLine),
                    child: ExcludeSemantics(
                      child: Text(
                        status!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        softWrap: false,
                        style: statusStyle,
                        strutStyle: StrutStyle.fromTextStyle(
                          statusStyle,
                          forceStrutHeight: true,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          if (unreadable && onRetry != null && retryLabel != null) ...[
            const KGap(KSpace.x1),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: onRetry,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: KSpace.x2),
                  minimumSize: const Size(0, 32),
                  tapTargetSize: FormFactor.of(context) == FormFactor.desktop
                      ? MaterialTapTargetSize.shrinkWrap
                      : MaterialTapTargetSize.padded,
                ),
                child: Text(retryLabel!),
              ),
            ),
          ],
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
                        // A full picture card says why it is off in full; its
                        // other captions (a song title) get one more line.
                        maxLines: !fullPicture ? 2 : (enabled ? 3 : null),
                        overflow: fullPicture && !enabled
                            ? null
                            : TextOverflow.ellipsis,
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

/// Side (and top) padding of a plain card inside its border: the mockup's 8
/// plus the 2 px border, which is paint only here.
const double _plainSide = KSpace.x2 + 2;

/// Gap between a plain card's picture and its name.
const double _plainGap = KSpace.x2;

/// Side padding of a plain card's name.
const double _plainNameSide = KSpace.x1;

/// The style a plain card's name is drawn in (`bodyMedium`, w400, w700 when
/// [selected]).
TextStyle _plainNameStyle(BuildContext context, {required bool selected}) =>
    Theme.of(context).textTheme.bodyMedium!
        .copyWith(fontWeight: selected ? FontWeight.w700 : FontWeight.w400);

/// The name line of a plain choice card ([KSeekStyleCard.customisable] false):
/// `bodyMedium`, w400 (w700 when chosen), wrapping freely, with the 18 dp tick
/// centred on its last line. Plain cards are always stacked one per row, so the
/// name has the whole card width and no room is kept for more lines. At large
/// text the bold (chosen) name may wrap one line earlier than the regular one;
/// that is accepted, because choosing closes the picker.
class _PlainName extends StatelessWidget {
  const _PlainName({
    required this.title,
    required this.selected,
    required this.animate,
  });

  final String title;
  final bool selected;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final style = _plainNameStyle(context, selected: selected);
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
              padding: const EdgeInsets.symmetric(horizontal: _plainNameSide),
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
        Padding(
          // Centred on the last name line at every text scale.
          padding: EdgeInsetsDirectional.only(
            start: _plainTickGap,
            bottom: math.max(0.0, (line - _plainTickSize) / 2),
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
