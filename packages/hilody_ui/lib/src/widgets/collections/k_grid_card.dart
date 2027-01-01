import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

import '../../layout/large_text.dart';
import '../../theme/k_row_colors.dart';
import '../../tokens/k_motion.dart';
import '../../tokens/k_shape.dart';
import '../../tokens/k_space.dart';
import 'k_media_card_frame.dart'
    show KMediaCardCoverCheck, KMediaPlayingStripe, kMediaTitle;

/// Tile of an album or artist grid: a square cover (or a round photo) as wide
/// as the tile, a title and a subtitle under it. Both texts take one line (the
/// title up to two from `kBigTextScale`), so every tile of a grid is
/// [footerExtent] taller than it is wide (give that to
/// `KCollectionGrid.footerExtent`).
///
/// [filled] draws the album card: a faint `onSurface` fill with rounded
/// corners around the cover and the texts, the cover inset by [filledInset]
/// and rounded by [filledCoverRadius] (concentric with the card), the texts
/// indented and the title bolder. Tap and hover ink cover the whole card.
/// Only a filled card takes a third line ([detail]), the playing / selected
/// states and a [coverBadge] (song grid): those look like the song rows
/// (playing stripe, selected tint, the cover check of `KMediaCard`).
///
/// The cover is drawn by [coverBuilder] with the side it may use, so the
/// caller keeps the music types (cover files, seeds) and this widget the
/// layout.
class KGridCard extends StatelessWidget {
  const KGridCard({
    super.key,
    required this.coverBuilder,
    required this.title,
    this.subtitle,
    this.circle = false,
    this.filled = false,
    this.detail,
    this.current = false,
    this.currentLabel,
    this.selected = false,
    this.selecting = false,
    this.dimmed = false,
    this.broken = false,
    this.detailStrong = false,
    this.detailAccent = false,
    this.coverBadge,
    this.semanticsNote,
    this.onTap,
    this.onLongPress,
    this.onMenu,
    this.menuLabel,
  }) : assert(onMenu == null || menuLabel != null, 'onMenu needs menuLabel'),
       assert(!(circle && filled), 'a round photo has no card'),
       assert(
         filled ||
             (detail == null &&
                 !current &&
                 !selected &&
                 !selecting &&
                 !dimmed &&
                 !broken &&
                 coverBadge == null),
         'only a filled card has a third line, states and a badge',
       );

  /// Draws the cover in a square of the given side.
  final Widget Function(BuildContext context, double side) coverBuilder;
  final String title;
  final String? subtitle;

  /// Round photo: the title and subtitle are centred.
  final bool circle;

  /// Album card: fill around the cover and texts (see the class doc).
  final bool filled;

  /// Third text line under [subtitle] (filled cards only; the song grid's
  /// `album • length`). Give the same to [footerExtent].
  final String? detail;

  /// The item is the one playing: stripe beside the text and primary title unless selected.
  final bool current;

  /// Screen-reader text for [current] (for example "Now playing").
  final String? currentLabel;

  /// The item is in a multi-select: the selected tint and the cover check.
  final bool selected;

  /// A multi-select is active: unselected covers show the ring.
  final bool selecting;

  /// Unavailable item (an online song whose source cannot play now): the
  /// cover fades and the text takes the disabled ink, still tappable.
  final bool dimmed;

  /// The item cannot play and will not until the user acts (its plugin was
  /// removed): dimmed, and the [detail] line is in the error colour. Same
  /// meaning as `KMediaCard.broken`.
  final bool broken;

  /// Same meaning as `KMediaCard.line3Strong`, for [detail].
  final bool detailStrong;

  /// Same meaning as `KMediaCard.line3Accent`, for [detail].
  final bool detailAccent;

  /// Small control at the cover's bottom-end corner, on a round backing the
  /// card draws (the song grid's heart). Null shows none.
  final Widget? coverBadge;

  /// An extra sentence for screen readers only, never drawn (for example
  /// "Nguồn: Audius" on an online card). Read after the label and value.
  final String? semanticsNote;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Opens the item's menu. The card has no ⋮ button: the caller wraps it in
  /// a context region (long press, right click); this gives screen readers
  /// the same menu as a custom action named [menuLabel].
  final VoidCallback? onMenu;

  /// Name of the screen-reader menu action (needed with [onMenu]).
  final String? menuLabel;

  /// Corner radius of the cover a [filled] card's caller draws: the card's
  /// radius less [filledInset], so both curves are concentric.
  static const BorderRadius filledCoverRadius = KRadius.xs;

  /// Space between a [filled] card's edge and its cover.
  static const double filledInset = KSpace.x1;

  static const double _titleSize = 14;
  static const double _subtitleSize = 12;
  static const double _lineHeight = 1.35;
  static const double _gap = KSpace.x2;

  // Filled card: titleSmall (14 / 20) and bodySmall (12 / 16) lines, the
  // texts indented 8 from the cover, 12 under the subtitle.
  static const double _filledTitleHeight = 20 / 14;
  static const double _filledSubtitleHeight = 16 / 12;
  static const double _filledTextInset = KSpace.x2;
  static const double _filledBottom = KSpace.x3;
  static const BorderRadius _filledRadius = KRadius.sm;
  static const double _badgeInset = 6;

  /// Height of one text line, a whole dp as the paragraph's own: in a shorter
  /// box it is clipped, and the marks on Vietnamese capitals go first.
  static double _lineExtent(TextScaler scaler, double size, double height) =>
      (scaler.scale(size) * height).ceilToDouble();

  /// Height of the tile beyond its width for [scaler]: gap, title line,
  /// subtitle line; when [filled], also the card's padding (its cover is
  /// `2 * filledInset` narrower than the tile, so that part is subtracted).
  static double footerExtent(
    TextScaler scaler, {
    bool filled = false,
    bool detail = false,
  }) {
    final titleLines = isBigText(scaler) ? 2 : 1;
    if (!filled) {
      return _gap +
          _lineExtent(scaler, _titleSize, _lineHeight) * titleLines +
          _lineExtent(scaler, _subtitleSize, _lineHeight);
    }
    // Top inset + cover = tile width - filledInset; then gap, lines, bottom.
    return _gap +
        _lineExtent(scaler, _titleSize, _filledTitleHeight) * titleLines +
        _lineExtent(scaler, _subtitleSize, _filledSubtitleHeight) *
            (detail ? 2 : 1) +
        _filledBottom -
        filledInset;
  }

  @override
  Widget build(BuildContext context) {
    final menuLabel = this.menuLabel;
    return Semantics(
      button: onTap != null,
      selected: filled && (selected || selecting) ? selected : null,
      value: current ? currentLabel : null,
      hint: semanticsNote,
      customSemanticsActions: onMenu == null || menuLabel == null
          ? null
          : {CustomSemanticsAction(label: menuLabel): onMenu!},
      child: filled ? _filledCard(context) : _plainCard(context),
    );
  }

  Widget _plainCard(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final align = circle ? TextAlign.center : TextAlign.start;
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      borderRadius: KRadius.md,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final side = constraints.maxWidth;
          return Column(
            crossAxisAlignment: circle
                ? CrossAxisAlignment.center
                : CrossAxisAlignment.start,
            children: [
              SizedBox.square(
                dimension: side,
                child: coverBuilder(context, side),
              ),
              const SizedBox(height: _gap),
              _line(
                context,
                title,
                align,
                textTheme.bodyMedium?.copyWith(
                  fontSize: _titleSize,
                  height: _lineHeight,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface,
                ),
                maxLines: isBigText(MediaQuery.textScalerOf(context)) ? 2 : 1,
              ),
              _line(
                context,
                subtitle ?? '',
                align,
                textTheme.bodySmall?.copyWith(
                  fontSize: _subtitleSize,
                  height: _lineHeight,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _filledCard(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final brightness = Theme.of(context).brightness;
    const shape = RoundedRectangleBorder(borderRadius: _filledRadius);
    final dim = dimmed || broken;
    // Same colours as a song row in the same state.
    final colors = KRowColors.mediaInk(
      scheme,
      brightness,
      current: current,
      selected: selected,
      dimmed: dim,
    );
    final detail = this.detail;
    final badge = coverBadge;
    final fill = selected
        ? KRowColors.selected(scheme, brightness)
        : scheme.onSurface.withValues(alpha: 0.06);
    return Material(
      color: fill,
      shape: shape,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        customBorder: shape,
        child: Padding(
          padding: const EdgeInsets.only(
            top: filledInset,
            bottom: _filledBottom,
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final side = constraints.maxWidth - 2 * filledInset;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: filledInset,
                    ),
                    child: SizedBox.square(
                      dimension: side,
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: AnimatedOpacity(
                              opacity: dim ? .5 : 1,
                              duration: MediaQuery.disableAnimationsOf(context)
                                  ? Duration.zero
                                  : KMotion.fast,
                              child: coverBuilder(context, side),
                            ),
                          ),
                          if (selected || selecting)
                            Positioned.fill(
                              child: KMediaCardCoverCheck(
                                circle: false,
                                selected: selected,
                                selecting: selecting,
                                radius: filledCoverRadius,
                              ),
                            ),
                          if (badge != null)
                            PositionedDirectional(
                              end: _badgeInset,
                              bottom: _badgeInset,
                              child: Opacity(
                                opacity: dim ? .5 : 1,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: scheme.surface.withValues(
                                      alpha: 0.78,
                                    ),
                                  ),
                                  child: badge,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: _gap),
                  Stack(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: filledInset + _filledTextInset,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            kMediaTitle(
                              context,
                              color: colors.title,
                              fill: fill,
                              builder: (titleInk) => _line(
                                context,
                                title,
                                TextAlign.start,
                                textTheme.titleSmall?.copyWith(
                                  fontSize: _titleSize,
                                  height: _filledTitleHeight,
                                  fontWeight: FontWeight.w700,
                                  color: titleInk,
                                ),
                                maxLines:
                                    isBigText(MediaQuery.textScalerOf(context))
                                    ? 2
                                    : 1,
                              ),
                            ),
                            // The error ink goes by slot: the two lines can
                            // read the same.
                            for (final (i, line) in [
                              subtitle ?? '',
                              ?detail,
                            ].indexed)
                              _line(
                                context,
                                line,
                                TextAlign.start,
                                textTheme.bodySmall?.copyWith(
                                  fontSize: _subtitleSize,
                                  height: _filledSubtitleHeight,
                                  color: broken && i == 1
                                      ? scheme.error
                                      : detailStrong && i == 1
                                      ? colors.ink
                                      : detailAccent && i == 1
                                      ? scheme.primary
                                      : colors.soft,
                                  fontWeight: detailStrong && i == 1
                                      ? FontWeight.w700
                                      : null,
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (current) const KMediaPlayingStripe(footer: true),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  /// One text line, exactly [_lineExtent] tall: a fallback font (CJK
  /// titles on Android) has taller metrics than the theme font and would
  /// make the line, and so the card, taller than [footerExtent]. The box is
  /// sized too: the paragraph rounds its strut to a whole dp.
  static Widget _line(
    BuildContext context,
    String text,
    TextAlign align,
    TextStyle? style, {
    int maxLines = 1,
  }) {
    final line = Text(
      text,
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      textAlign: align,
      style: style,
      strutStyle: style == null
          ? null
          : StrutStyle.fromTextStyle(style, forceStrutHeight: true),
    );
    if (style == null) return SizedBox(width: double.infinity, child: line);
    final extent = _lineExtent(
      MediaQuery.textScalerOf(context),
      style.fontSize!,
      style.height!,
    );
    // A short title of two allowed lines takes one, so the subtitle follows.
    return ConstrainedBox(
      constraints: BoxConstraints(
        minWidth: double.infinity,
        minHeight: maxLines == 1 ? extent : 0,
        maxHeight: extent * maxLines,
      ),
      child: line,
    );
  }
}
