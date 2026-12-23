import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../tokens/k_icon_size.dart';
import '../../tokens/k_layout.dart';
import '../../tokens/k_motion.dart';
import '../../tokens/k_shape.dart';
import '../../tokens/k_space.dart';
import '../k_pressable.dart';
import '../k_skeleton_line.dart';

/// One page of a [KBottomDeck]: a small [label] over one line of [text].
class KDeckPage {
  const KDeckPage({
    required this.id,
    required this.label,
    required this.text,
    this.action,
    this.icon,
    this.leading,
    this.content,
    this.onOpen,
  });

  final String id;
  final String label;

  /// Null while it is not known yet: a skeleton line of the same height,
  /// unless [content] is given.
  final String? text;

  /// What a tap does, after [text] and a dot. It is always shown whole: where
  /// both do not fit, [text] is cut.
  final String? action;

  /// Drawn on a tinted tile; [leading] replaces the whole tile.
  final IconData? icon;
  final Widget? leading;

  /// Drawn as the line in place of [text], with its style and height: for a
  /// line that changes by itself, so the deck is not rebuilt for it. A screen
  /// reader hears [text] only.
  final Widget? content;

  /// A tap or Enter on the page.
  final VoidCallback? onOpen;

  String get _line => action == null ? text! : '$text · $action';
}

/// The card peeking over the bottom edge of a player page: dots, the card
/// behind, and the front card whose one row swipes between [pages].
///
/// The caller owns the shown [page]. Its body runs under [bottomInset] to the
/// screen edge; the row stays above it. The height is [heightOf].
class KBottomDeck extends StatefulWidget {
  const KBottomDeck({
    super.key,
    required this.pages,
    required this.page,
    required this.onChanged,
    required this.fallback,
    required this.bottomInset,
    required this.previousLabel,
    required this.nextLabel,
  }) : assert(pages.length > 0);

  final List<KDeckPage> pages;

  /// Id of the shown page.
  final String page;
  final ValueChanged<String> onChanged;

  /// Id of the page shown when [page] is not among [pages].
  final String fallback;
  final double bottomInset;

  /// Names of the screen reader actions.
  final String previousLabel;
  final String nextLabel;

  /// Side of the square at the start of a page.
  static const double leadingSize = 28;

  static const double _dotsHeight = 20;
  static const double _dotSize = 6;
  static const double _dotActiveWidth = 16;
  static const double _peek = 7;
  static const double _row = 46;

  /// A drag this far changes the page.
  static const double _threshold = 48;

  static const double _labelHeight = 13 / 11;
  static const double _textHeight = 18 / 14;

  static double _line(TextScaler scaler, TextStyle style, double height) =>
      scaler.scale(style.fontSize!) * height;

  static double _rowHeight(TextScaler scaler, TextTheme text) => math.max(
    _row,
    _line(scaler, text.titleSmall!, _textHeight) + 2 * KSpace.x1,
  );

  /// Height of the whole deck, for the page to keep free.
  static double heightOf({
    required TextScaler scaler,
    required TextTheme text,
    required double bottomInset,
  }) => _dotsHeight + _peek + _rowHeight(scaler, text) + bottomInset;

  @override
  State<KBottomDeck> createState() => _KBottomDeckState();
}

class _KBottomDeckState extends State<KBottomDeck>
    with SingleTickerProviderStateMixin {
  /// Position of the strip, in pages.
  late final AnimationController _position = AnimationController.unbounded(
    vsync: this,
    value: _indexIn(widget).toDouble(),
  );

  /// Null when no drag moves the strip.
  ({double from, double moved})? _drag;

  /// Flutter ends an accepted drag whose pointer is cancelled as a normal end.
  bool _cancelled = false;

  static int _indexIn(KBottomDeck deck) {
    var i = deck.pages.indexWhere((p) => p.id == deck.page);
    if (i < 0) i = deck.pages.indexWhere((p) => p.id == deck.fallback);
    return math.max(i, 0);
  }

  int get _index => _indexIn(widget);

  @override
  void didUpdateWidget(KBottomDeck old) {
    super.didUpdateWidget(old);
    var samePages = old.pages.length == widget.pages.length;
    for (var i = 0; samePages && i < old.pages.length; i++) {
      samePages = old.pages[i].id == widget.pages[i].id;
    }
    if (!samePages) {
      // The strip changed under the finger: nothing to slide from.
      _drag = null;
      _position.value = _index.toDouble();
    } else if (_indexIn(old) != _index) {
      _settle();
    }
    final shown = widget.pages[_index].id;
    if (shown != widget.page) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onChanged(shown);
      });
    }
  }

  @override
  void dispose() {
    _position.dispose();
    super.dispose();
  }

  void _settle() =>
      KSpring.animateTo(context, _position, _index.toDouble(), KSpring.gentle);

  void _go(int index) {
    if (index < 0 || index >= widget.pages.length || index == _index) return;
    widget.onChanged(widget.pages[index].id);
  }

  double get _towardNext =>
      Directionality.of(context) == TextDirection.rtl ? 1 : -1;

  void _onDragStart(DragStartDetails _) {
    _position.stop();
    _drag = (from: _position.value, moved: 0);
  }

  void _onDragUpdate(DragUpdateDetails details, double width) {
    final drag = _drag;
    if (drag == null) return;
    final moved = drag.moved + details.primaryDelta! * _towardNext;
    _drag = (from: drag.from, moved: moved);
    final last = widget.pages.length - 1.0;
    final at = drag.from + moved / width;
    // Past an end the strip follows at a third of the finger.
    _position.value = at < 0
        ? at / 3
        : at > last
        ? last + (at - last) / 3
        : at;
  }

  void _onDragEnd(DragEndDetails details) {
    final drag = _drag;
    if (drag == null) return;
    _drag = null;
    if (_cancelled) {
      _settle();
      return;
    }
    final velocity = (details.primaryVelocity ?? 0) * _towardNext;
    final flick = velocity.abs() > kMinFlingVelocity * 10;
    // A flick back against the drag takes it back.
    final step = flick
        ? (velocity.sign == drag.moved.sign ? velocity.sign.toInt() : 0)
        : drag.moved.abs() > KBottomDeck._threshold
        ? drag.moved.sign.toInt()
        : 0;
    final from = _index;
    _settle();
    _go(from + step);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = theme.colorScheme.onSurface;
    final scaler = MediaQuery.textScalerOf(context);
    final text = theme.textTheme;
    final row = KBottomDeck._rowHeight(scaler, text);
    final twoLines =
        KBottomDeck._line(scaler, text.labelSmall!, KBottomDeck._labelHeight) +
            KBottomDeck._line(
              scaler,
              text.titleSmall!,
              KBottomDeck._textHeight,
            ) +
            // At least 2 above and below, clear of the card's top line.
            KSpace.x1 <=
        row;
    final index = _index;
    final page = widget.pages[index];
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final previous = index > 0;
    final next = index < widget.pages.length - 1;

    final deck = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(child: _dots(context, ink, index)),
        ExcludeSemantics(child: _behind(ink)),
        LayoutBuilder(
          builder: (context, constraints) => Listener(
            onPointerDown: (_) => _cancelled = false,
            onPointerCancel: (_) => _cancelled = true,
            child: GestureDetector(
              // Horizontal only: a vertical drag belongs to the parent.
              dragStartBehavior: DragStartBehavior.down,
              excludeFromSemantics: true,
              onHorizontalDragStart: _onDragStart,
              onHorizontalDragUpdate: (d) =>
                  _onDragUpdate(d, constraints.maxWidth),
              onHorizontalDragEnd: _onDragEnd,
              child: SizedBox(
                height: row + widget.bottomInset,
                width: double.infinity,
                child: Stack(
                  clipBehavior: Clip.hardEdge,
                  children: [
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      // Past the edge, so no bottom line or corner shows.
                      bottom: -KRadius.floating.topLeft.y,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: ink.withValues(alpha: 0.04),
                          borderRadius: KRadius.floating,
                          border: Border.all(
                            color: ink.withValues(alpha: 0.12),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      height: row,
                      child: CallbackShortcuts(
                        bindings: {
                          const SingleActivator(
                            LogicalKeyboardKey.arrowLeft,
                          ): () =>
                              _go(_index + (rtl ? 1 : -1)),
                          const SingleActivator(
                            LogicalKeyboardKey.arrowRight,
                          ): () =>
                              _go(_index + (rtl ? -1 : 1)),
                        },
                        // One button: the other pages are out of reach of a
                        // screen reader and of focus.
                        child: MergeSemantics(
                          child: Semantics(
                            button: true,
                            label: page.text == null
                                ? page.label
                                : '${page.label}, ${page._line}',
                            customSemanticsActions: {
                              if (previous)
                                CustomSemanticsAction(
                                  label: widget.previousLabel,
                                ): () =>
                                    _go(_index - 1),
                              if (next)
                                CustomSemanticsAction(
                                  label: widget.nextLabel,
                                ): () =>
                                    _go(_index + 1),
                            },
                            child: KPressable(
                              radius: KRadius.floating,
                              onTap: page.onOpen,
                              child: ExcludeSemantics(
                                child: ExcludeFocus(
                                  child: ClipRect(
                                    child: _strip(
                                      rtl,
                                      twoLines,
                                      ink,
                                      theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ),
                            ),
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
      ],
    );
    return Align(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: KLayout.sheet),
        child: deck,
      ),
    );
  }

  Widget _strip(bool rtl, bool twoLines, Color ink, Color labelColor) {
    // Built here, not per frame: a swipe only moves them.
    final rows = [
      for (final page in widget.pages)
        _DeckRow(
          page: page,
          twoLines: twoLines,
          ink: ink,
          labelColor: labelColor,
        ),
    ];
    return AnimatedBuilder(
      animation: _position,
      builder: (context, _) => Stack(
        fit: StackFit.expand,
        children: [
          for (final (i, row) in rows.indexed)
            FractionalTranslation(
              key: ValueKey(row.page.id),
              translation: Offset((i - _position.value) * (rtl ? -1 : 1), 0),
              child: row,
            ),
        ],
      ),
    );
  }

  Widget _dots(BuildContext context, Color ink, int index) => SizedBox(
    height: KBottomDeck._dotsHeight,
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < widget.pages.length; i++)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _go(i),
            child: SizedBox.square(
              dimension: KBottomDeck._dotsHeight,
              child: Center(
                child: AnimatedContainer(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : KMotion.fast,
                  width: i == index
                      ? KBottomDeck._dotActiveWidth
                      : KBottomDeck._dotSize,
                  height: KBottomDeck._dotSize,
                  decoration: BoxDecoration(
                    color: ink.withValues(alpha: i == index ? 0.9 : 0.3),
                    borderRadius: KRadius.full,
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );

  /// Only the top strip of the card behind shows.
  Widget _behind(Color ink) => SizedBox(
    height: KBottomDeck._peek,
    child: ClipRect(
      child: OverflowBox(
        alignment: Alignment.topCenter,
        maxHeight: KBottomDeck._row,
        child: FractionallySizedBox(
          widthFactor: 0.94,
          heightFactor: 1,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: ink.withValues(alpha: 0.02),
                borderRadius: KRadius.floating,
                border: Border.all(color: ink.withValues(alpha: 0.06)),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _DeckRow extends StatelessWidget {
  const _DeckRow({
    required this.page,
    required this.twoLines,
    required this.ink,
    required this.labelColor,
  });

  final KDeckPage page;
  final bool twoLines;
  final Color ink;
  final Color labelColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final main = theme.titleSmall!.copyWith(
      height: KBottomDeck._textHeight,
      fontWeight: FontWeight.w600,
      color: ink,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        children: [
          SizedBox.square(
            dimension: KBottomDeck.leadingSize,
            child:
                page.leading ??
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: ink.withValues(alpha: 0.1),
                    borderRadius: KRadius.xs,
                  ),
                  child: Icon(page.icon, size: KIconSize.sm, color: ink),
                ),
          ),
          const SizedBox(width: KSpace.x2),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (twoLines)
                  Text(
                    page.label,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.fade,
                    style: theme.labelSmall!.copyWith(
                      height: KBottomDeck._labelHeight,
                      color: labelColor,
                    ),
                  ),
                if (page.content case final content?)
                  SizedBox(
                    height: KBottomDeck._line(
                      MediaQuery.textScalerOf(context),
                      main,
                      KBottomDeck._textHeight,
                    ),
                    child: DefaultTextStyle(style: main, child: content),
                  )
                else if ((page.text, page.action) case (
                  final text?,
                  final action?,
                ))
                  // The action takes its width first; only a row narrower
                  // than the action alone scales it down.
                  LayoutBuilder(
                    builder: (context, box) => Row(
                      children: [
                        Flexible(
                          child: Text(
                            text,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: main,
                          ),
                        ),
                        ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: box.maxWidth),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(' · $action', style: main),
                          ),
                        ),
                      ],
                    ),
                  )
                else if (page.text case final text?)
                  Text(
                    text,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.fade,
                    style: main,
                  )
                else
                  KSkeletonLine(
                    fontSize: main.fontSize!,
                    lineHeight: KBottomDeck._textHeight,
                    widthFactor: 0.6,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
