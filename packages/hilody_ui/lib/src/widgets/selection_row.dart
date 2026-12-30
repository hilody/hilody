import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../layout/form_factor.dart';
import '../theme/k_row_colors.dart';
import '../tokens/k_icon_size.dart';
import '../tokens/k_layout.dart';
import '../tokens/k_motion.dart';
import '../tokens/k_shape.dart';
import '../tokens/k_space.dart';
import 'k_check_mark.dart';
import 'collections/k_media_card.dart';
import 'k_gap.dart';
import 'k_icon_button.dart';
import 'k_icon_button_scope.dart';
import 'k_inset_shape.dart';
import 'k_row_edges.dart';
import 'k_row_fade.dart';
import 'pro_badge.dart';
import 'selection_action_row.dart';
import 'selection_row_trailing.dart';

/// A small action at the end of a [SelectionRow] (a ✕ that removes the
/// option). It sits inside the row, so the row's tint covers it; tapping it
/// never selects the row.
///
/// [quiet] actions show on the desktop shell only while the row is hovered,
/// has focus inside it or is selected (their slot stays, so titles do not
/// shift); touch shells always show them. A non-null [toggled] makes it a
/// toggle button (a pin): on in `primary`, off dimmed.
class SelectionRowAction {
  const SelectionRowAction({
    required IconData this.icon,
    required String this.tooltip,
    required this.onPressed,
    this.quiet = false,
    this.toggled,
    this.selectedIcon,
  }) : label = null;

  /// A small text button ("Thử lại") at the end of the row. Same look as the
  /// text actions beside lyrics status lines; always shown, never quiet. It is
  /// inert while the row is disabled.
  const SelectionRowAction.text({
    required String this.label,
    required this.onPressed,
  }) : icon = null,
       tooltip = null,
       quiet = false,
       toggled = null,
       selectedIcon = null;

  /// Glyph of an icon action; null for a [SelectionRowAction.text].
  final IconData? icon;

  /// Tooltip of an icon action; null for a text action.
  final String? tooltip;

  /// Text of a text action; null for an icon action.
  final String? label;

  /// Shown only on hover / focus / selection on the desktop shell.
  final bool quiet;

  /// Null: a plain button. Otherwise the toggle state (semantics included).
  final bool? toggled;

  /// Glyph while [toggled] is true; [icon] when null.
  final IconData? selectedIcon;

  /// Null: shown dimmed and inert.
  final VoidCallback? onPressed;
}

/// Largest share of a row's width a text action may take.
const double _textActionShare = 0.45;

/// One option of a choice list, tonal rounded fill and bold title when
/// selected. No radio buttons.
///
/// Text row ([leading] null): a [KCheckMark] (ring / disc + tick) at the start,
/// single and multi choice alike. Icon row: the icon, no mark for a single
/// choice; with [multi] a [KCheckMarkStyle.plain] tick in a 24 slot on the
/// right (empty when unchosen, so titles keep their width). A single-choice
/// icon row of [alikeOptions] (pictures that look alike) gets that same plain
/// tick, because tint alone does not show the choice. The tint's edges follow
/// the host's [KRowEdges]: square and full width in a bottom sheet, rounded
/// and inset [KSpace.x2] elsewhere (see [KRowEdgesScope]). [multi] rows expose
/// checkbox semantics, others radio-group semantics.
class SelectionRow extends StatelessWidget {
  const SelectionRow({
    super.key,
    required this.title,
    required this.selected,
    this.subtitle,
    this.leading,
    this.enabled = true,
    this.multi = false,
    this.partial = false,
    this.plainMark = false,
    this.alikeOptions = false,
    this.dense = false,
    this.autofocus = false,
    this.hint,
    this.onTap,
    this.onLongPress,
    this.customSemanticsActions,
    this.trailingAction,
    this.actions = const [],
    this.proLabel,
    this.problem = false,
    this.below,
  }) : action = false,
       disabledReason = null,
       opensMore = false,
       running = false,
       detailAtEnd = false,
       mediaTitle = null,
       mediaLine2 = null,
       mediaTag = null,
       circleCover = false;

  /// A start button, not a choice: it does its thing when tapped. No check
  /// mark, no selected / checked semantics (it has no `selected`, `multi`,
  /// `partial`, `plainMark` or `alikeOptions`). [subtitle] is its detail
  /// ("còn 2:48"): under the title on touch shells, on the same line to the
  /// right on desktop (the dense 40 / 36 geometry, chosen here from the
  /// shell). With [dense] true, the 40 / 36 dropdown geometry (detail on the
  /// same line to the right, `bodyMedium`, `onSurfaceVariant` icon, no outer
  /// gutter) is used on every form factor. [disabledReason] and [opensMore]
  /// are described on their fields; [running] makes it the card that leads
  /// back to what is already running. Keyboard focus draws the 2 dp `primary`
  /// ring around the visible shape.
  const SelectionRow.action({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.enabled = true,
    this.dense = false,
    this.autofocus = false,
    this.hint,
    this.onTap,
    this.disabledReason,
    this.opensMore = false,
    this.running = false,
    this.detailAtEnd = false,
  }) : action = true,
       selected = false,
       multi = false,
       partial = false,
       plainMark = false,
       alikeOptions = false,
       mediaTitle = null,
       mediaLine2 = null,
       mediaTag = null,
       circleCover = false,
       onLongPress = null,
       customSemanticsActions = null,
       trailingAction = null,
       actions = const [],
       proLabel = null,
       problem = false,
       below = null;

  /// A row with a cover (song, album, artist, playlist, image): the library's
  /// [KMediaCard] row (size, cover, text styles, padding, gap below) with the
  /// selection on top, so a change to library rows changes pickers too. Single
  /// choice of [alikeOptions] covers and [multi] rows get the plain tick on
  /// the right, like icon rows. [cover] is the 56 dp cover widget.
  const SelectionRow.media({
    super.key,
    required String this.mediaTitle,
    required Widget cover,
    required this.selected,
    this.mediaLine2,
    this.mediaTag,
    this.circleCover = false,
    this.enabled = true,
    this.multi = false,
    this.partial = false,
    this.alikeOptions = false,
    this.autofocus = false,
    this.hint,
    this.onTap,
  }) : title = const SizedBox.shrink(),
       subtitle = null,
       leading = cover,
       plainMark = false,
       dense = false,
       action = false,
       disabledReason = null,
       opensMore = false,
       running = false,
       detailAtEnd = false,
       onLongPress = null,
       customSemanticsActions = null,
       trailingAction = null,
       actions = const [],
       proLabel = null,
       problem = false,
       below = null;

  /// Set only by [SelectionRow.media]: the card's title, second line and tag.
  final String? mediaTitle;
  final String? mediaLine2;
  final String? mediaTag;

  /// The cover is round (artists).
  final bool circleCover;

  final Widget title;
  final Widget? subtitle;

  /// Icon or logo; omit it and the text starts at the edge.
  final Widget? leading;
  final bool selected;

  /// A disabled row is dimmed and ignores taps.
  final bool enabled;

  /// One of several choices (checkbox semantics) instead of one of a group.
  final bool multi;

  /// Dash instead of tick: some, not all, of what this row stands for is
  /// chosen. Only meaningful with [multi].
  final bool partial;

  /// Icon-row layout without an icon of its own (the select-all row of an
  /// icon list): plain tick on the right, nothing at the start.
  final bool plainMark;

  /// The options look alike (pictures), so tint alone is not enough to show
  /// the single choice: an icon row shows the plain tick on the right of the
  /// chosen row (empty slot on the others). No effect on text rows or [multi].
  final bool alikeOptions;

  /// Compact row of menus and dropdowns: `bodyMedium` text, 12 dp gaps, 12 dp
  /// side padding. 40 dp hit area on both shells, the visible shape (tint,
  /// hover, press, focus) is 36 dp, centred, with a transparent band above and
  /// below that still takes taps. Pass the icon at `KIconSize.sm`.
  final bool dense;

  /// A small action after the title (text and icon rows only), drawn inside
  /// the row so the selected / hover / pressed tint covers it.
  final SelectionRowAction? trailingAction;

  /// Several small actions after the title, in order (text and icon rows
  /// only), after [trailingAction] when both are given.
  final List<SelectionRowAction> actions;

  /// Non-null: the row is locked behind Pro. Leading, title and subtitle are
  /// dimmed to half, a [ProBadge] with this text follows them, the row still
  /// takes taps (the caller explains the lock) and its [actions] stay at full
  /// strength. With `enabled: false` it is dimmed and inert, badge included.
  final String? proLabel;

  /// The subtitle reports a problem: drawn in the error colour.
  final bool problem;

  /// Controls that belong to this row (text and icon rows only), under it and
  /// inside its tint, which shows while they do. Outside the row's tap area.
  /// They start at the title's edge. A [leading] is taken to be
  /// [KIconSize.md] wide.
  final Widget? below;

  /// Takes keyboard focus when its route opens (the chosen row of a menu).
  final bool autofocus;

  /// What choosing this row does or means: the row's accessible description
  /// (no visible text; the ⓘ explanation widget reads it later).
  final String? hint;
  final VoidCallback? onTap;

  /// A hold on the row (text and icon rows only) by [kHoldDevices], with the
  /// haptic of `KPressable`; the hold is then not a tap.
  final VoidCallback? onLongPress;

  /// Extra actions on the row's semantics node, for what a sighted user does
  /// with a hold or a right click.
  final Map<CustomSemanticsAction, VoidCallback>? customSemanticsActions;

  /// A start button, not a choice: it does its thing when tapped. No check
  /// mark, no selected / checked semantics (pass `selected: false`), the
  /// [subtitle] is its detail ("còn 2:48"): under the title on touch shells,
  /// on the same line to the right on desktop or when [dense] is true (both
  /// use the 40 / 36 geometry).
  final bool action;

  /// Why an action row cannot be used: the row is dimmed, skipped by arrow
  /// keys and Tab, and this text replaces its detail.
  final String? disabledReason;

  /// Opens a further screen, indicated by a trailing chevron.
  final bool opensMore;

  /// A tonal `primaryContainer` card with a trailing `›`: the way back to
  /// what is already running.
  final bool running;

  /// An action row that shows a value ("Model · gpt-5 ›"): [subtitle] sits at
  /// the end of the title's line on both shells and wraps there, and the row
  /// is at least 48 tall.
  final bool detailAtEnd;

  static const double _checkSlot = 24;

  // Not the InkWell's own long press: that one takes a mouse button too.
  Widget _withHold(BuildContext context, Widget row) {
    final hold = enabled ? onLongPress : null;
    if (hold == null) return row;
    return GestureDetector(
      supportedDevices: kHoldDevices,
      onLongPress: () {
        Feedback.forLongPress(context);
        HapticFeedback.selectionClick();
        hold();
      },
      child: row,
    );
  }

  Widget _withBelow(BuildContext context, Widget row, EdgeInsets padding) {
    row = _withHold(context, row);
    final below = this.below;
    if (below == null) return row;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row,
        Padding(padding: padding, child: below),
      ],
    );
  }

  Widget _buildMedia(BuildContext context, KRowEdges? edges) {
    final mixed = multi && partial;
    final showTick = multi || alikeOptions;
    return Semantics(
      enabled: enabled,
      hint: hint,
      inMutuallyExclusiveGroup: multi ? null : true,
      checked: multi && !mixed ? selected : null,
      mixed: mixed ? true : null,
      child: Padding(
        // A card's list supplies the outer side space; a flat row has none.
        padding: EdgeInsets.symmetric(horizontal: edges.sideGap),
        child: KMediaCard(
          title: mediaTitle!,
          titleLabel: mediaTag,
          line2: mediaLine2,
          leading: leading,
          circleLeading: circleCover,
          selected: selected,
          coverMark: false,
          announceSelected: !multi,
          filled: false,
          dimmed: !enabled,
          startInset: edges.mediaStartInset,
          style: edges.mediaStyle,
          trailing: showTick
              ? Padding(
                  padding: const EdgeInsets.only(right: KSpace.x2),
                  child: KCheckMark(
                    size: _checkSlot,
                    state: mixed
                        ? KCheckState.partial
                        : selected
                        ? KCheckState.on
                        : KCheckState.off,
                    style: KCheckMarkStyle.plain,
                  ),
                )
              : null,
          onTap: enabled ? onTap : null,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final brightness = Theme.of(context).brightness;
    final textTheme = Theme.of(context).textTheme;
    final mobile = FormFactor.of(context) == FormFactor.mobile;
    final textOnly = leading == null && subtitle == null;
    final minHeight = dense
        ? KLayout.dropdownRowHeight
        : (mobile && !textOnly
              ? KLayout.minTarget + KSpace.x2
              : KLayout.minTarget);
    // Transparent band above and below the visible shape of a dense row.
    final band = dense
        ? (KLayout.dropdownRowHeight - KLayout.dropdownRowVisible) / 2
        : 0.0;
    final gap = dense ? KSpace.x3 : KSpace.x4;
    final bodyStyle = dense ? textTheme.bodyMedium : textTheme.bodyLarge;
    final active = enabled && onTap != null;
    if (action) {
      return SelectionActionRow(
        title: title,
        subtitle: subtitle,
        leading: leading,
        disabledReason: disabledReason,
        enabled: enabled,
        dense: dense,
        opensMore: opensMore,
        running: running,
        detailAtEnd: detailAtEnd,
        autofocus: autofocus,
        hint: hint,
        onTap: onTap,
      );
    }
    final edges = KRowEdgesScope.maybeOf(context);
    if (mediaTitle != null) return _buildMedia(context, edges);
    final corners = edges.corners(KRadius.md);
    final iconLayout = leading != null || plainMark;
    final mixed = multi && partial;
    final state = mixed
        ? KCheckState.partial
        : selected
        ? KCheckState.on
        : KCheckState.off;
    final allActions = [?trailingAction, ...actions];
    final locked = proLabel != null;
    final disabledTitle = KRowColors.disabledTitle(scheme, brightness);
    final disabledSubtitle = KRowColors.disabledSubtitle(
      scheme,
      brightness,
      danger: problem,
    );
    final hasQuiet =
        mobile == false && allActions.any((action) => action.quiet);
    // Leading, title and subtitle of a Pro-locked row sit at half strength
    // while its badge and actions keep full strength.
    Widget dimLocked(Widget child) =>
        Opacity(opacity: locked && enabled ? 0.5 : 1, child: child);
    // Only a text action needs the row's width (to cap itself); a plain
    // LayoutBuilder would break the intrinsic width of anchored pickers.
    Widget rowOf(Widget Function(double maxWidth) build) =>
        allActions.any((a) => a.label != null)
        ? LayoutBuilder(builder: (_, box) => build(box.maxWidth))
        : build(double.infinity);
    final sidePadding = (dense ? KSpace.x3 : KSpace.x4) + edges.contentExtra;
    final tinted = selected || below != null;
    Widget rowBody(bool revealed) => Stack(
      children: [
        // Tint on the visible shape only; ink and focus use the same
        // inset shape, taps use the whole row.
        Positioned.fill(
          top: band,
          bottom: band,
          child: AnimatedContainer(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : KMotion.fast,
            decoration: ShapeDecoration(
              shape: KShape.of(corners),
              color: tinted
                  ? scheme.secondaryContainer
                  // Same hue at alpha 0: lerping to black (0x00000000)
                  // would pass through a grey on the way out.
                  : scheme.secondaryContainer.withValues(alpha: 0),
            ),
          ),
        ),
        _withBelow(
          context,
          Material(
            type: MaterialType.transparency,
            child: SelectionRowMarker(
              selected: selected,
              // A row is a choice: Space picks it, it is not play / pause.
              child: KIconButtonScope(
                child: InkWell(
                  customBorder: KInsetShape(KShape.of(corners), band),
                  // M3 state layers (8 % hover, 10 % press/focus of onSurface),
                  // as the mockups draw them; the theme default (4 %) is too
                  // faint to see on surfaceContainerHighest menus.
                  hoverColor: KRowColors.hover(scheme.onSurface),
                  focusColor: KRowColors.press(scheme.onSurface),
                  highlightColor: locked
                      ? Colors.transparent
                      : KRowColors.press(scheme.onSurface),
                  autofocus: autofocus,
                  onTap: active ? onTap : null,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: minHeight),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: sidePadding,
                        vertical: KSpace.x2,
                      ),
                      child: rowOf(
                        (maxWidth) => Row(
                          children: [
                            if (!iconLayout) ...[
                              KRowFade(
                                off: !enabled,
                                child: KCheckMark(
                                  size: _checkSlot,
                                  state: state,
                                ),
                              ),
                              const KGap(KSpace.x3),
                            ] else if (leading != null) ...[
                              dimLocked(
                                IconTheme.merge(
                                  data: IconThemeData(
                                    color: enabled
                                        ? scheme.onSurfaceVariant
                                        : KRowColors.disabledIcon(
                                            scheme,
                                            brightness,
                                          ),
                                  ),
                                  child: KRowFade(
                                    off: !enabled,
                                    child: leading!,
                                  ),
                                ),
                              ),
                              KGap(gap),
                            ],
                            Expanded(
                              child: dimLocked(
                                Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    DefaultTextStyle.merge(
                                      style: bodyStyle?.copyWith(
                                        color: enabled ? null : disabledTitle,
                                        fontWeight: selected
                                            ? FontWeight.w700
                                            : null,
                                      ),
                                      child: title,
                                    ),
                                    if (subtitle != null)
                                      DefaultTextStyle.merge(
                                        style: textTheme.bodySmall?.copyWith(
                                          color: enabled
                                              ? (problem
                                                    ? scheme.error
                                                    : scheme.onSurfaceVariant)
                                              : disabledSubtitle,
                                        ),
                                        child: subtitle!,
                                      ),
                                  ],
                                ),
                              ),
                            ),
                            if (proLabel case final label?) ...[
                              const KGap(KSpace.x2),
                              KRowFade(
                                off: !enabled,
                                child: ProBadge(label: label),
                              ),
                            ],
                            if (iconLayout &&
                                (multi ||
                                    (alikeOptions && leading != null))) ...[
                              const KGap(KSpace.x3),
                              KRowFade(
                                off: !enabled,
                                child: KCheckMark(
                                  size: _checkSlot,
                                  state: state,
                                  style: KCheckMarkStyle.plain,
                                ),
                              ),
                            ],
                            if (allActions.isNotEmpty)
                              SelectionRowActionZone(
                                // A text action never takes more than its share, so
                                // the title keeps a readable width at large text;
                                // its label wraps instead of being cut.
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxWidth:
                                        allActions.any((a) => a.label != null)
                                        ? maxWidth * _textActionShare
                                        : double.infinity,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: selectionRowActionButtons(
                                      allActions,
                                      dense: dense,
                                      revealed: revealed || !hasQuiet,
                                      rowEnabled: enabled,
                                      // The row's inner height: a text action
                                      // fills it and adds none.
                                      fillHeight: minHeight - 2 * KSpace.x2,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          EdgeInsets.fromLTRB(
            sidePadding + (leading == null ? 0 : KIconSize.md + gap),
            0,
            sidePadding,
            KSpace.x3,
          ),
        ),
      ],
    );
    return Semantics(
      enabled: enabled,
      hint: hint,
      selected: multi ? null : selected,
      inMutuallyExclusiveGroup: multi ? null : true,
      // Flutter asserts checked is unset while mixed.
      checked: multi && !mixed ? selected : null,
      mixed: mixed ? true : null,
      customSemanticsActions: customSemanticsActions,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: edges.sideGap),
        child: hasQuiet
            ? SelectionRowReveal(
                selected: selected,
                builder: (_, revealed) => rowBody(revealed),
              )
            : rowBody(true),
      ),
    );
  }
}

/// How a [KMediaCard] sits on a sheet or dialog that gives these edges.
extension KMediaCardEdges on KRowEdges? {
  /// Full-width sheet rows: the cover starts where the sheet's title does.
  double get mediaStartInset =>
      this == KRowEdges.fullBleed ? KSpace.x6 - KMediaCard.sidePadding : 0;

  KMediaCardStyle get mediaStyle => switch (this) {
    KRowEdges.fullBleed || KRowEdges.card => KMediaCardStyle.flat,
    KRowEdges.inset => KMediaCardStyle.card,
    null => KMediaCardStyle.auto,
  };
}
