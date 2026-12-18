import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../icons/k_icons.dart';
import '../../layout/form_factor.dart';
import '../../tokens/k_icon_size.dart';
import '../../tokens/k_shape.dart';
import '../../tokens/k_space.dart';
import '../k_gap.dart';
import '../k_press_surface.dart';
import 'dashed_outline.dart';
import 'k_seek_style_card.dart';
import 'k_seek_style_card_body.dart' show seekStyleCardHeight;
import 'k_seek_style_card_parts.dart' show SeekCardRowMetrics;

/// One card of a [KPreviewCardGroup]: a [preview] picture of the choice, its
/// [title] and a one-line [caption].
///
/// [fallback] puts a passive ★ before the title ([fallbackLabel] is what a
/// screen reader says for it), [selectedHint] is spoken on the card while it
/// is chosen, [onReselect] runs when the already chosen card is tapped again
/// (instead of choosing it once more).
class KPreviewOption<T> {
  const KPreviewOption({
    required this.value,
    required this.preview,
    required this.title,
    this.status,
    this.caption,
    this.customisable = true,
    this.fallback = false,
    this.fallbackLabel,
    this.selectedHint,
    this.onReselect,
    this.onLongPress,
    this.unreadable = false,
  }) : assert(
         !fallback || fallbackLabel != null,
         'a ★ needs the words a screen reader says for it',
       ),
       assert(
         customisable || !fallback,
         'the plain look has no ★: it belongs to the seek style look',
       ),
       assert(
         customisable || !unreadable,
         'the plain look has no unreadable state: it belongs to the seek '
         'style look',
       ),
       assert(
         customisable || status == null,
         'the plain look has no status line: it belongs to the seek style look',
       );

  final T value;
  final Widget preview;
  final String title;
  final String? status;
  final String? caption;

  /// Tapping the chosen card again opens its options (the seek style page).
  /// False is a plain preview choice: see [KSeekStyleCard.customisable].
  final bool customisable;
  final bool fallback;
  final String? fallbackLabel;
  final String? selectedHint;
  final VoidCallback? onReselect;
  final VoidCallback? onLongPress;

  /// The card shows the unreadable state (see [KSeekStyleCard.unreadable]).
  /// A tap always runs [onReselect] (the card never becomes the choice
  /// through the group) and the arrow keys only move focus over it.
  final bool unreadable;
}

/// A single choice made by how it looks (progress bar style, layout): cards
/// in a grid whose column count the group picks itself: 2 on the mobile
/// shell, 3 on the desktop shell, 1 from 200 % text ([columnsFor]); a group of
/// only plain options (`customisable` false) is always one column. Every card
/// is a [KSeekStyleCard]: the chosen one has a 2 px `primary` border and a
/// small tick badge (the seek style look; options with `customisable` false
/// get the plain look of [KSeekStyleCard] instead). Tapping chooses at once;
/// the arrow keys move the choice and the focus (only the focus with
/// [chooseOnArrows] false) while a card itself (not its ★ or action) has focus.
/// [compact] tightens the gap between cards (a picker panel). Needs at least
/// one option.
/// A trailing dashed "+ Add" card placed at the end of a [KPreviewCardGroup]
/// when no external skins are installed yet.
class KPreviewAddAction {
  const KPreviewAddAction({
    required this.label,
    required this.semanticLabel,
    required this.onTap,
  });

  final String label;
  final String semanticLabel;

  /// Null disables the tile (e.g. when the store route is not wired yet).
  final VoidCallback? onTap;
}

class KPreviewCardGroup<T> extends StatefulWidget {
  const KPreviewCardGroup({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.chooseOnArrows = true,
    this.compact = false,
    this.addAction,
  }) : assert(options.length >= 1, 'preview cards need at least one option');

  /// Text scale from which the cards stack in one column.
  static const double stackTextScale = 2;

  /// Columns of the grid for a [formFactor] and [textScale].
  static int columnsFor(FormFactor formFactor, double textScale) {
    if (textScale >= stackTextScale) return 1;
    return switch (formFactor) {
      FormFactor.mobile => 2,
      FormFactor.desktop => 3,
    };
  }

  final List<KPreviewOption<T>> options;
  final T selected;
  final ValueChanged<T> onChanged;

  /// The arrow keys move the choice with the focus. False: they only move the
  /// focus, and Enter / Space / a tap choose (a picker that closes on a choice).
  final bool chooseOnArrows;

  /// The gap between cards is 8 instead of 12 (the picker panel on desktop).
  final bool compact;

  /// Optional dashed "+ Add" tile appended after [options] in the same grid.
  final KPreviewAddAction? addAction;

  @override
  State<KPreviewCardGroup<T>> createState() => _KPreviewCardGroupState<T>();
}

class _KPreviewCardGroupState<T> extends State<KPreviewCardGroup<T>> {
  final List<FocusNode> _nodes = [];

  /// Keeps one focus node per option when the option count changes.
  void _syncNodes() {
    final count = widget.options.length;
    while (_nodes.length < count) {
      _nodes.add(FocusNode());
    }
    if (_nodes.length > count) {
      final extra = _nodes.sublist(count);
      _nodes.removeRange(count, _nodes.length);
      // The removed cards still hold their nodes until this frame is built.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final node in extra) {
          node.dispose();
        }
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _syncNodes();
  }

  @override
  void didUpdateWidget(KPreviewCardGroup<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncNodes();
  }

  @override
  void dispose() {
    for (final node in _nodes) {
      node.dispose();
    }
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final int step;
    if (key == LogicalKeyboardKey.arrowDown ||
        key ==
            (rtl
                ? LogicalKeyboardKey.arrowLeft
                : LogicalKeyboardKey.arrowRight)) {
      step = 1;
    } else if (key == LogicalKeyboardKey.arrowUp ||
        key ==
            (rtl
                ? LogicalKeyboardKey.arrowRight
                : LogicalKeyboardKey.arrowLeft)) {
      step = -1;
    } else {
      return KeyEventResult.ignored;
    }
    final focused = _nodes.indexWhere((n) => n.hasPrimaryFocus);
    if (focused < 0) return KeyEventResult.ignored;
    final next = focused + step;
    if (next < 0 || next >= _nodes.length) return KeyEventResult.handled;
    _nodes[next].requestFocus();
    // Where the arrows only move focus (a picker), the card they reach is
    // brought into view as Tab does: a jump, so a quick Down then Up cannot
    // leave an animation running towards the card focus has left. Where they
    // also choose (the seek style page) the scroll offset is left alone.
    final target = _nodes[next].context;
    if (!widget.chooseOnArrows && target != null) {
      Scrollable.ensureVisible(
        target,
        alignmentPolicy: step > 0
            ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
            : ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      );
    }
    // An unreadable card is only focused: choosing it is a tap's job.
    if (widget.chooseOnArrows && !widget.options[next].unreadable) {
      widget.onChanged(widget.options[next].value);
    }
    return KeyEventResult.handled;
  }

  Widget _card(int i) {
    final option = widget.options[i];
    final selected = option.value == widget.selected;
    return KSeekStyleCard(
      preview: option.preview,
      title: option.title,
      status: option.status,
      caption: option.caption,
      customisable: option.customisable,
      focusNode: _nodes[i],
      selected: selected,
      fallback: option.fallback,
      fallbackLabel: option.fallbackLabel,
      selectedHint: option.selectedHint,
      unreadable: option.unreadable,
      onTap: () => option.unreadable
          ? option.onReselect?.call()
          : selected && option.onReselect != null
          ? option.onReselect!()
          : widget.onChanged(option.value),
      onLongPress: option.onLongPress,
    );
  }

  Widget _addTile(
    BuildContext context,
    KPreviewAddAction action,
    bool hasStatus,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final minHeight = math.max(
      104.0,
      seekStyleCardHeight(context, hasStatus: hasStatus),
    );
    final enabled = action.onTap != null;
    final ink = enabled
        ? scheme.onSurfaceVariant
        : scheme.onSurface.withValues(alpha: 0.38);
    return KPressSurface(
      onPressed: action.onTap,
      radius: KRadius.lg,
      semanticLabel: action.semanticLabel,
      builder: (context, overlay, _) => DashedOutline(
        color: scheme.outlineVariant,
        radius: KRadius.lg.topLeft.x,
        strokeWidth: 2,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: overlay == 0
                ? null
                : scheme.onSurface.withValues(alpha: overlay),
            borderRadius: KRadius.lg,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: minHeight),
            child: Padding(
              padding: const EdgeInsets.all(KSpace.x3),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(KIcons.add, size: KIconSize.lg, color: ink),
                  const KGap(KSpace.x1),
                  Text(
                    action.label,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: text.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: ink,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onKey,
      child: LayoutBuilder(
        builder: (context, box) {
          final gap = widget.compact ? KSpace.x2 : KSpace.x3;
          final total =
              widget.options.length + (widget.addAction == null ? 0 : 1);
          // Plain cards carry a picture as wide as the card and a full name:
          // they are always one per row.
          final columns = widget.options.every((o) => !o.customisable)
              ? 1
              : KPreviewCardGroup.columnsFor(
                  FormFactor.of(context),
                  MediaQuery.textScalerOf(context).scale(1),
                ).clamp(1, total);
          // Floored so rounding never pushes the last card of a row to the next.
          final width = ((box.maxWidth - gap * (columns - 1)) / columns)
              .floorToDouble();
          bool rowHasStatus(int index) {
            final rowStart = (index ~/ columns) * columns;
            final rowEnd = math.min(rowStart + columns, widget.options.length);
            for (var i = rowStart; i < rowEnd; i++) {
              if (widget.options[i].status != null) return true;
            }
            return false;
          }

          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (var i = 0; i < total; i++)
                SeekCardRowMetrics(
                  reserveStatusLine: rowHasStatus(i),
                  child: SizedBox(
                    width: width,
                    child: i < widget.options.length
                        ? _card(i)
                        : _addTile(context, widget.addAction!, rowHasStatus(i)),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
