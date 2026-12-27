import 'dart:math' as math;

import 'package:flutter/rendering.dart'
    show
        BoxHitTestResult,
        ContainerBoxParentData,
        ContainerRenderObjectMixin,
        RenderBoxContainerDefaultsMixin;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../icons/k_icons.dart';
import '../../layout/form_factor.dart';
import '../../tokens/k_icon_size.dart';
import '../../tokens/k_layout.dart';
import '../../tokens/k_shape.dart';
import '../../tokens/k_space.dart';
import '../k_gap.dart';
import '../k_press_surface.dart';
import 'dashed_outline.dart';
import 'k_seek_style_card.dart';
import 'k_seek_style_card_strip.dart';

/// Alt, Ctrl or Meta is held: the key is a shortcut of the app, not a move
/// between cards.
bool isKeyChord() {
  final keys = HardwareKeyboard.instance;
  return keys.isAltPressed || keys.isControlPressed || keys.isMetaPressed;
}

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
    this.fullPicture = false,
    this.enabled = true,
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

  /// See [KSeekStyleCard.fullPicture].
  final bool fullPicture;

  /// False: the choice is not available here. The card is never shown as
  /// chosen, cannot be tapped, takes no focus and the arrow keys step over it;
  /// [caption] says why.
  final bool enabled;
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

/// A trailing dashed "+ Add" card placed at the end of a [KPreviewCardGroup]
/// when the list has nothing to add from yet.
class KPreviewAddAction {
  const KPreviewAddAction({
    required this.label,
    required this.semanticLabel,
    required this.onTap,
  });

  final String label;
  final String semanticLabel;

  /// Null disables the tile (e.g. when the destination is not wired yet).
  final VoidCallback? onTap;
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
class KPreviewCardGroup<T> extends StatefulWidget {
  const KPreviewCardGroup({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.chooseOnArrows = true,
    this.compact = false,
    this.addAction,
    this.tiles = false,
    this.positionLabel,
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

  /// Null when nothing is chosen.
  final T? selected;
  final ValueChanged<T> onChanged;

  /// The arrow keys move the choice with the focus. False: they only move the
  /// focus, and Enter / Space / a tap choose (a picker that closes on a choice).
  final bool chooseOnArrows;

  /// The gap between cards is 8 instead of 12 (the picker panel on desktop).
  final bool compact;

  /// The 5:2 tiles of a [KPreviewStrip] as a grid ("see all"): the arrows move
  /// by column too, and the chosen one is brought into view on opening.
  final bool tiles;

  /// What a screen reader says for a tile ([index] from 1).
  final String Function(String title, int index, int count)? positionLabel;

  /// Optional dashed "+ Add" tile appended after [options] in the same grid.
  final KPreviewAddAction? addAction;

  @override
  State<KPreviewCardGroup<T>> createState() => _KPreviewCardGroupState<T>();
}

class _KPreviewCardGroupState<T> extends State<KPreviewCardGroup<T>> {
  final List<FocusNode> _nodes = [];
  int _columns = 1;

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
    if (!widget.tiles) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final i = widget.options.indexWhere((o) => o.value == widget.selected);
      final target = i < 0 ? null : _nodes[i].context;
      if (target != null) Scrollable.ensureVisible(target, alignment: 0.5);
    });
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
    if (event is KeyUpEvent || isKeyChord()) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    int step;
    final down = widget.tiles ? _columns : 1;
    if (key == LogicalKeyboardKey.arrowDown) {
      step = down;
    } else if (key == LogicalKeyboardKey.arrowUp) {
      step = -down;
    } else if (key ==
        (rtl ? LogicalKeyboardKey.arrowLeft : LogicalKeyboardKey.arrowRight)) {
      step = 1;
    } else if (key ==
        (rtl ? LogicalKeyboardKey.arrowRight : LogicalKeyboardKey.arrowLeft)) {
      step = -1;
    } else if (widget.tiles && key == LogicalKeyboardKey.home) {
      step = 1;
    } else if (widget.tiles && key == LogicalKeyboardKey.end) {
      step = -1;
    } else {
      return KeyEventResult.ignored;
    }
    final focused = _nodes.indexWhere((n) => n.hasPrimaryFocus);
    if (focused < 0) return KeyEventResult.ignored;
    // Home and End walk in from their end of the grid.
    var next = key == LogicalKeyboardKey.home
        ? 0
        : key == LogicalKeyboardKey.end
        ? _nodes.length - 1
        : focused + step;
    while (next >= 0 && next < _nodes.length && !widget.options[next].enabled) {
      next += step;
    }
    if (next < 0 || next >= _nodes.length) return KeyEventResult.handled;
    _nodes[next].requestFocus();
    // The Tab stop moves with the focus.
    if (widget.tiles) setState(() {});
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

  /// The one card of the grid of tiles that Tab stops at.
  int get _tabStop {
    final focused = _nodes.indexWhere((n) => n.hasPrimaryFocus);
    if (focused >= 0) return focused;
    final options = widget.options;
    final chosen = options.indexWhere(
      (o) => o.enabled && o.value == widget.selected,
    );
    return chosen >= 0
        ? chosen
        : math.max(0, options.indexWhere((o) => o.enabled));
  }

  Widget _card(int i, int? stop) {
    if (stop != null) _nodes[i].skipTraversal = i != stop;
    final option = widget.options[i];
    final selected = option.enabled && option.value == widget.selected;
    return KSeekStyleCard(
      look: widget.tiles ? KSeekStyleCardLook.tile : KSeekStyleCardLook.card,
      semanticLabel: widget.positionLabel?.call(
        option.title,
        i + 1,
        widget.options.length,
      ),
      preview: option.preview,
      title: option.title,
      status: option.status,
      caption: option.caption,
      customisable: option.customisable,
      fullPicture: option.fullPicture,
      enabled: option.enabled,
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

  Widget _addTile(BuildContext context, KPreviewAddAction action) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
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
            constraints: const BoxConstraints(minHeight: KLayout.minTarget),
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
    final gap = widget.compact ? KSpace.x2 : KSpace.x3;
    final hasAddTile = widget.addAction != null;
    final total = widget.options.length + (hasAddTile ? 1 : 0);
    // Plain cards carry a picture as wide as the card and a full name:
    // they are always one per row.
    final form = FormFactor.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final columns = widget.options.every((o) => !o.customisable)
        ? 1
        : (widget.tiles &&
                      form == FormFactor.desktop &&
                      scale >= KPreviewCardGroup.stackTextScale
                  ? 2
                  : KPreviewCardGroup.columnsFor(form, scale))
              .clamp(1, total);
    _columns = columns;
    final stop = widget.tiles ? _tabStop : null;

    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onKey,
      child: _PreviewCardGrid(
        columns: columns,
        gap: gap,
        textDirection: Directionality.of(context),
        hasAddTile: hasAddTile,
        children: [
          for (var i = 0; i < widget.options.length; i++) _card(i, stop),
          if (widget.addAction case final add?)
            widget.tiles
                ? SeekStyleAddTile(
                    label: add.label,
                    semanticLabel: add.semanticLabel,
                    onTap: add.onTap,
                  )
                : _addTile(context, add),
        ],
      ),
    );
  }
}

/// Multi-column card grid that measures each row's cards directly and stretches
/// shorter siblings (and a trailing add tile, whether beside a card or alone on
/// its row) to the measured card height, without requiring intrinsic heights
/// from children that use [LayoutBuilder].
class _PreviewCardGrid extends MultiChildRenderObjectWidget {
  const _PreviewCardGrid({
    required this.columns,
    required this.gap,
    required this.textDirection,
    required this.hasAddTile,
    required super.children,
  });

  final int columns;
  final double gap;
  final TextDirection textDirection;
  final bool hasAddTile;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderPreviewCardGrid(columns, gap, textDirection, hasAddTile);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderPreviewCardGrid renderObject,
  ) {
    renderObject
      ..columns = columns
      ..gap = gap
      ..textDirection = textDirection
      ..hasAddTile = hasAddTile;
  }
}

class _PreviewGridParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderPreviewCardGrid extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _PreviewGridParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _PreviewGridParentData> {
  _RenderPreviewCardGrid(
    this._columns,
    this._gap,
    this._textDirection,
    this._hasAddTile,
  );

  int _columns;
  int get columns => _columns;
  set columns(int value) {
    if (_columns == value) return;
    _columns = value;
    markNeedsLayout();
  }

  double _gap;
  double get gap => _gap;
  set gap(double value) {
    if (_gap == value) return;
    _gap = value;
    markNeedsLayout();
  }

  TextDirection _textDirection;
  TextDirection get textDirection => _textDirection;
  set textDirection(TextDirection value) {
    if (_textDirection == value) return;
    _textDirection = value;
    markNeedsLayout();
  }

  bool _hasAddTile;
  bool get hasAddTile => _hasAddTile;
  set hasAddTile(bool value) {
    if (_hasAddTile == value) return;
    _hasAddTile = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _PreviewGridParentData) {
      child.parentData = _PreviewGridParentData();
    }
  }

  @override
  void performLayout() {
    final maxWidth = constraints.maxWidth;
    final tileWidth = ((maxWidth - _gap * (_columns - 1)) / _columns)
        .floorToDouble();
    final looseTile = BoxConstraints(minWidth: tileWidth, maxWidth: tileWidth);

    final children = <RenderBox>[];
    for (var child = firstChild; child != null; child = childAfter(child)) {
      children.add(child);
    }

    var y = 0.0;
    var lastCardHeight = 0.0;
    for (var start = 0; start < children.length; start += _columns) {
      final end = math.min(start + _columns, children.length);
      final isLastRow = end == children.length;
      final loneAddTile = _hasAddTile && isLastRow && end - start == 1;

      var rowHeight = 0.0;
      for (var i = start; i < end; i++) {
        final child = children[i];
        child.layout(looseTile, parentUsesSize: true);
        rowHeight = math.max(rowHeight, child.size.height);
        if (!(_hasAddTile && i == children.length - 1)) {
          lastCardHeight = child.size.height;
        }
      }
      if (loneAddTile && lastCardHeight > rowHeight) {
        rowHeight = lastCardHeight;
      }

      final tightTile = BoxConstraints.tightFor(
        width: tileWidth,
        height: rowHeight,
      );
      for (var i = start; i < end; i++) {
        final child = children[i];
        if (child.size.height != rowHeight) {
          child.layout(tightTile, parentUsesSize: true);
        }
        final col = i - start;
        final dx = _textDirection == TextDirection.rtl
            ? maxWidth - (col + 1) * tileWidth - col * _gap
            : col * (tileWidth + _gap);
        (child.parentData! as _PreviewGridParentData).offset = Offset(dx, y);
      }

      y += rowHeight;
      if (!isLastRow) y += _gap;
    }

    size = constraints.constrain(Size(maxWidth, y));
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) =>
      defaultComputeDistanceToFirstActualBaseline(baseline);
}
