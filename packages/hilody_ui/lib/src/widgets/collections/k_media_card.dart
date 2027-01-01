import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../icons/k_icons.dart';
import '../../layout/form_factor.dart';
import '../../theme/k_row_colors.dart';
import '../../tokens/k_icon_size.dart';
import '../../tokens/k_motion.dart';
import '../../tokens/k_space.dart';
import '../k_cover.dart';
import '../k_gap.dart';
import '../k_icon_button.dart';
import '../media/k_play_mark.dart';
import 'k_end_hit_extension.dart';
import 'k_media_card_frame.dart';
import 'k_media_card_number.dart';
import 'k_media_card_right_column.dart';
import 'k_media_card_text.dart';
import 'k_row_number_style.dart';

export 'k_media_card_text.dart' show KMediaCardMetrics;

/// Look of a [KMediaCard].
enum KMediaCardStyle {
  /// [flat] on the mobile shell, [card] on desktop.
  auto,

  /// Rounded tonal card; the list supplies the outer side space.
  card,

  /// Full-width row: no radius, the neutral fill (or the playing / selected
  /// colour), own 8 dp side padding (the same as a card).
  flat,
}

/// Row card of every media list: song, album track, queue, selection panel,
/// album, artist, folder, genre and language.
///
/// Slot order, left to right: [leading] (cover, with the selection mark) ·
/// text · [top] / [bottom] · [onAction] (play) · [accessory] (drag handle) ·
/// [trailing] (the ⋮).
/// The [trailing] button is always visible; only the play button appears on
/// hover or focus on desktop. Every button is a [KIconButton] that takes its
/// colours from the card (own ink on a tinted card). The end padding right of
/// the [trailing] button belongs to that button, and the few dp between the
/// right column, play button, accessory and ⋮ take a tap without acting, so a
/// near miss next to a button never plays the row.
///
/// Three text lines are always reserved (an empty line keeps its room) so all
/// cards of a list are the same height; [extentOf] gives that height without
/// laying anything out, in every [KMediaCardStyle]. Music-type-free: the
/// caller passes the cover as [leading] and every string.
/// With [loading] the lines show placeholder bars at the same height and a
/// null [leading] becomes a cover-sized placeholder block (round with
/// [circleLeading]).
class KMediaCard extends StatefulWidget {
  const KMediaCard({
    super.key,
    required this.title,
    this.titleLabel,
    this.titleLines = 1,
    this.titleWraps = false,
    this.line3Splits = false,
    this.line2,
    this.line3,
    this.line3Leading,
    this.leading,
    this.position,
    this.ranked = false,
    this.positionMax,
    this.playMark = KPlayMark.playing,
    this.circleLeading = false,
    this.top,
    this.bottom,
    this.accessory,
    this.trailing,
    this.onAction,
    this.actionEnabled = true,
    this.actionIcon = KIcons.play,
    this.actionLabel,
    this.current = false,
    this.currentLabel,
    this.selected = false,
    this.selecting = false,
    this.coverMark = true,
    this.announceSelected = true,
    this.dimmed = false,
    this.semanticsNote,
    this.missing = false,
    this.broken = false,
    this.line3Strong = false,
    this.line3Error = false,
    this.line3Accent = false,
    this.editing = false,
    this.onTap,
    this.onLongPress,
    this.loading = false,
    this.style = KMediaCardStyle.auto,
    this.filled = true,
    this.startInset = 0,
  }) : assert(
         onAction == null || actionLabel != null,
         'the play button needs a label for its tooltip and screen reader',
       );

  final String title;

  /// Small tag after the title (for example "auto-detected").
  final String? titleLabel;

  /// 1 (default) or 2. Two lines let a long name (a chain of folders) wrap;
  /// they take the room of the title and [line2], which is then not shown, so
  /// the card keeps its height.
  final int titleLines;

  /// With one title line, no [line3] and a title that does not fit: the title
  /// takes two lines and [line2] moves to the third, at the same card height.
  final bool titleWraps;

  /// At a text size above the normal one, a [line3] of two parts ("a · b")
  /// that does not fit takes the second line too: "a" there and "b" under it,
  /// at the same card height. [line2] is then not shown.
  final bool line3Splits;
  final String? line2;
  final String? line3;

  /// A small mark before [line3] (see [KMediaCardText.line3Leading]); its
  /// text is part of the row's screen-reader label.
  final Widget? line3Leading;

  /// The cover only (56 dp).
  final Widget? leading;

  /// The row's number: track number or rank, 1-based. Null means the list has
  /// no numbers (the cover is kept in both number styles); 0 means a numbered
  /// list whose row has no number (no badge; an empty column, so the row lines
  /// up with its neighbours). A numbered row draws the number itself, as a
  /// badge on the [leading] cover or in a column in place of it, by the
  /// [KRowNumberStyleScope]; the style is read only when this is not null.
  final int? position;

  /// [position] is a rank in a chart: the first three are emphasised, and the
  /// badge stays on a [missing] row.
  final bool ranked;

  /// The largest number of the list: sizes the number column, so every row
  /// lines up (defaults to [position]).
  final int? positionMax;

  /// What the number column shows for the [current] row: dancing bars, still
  /// low bars while it loads, or the play glyph while it is paused.
  final KPlayMark playMark;

  /// Key of the cover badge (tests and callers find it by this).
  static const Key numberBadgeKey = ValueKey('media-card-number-badge');

  /// Key of the number column.
  static const Key numberColumnKey = ValueKey('media-card-number-column');

  /// The leading is round (artists): the selection check is clipped to match.
  final bool circleLeading;

  /// Right column, upper slot (duration).
  final Widget? top;

  /// Right column, lower slot: an icon button (a `KIconSize.sm` icon). The
  /// pair is laid out from its measured size, so a button with vertical
  /// padding and a bare icon both put the [top] text 2 dp above the icon; the
  /// text is drawn into the box's empty upper padding and ignores the pointer.
  final Widget? bottom;

  /// After the play button, before [trailing] (the drag handle of a reorderable
  /// row).
  final Widget? accessory;

  /// Last slot (the "more" button); always visible.
  final Widget? trailing;

  /// Plain play icon (no disc): always on the mobile shell, on hover or focus
  /// on desktop.
  final VoidCallback? onAction;

  /// False keeps the play button visible but disabled (nothing to play).
  final bool actionEnabled;
  final IconData actionIcon;
  final String? actionLabel;

  /// Playing track: a leading stripe and a primary title unless selected.
  final bool current;

  /// Screen-reader text for [current] (for example "Now playing"), so the
  /// state is not conveyed by colour alone.
  final String? currentLabel;

  /// In the multi-select set: tinted `KRowColors.selected` (pickers, with
  /// `coverMark` false, keep `secondaryContainer`), check on the cover.
  final bool selected;

  /// A multi-select is active: unselected covers show the ring mark.
  final bool selecting;

  /// Draws the selection mark (disc + tick, ring) over the cover. Only the
  /// multi-select of items uses it; pickers say `false` and mark the choice
  /// with the tint and a plain tick in [trailing].
  final bool coverMark;

  /// Exposes [selected] to screen readers. A multi-choice picker says `false`
  /// and reports its tick as `checked` on the row instead.
  final bool announceSelected;

  /// Unavailable item: dimmed, still tappable.
  final bool dimmed;

  /// An extra sentence for screen readers only, never drawn (for example
  /// "Nguồn: Audius" on an online row). Read after the card's label and value.
  final String? semanticsNote;

  /// The item's file is gone: dashed outline, dimmed, [line3] in the error
  /// colour. Still tappable; combines with [selected] and [current].
  final bool missing;

  /// The item cannot play and will not until the user acts (an online song
  /// whose plugin was removed): dimmed, [line3] in the error colour, no
  /// outline. Unlike [missing] the number stays. [missing] wins when both are
  /// set.
  final bool broken;

  /// [line3] is bold and in the row's title ink: why the current song stopped,
  /// on a row that is not dimmed.
  final bool line3Strong;

  /// [line3] in the error colour on a row that otherwise looks as usual.
  final bool line3Error;

  /// [line3] in the accent colour: where the playing song comes from.
  final bool line3Accent;

  /// The row of a list in edit mode: focusable by Tab and by click although it
  /// has no tap action (no tap callback runs); the focus ring shows while it
  /// has focus.
  final bool editing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Show placeholder bars in place of the text; [title] may be empty.
  final bool loading;

  /// See [KMediaCardStyle].
  final KMediaCardStyle style;

  /// Extra room before the content, inside the fill and the tap area.
  final double startInset;

  /// Draws the neutral row fill (`KRowColors.fill`) in both styles. False for
  /// rows that sit on a surface of their own (the selection panel): flat
  /// transparent, or `surfaceContainerLow` as a card.
  final bool filled;

  /// Space below a card.
  static const double gap = KSpace.x1;

  /// Horizontal padding of a row, flat or card, at both ends. The end part
  /// belongs to the trailing button.
  static const double sidePadding = KSpace.x2;
  static const double coverSize = 56;

  /// Least width of the number column of a numbered row; the gap after it is
  /// 8 dp. Wider for a number with many digits at a large text scale.
  static const double numberWidth = 40;
  static const double _padV = 10;
  static const BorderRadius _radius = BorderRadius.all(Radius.circular(14));

  /// Corner radius of a song or album cover inside a card.
  static const BorderRadius coverRadius = BorderRadius.all(Radius.circular(10));

  /// Laid-out height of a card plus [gap], for a fixed list extent.
  /// Assumes a 56 dp leading (the cover); pass
  /// `hasLeading: false` for cards without one.
  static double extentOf(TextScaler scaler, {bool hasLeading = true}) =>
      (hasLeading && coverSize > KMediaCardMetrics.textBlock(scaler)
          ? coverSize
          : KMediaCardMetrics.textBlock(scaler)) +
      2 * _padV +
      gap;

  @override
  State<KMediaCard> createState() => _KMediaCardState();
}

/// Tells a [KMediaCard.line3Leading] whether its row is highlighted (the
/// current one or a selected one), so it can take the row's text colour.
class KMediaRowHighlight extends InheritedWidget {
  const KMediaRowHighlight({
    super.key,
    required this.highlighted,
    required super.child,
  });

  final bool highlighted;

  /// False outside a media card.
  static bool of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<KMediaRowHighlight>()
          ?.highlighted ??
      false;

  @override
  bool updateShouldNotify(KMediaRowHighlight oldWidget) =>
      highlighted != oldWidget.highlighted;
}

class _KMediaCardState extends State<KMediaCard> {
  /// Set once the card is selected or a selection is active. Until then no
  /// cover overlay is mounted (most lists never select); afterwards it stays
  /// mounted so the off animation plays when the selection ends.
  bool _everActive = false;

  bool get _dim => widget.dimmed || widget.missing || widget.broken;

  @override
  Widget build(BuildContext context) {
    // Idempotent latch, derived from the widget: no setState needed.
    _everActive = _everActive || widget.selected || widget.selecting;
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final scaler = MediaQuery.textScalerOf(context);
    final mobile = FormFactor.of(context) == FormFactor.mobile;
    final flat =
        widget.style == KMediaCardStyle.flat ||
        (widget.style == KMediaCardStyle.auto && mobile);
    final brightness = Theme.of(context).brightness;
    // Only the multi-select of items uses the selected pair; pickers keep the
    // container colours.
    // Computed only where used: a plain filled row never does the dark-theme
    // colour work.
    Color selectedFill() => widget.coverMark
        ? KRowColors.selected(scheme, brightness)
        : scheme.secondaryContainer;
    final background = widget.selected
        ? selectedFill()
        : widget.filled
        ? KRowColors.fill(Theme.of(context).brightness)
        : flat
        // Same hue at alpha 0, so selecting fades the tint in without a grey
        // pass (lerping from 0x00000000 would go through grey).
        ? selectedFill().withValues(alpha: 0)
        : scheme.surfaceContainerLow;
    final (:title, :ink, :soft) = KRowColors.mediaInk(
      scheme,
      brightness,
      current: widget.current,
      selected: widget.selected,
      dimmed: _dim,
      picker: !widget.coverMark,
    );

    // Height of the row content: the right column and the tap absorbers fill it.
    final numbered = widget.position != null;
    final column =
        numbered && KRowNumberStyleScope.of(context) == KRowNumberStyle.column;
    final rowHeight = widget.leading != null || numbered || widget.loading
        ? math.max(KMediaCard.coverSize, KMediaCardMetrics.textBlock(scaler))
        : KMediaCardMetrics.textBlock(scaler);
    // A loading card without a cover still draws a cover-sized block.
    final leading = column
        ? null
        : widget.leading ??
              (widget.loading
                  ? KCover.loading(
                      size: KMediaCard.coverSize,
                      radius: KMediaCard.coverRadius,
                      circle: widget.circleLeading,
                    )
                  : null);

    // The cover badge: not on a selected row, a loading row, a row without a
    // number, nor on a missing track's number (a missing rank keeps it).
    final showBadge =
        !column &&
        leading != null &&
        !widget.loading &&
        !widget.selected &&
        kHasRowNumber(widget.position) &&
        !(widget.missing && !widget.ranked);
    final numberWidth = column
        ? kMediaCardNumberColumnWidth(
            context,
            widest: math.max(widget.positionMax ?? 0, widget.position!),
            minWidth: KMediaCard.numberWidth,
          )
        : 0.0;
    // The mark of a dimmed, selected card stays fully opaque: it is drawn
    // over the dimmed card, on the cover's (or number column's) spot.
    final markOutsideDim =
        widget.coverMark &&
        _dim &&
        widget.selected &&
        (leading != null || column);

    Widget fade(Widget child) => AnimatedOpacity(
      opacity: _dim ? .5 : 1,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : KMotion.fast,
      child: child,
    );
    final side = KMediaCard.sidePadding;
    Widget content(bool engaged) => Padding(
      // With a trailing button the end padding belongs to that button (see
      // KEndHitExtension), so a tap right of it is not a tap on the row.
      padding: EdgeInsetsDirectional.fromSTEB(
        side + widget.startInset,
        KMediaCard._padV,
        widget.trailing != null ? 0 : side,
        KMediaCard._padV,
      ),
      child: Row(
        children: [
          if (column) ...[
            fade(
              KMediaCardNumberColumn(
                key: KMediaCard.numberColumnKey,
                position: widget.position!,
                width: numberWidth,
                height: rowHeight,
                ranked: widget.ranked,
                current: widget.current,
                mark: widget.playMark,
                selecting: widget.coverMark && widget.selecting,
                selected: widget.coverMark && widget.selected,
                hidden: markOutsideDim,
                color: soft,
                ink: ink,
              ),
            ),
            const KGap(KSpace.x2),
          ],
          if (leading != null) ...[
            fade(
              Stack(
                children: [
                  SizedBox(
                    width: KMediaCard.coverSize,
                    height: KMediaCard.coverSize,
                    child: Center(child: leading),
                  ),
                  // A dimmed card draws its mark outside the dim, below.
                  if (widget.coverMark &&
                      _everActive &&
                      !(_dim && widget.selected))
                    Positioned.fill(
                      child: KMediaCardCoverCheck(
                        circle: widget.circleLeading,
                        selected: widget.selected,
                        selecting: widget.selecting,
                      ),
                    ),
                  if (showBadge)
                    KMediaCardCoverBadge(
                      key: KMediaCard.numberBadgeKey,
                      number: widget.position!,
                      ranked: widget.ranked,
                    ),
                ],
              ),
            ),
            const KGap(KSpace.x3),
          ],
          Expanded(
            child: kMediaTitle(
              context,
              color: title,
              fill: background,
              builder: (titleInk) => KMediaCardText(
                title: widget.title,
                titleLabel: widget.titleLabel,
                titleLines: widget.titleLines,
                titleWraps: widget.titleWraps,
                line3Splits: widget.line3Splits,
                line2: widget.line2,
                line3: widget.line3,
                line3Leading: widget.line3Leading == null
                    ? null
                    : KMediaRowHighlight(
                        highlighted: widget.current || widget.selected,
                        child: widget.line3Leading!,
                      ),
                line3Color: widget.missing || widget.broken || widget.line3Error
                    ? scheme.error
                    : widget.line3Strong
                    ? ink
                    : widget.line3Accent
                    ? scheme.primary
                    : null,
                line3Strong: widget.line3Strong,
                ink: titleInk,
                soft: soft,
                loading: widget.loading,
                barColor: scheme.surfaceContainerHighest,
              ),
            ),
          ),
          if (widget.top != null || widget.bottom != null) ...[
            _TapAbsorber(width: KSpace.x2, height: rowHeight),
            // As high as the cover, so the button in [bottom] fits.
            KMediaCardRightColumn(
              height: rowHeight,
              topLine:
                  scaler.scale(textTheme.labelSmall?.fontSize ?? 11) * 1.45,
              top: widget.top == null
                  ? null
                  : IgnorePointer(
                      child: DefaultTextStyle.merge(
                        style: textTheme.labelSmall?.copyWith(color: soft),
                        child: widget.top!,
                      ),
                    ),
              bottom: widget.bottom == null ? null : fade(widget.bottom!),
            ),
          ],
          if (widget.onAction != null) ...[
            _TapAbsorber(width: KSpace.x2, height: rowHeight),
            KMediaCardRevealed(
              visible: mobile || engaged,
              child: KIconButton(
                tooltip: widget.actionLabel ?? '',
                size: KIconSize.sm,
                padding: const EdgeInsets.all(KSpace.x2),
                onPressed: widget.actionEnabled ? widget.onAction : null,
                icon: widget.actionIcon,
              ),
            ),
          ],
          if (widget.accessory != null) fade(widget.accessory!),
          if (widget.trailing != null) ...[
            if (widget.accessory != null)
              _TapAbsorber(width: KSpace.x1, height: rowHeight),
            fade(KEndHitExtension(extent: side, child: widget.trailing!)),
          ],
        ],
      ),
    );

    Widget card(Widget dimmedCard) => Stack(
      fit: StackFit.passthrough,
      children: [
        dimmedCard,
        if (widget.current) const KMediaPlayingStripe(),
        // Always a Stack, the mark its last child, so the card keeps its
        // slot when the mark comes and goes.
        if (markOutsideDim)
          PositionedDirectional(
            start: KMediaCard.sidePadding + widget.startInset,
            // The cover (or column) is centred in the row, which is as high
            // as the taller of the cover and the text block.
            top: KMediaCard._padV,
            width: column ? numberWidth : KMediaCard.coverSize,
            height: rowHeight,
            child: IgnorePointer(
              child: column
                  ? KMediaCardNumberMark(width: numberWidth, height: rowHeight)
                  : Center(
                      child: SizedBox.square(
                        dimension: KMediaCard.coverSize,
                        child: KMediaCardCoverCheck(
                          circle: widget.circleLeading,
                          selected: true,
                          selecting: true,
                        ),
                      ),
                    ),
            ),
          ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: KMediaCard.gap),
      // A skeleton row carries no information: no semantics node at all.
      child: ExcludeSemantics(
        excluding: widget.loading,
        child: Semantics(
          selected: widget.announceSelected ? widget.selected : null,
          value: widget.current ? widget.currentLabel : null,
          hint: widget.semanticsNote,
          child: card(
            KMediaCardFrame(
              background: background,
              ink: ink,
              soft: soft,
              radius: flat ? BorderRadius.zero : KMediaCard._radius,
              missing: widget.missing,
              focusable: widget.editing,
              onTap: widget.onTap,
              onLongPress: widget.onLongPress,
              builder: (context, engaged) => content(engaged),
            ),
          ),
        ),
      ),
    );
  }
}

/// The gap between two row slots: takes a tap without doing anything, so a
/// near miss beside a button does not reach the row's own tap. Not announced.
class _TapAbsorber extends StatelessWidget {
  const _TapAbsorber({required this.width, required this.height});

  final double width;
  final double height;

  static void _ignore() {}

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _ignore,
      child: SizedBox(width: width, height: height),
    ),
  );
}
