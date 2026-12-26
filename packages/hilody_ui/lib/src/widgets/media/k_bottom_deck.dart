import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../icons/k_icons.dart';
import '../../tokens/k_motion.dart';
import '../../tokens/k_shape.dart';
import '../../tokens/k_space.dart';
import '../k_pressable.dart';
import '../k_skeleton_line.dart';

/// What a [KBottomDeck] gives a page to draw in: [size] is the area under the
/// name row, [foot] the part of it under the system bar (text and taps stop
/// above it), [line] whether there is room for one line only and [moves] what
/// notifies while a swipe carries the page.
typedef KDeckRoom = ({Size size, double foot, bool line, Listenable moves});

/// One page of a [KBottomDeck].
abstract class KDeckPage {
  const KDeckPage();

  String get id;

  /// Name of the page.
  String get label;

  /// What a screen reader hears after [label]; null while it is not known.
  String? get spoken;

  /// A tap or Enter on the page.
  VoidCallback? get onOpen;

  /// Draws the page. It runs once for each build of the deck, not for each
  /// frame of a swipe.
  Widget build(BuildContext context, KDeckRoom room);
}

/// The bottom of a player page: the name of the shown page with a dot for
/// each, over the page itself, which swipes between [pages]. It has no surface
/// of its own and spans the width it is given.
///
/// The caller owns the shown [page]. A page runs under [bottomInset] to the
/// screen edge. The height is [heightOf].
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
    this.row,
  }) : assert(pages.length > 0);

  /// Height of the deck above [bottomInset], less [headHeight]; null is the
  /// compact one.
  final double? row;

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

  /// Whether the page around [context] is on screen: the shown one, or one a
  /// swipe is bringing in. True outside a deck.
  static bool pageShownOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_PageShown>()?.shown ?? true;

  /// Side of the cover at the start of a one line page.
  static const double leadingSize = 28;

  static const double _nameRow = 30;
  static const double _dotSize = 6;
  static const double _dotActiveWidth = 18;

  /// Where the dots, the name and a line stand from the edges.
  static const double _side = KSpace.x6;

  /// What the dots take off the end of the name row.
  static const double _dotsRoom = 76;

  /// Each half of the dots to tap.
  static const Size _half = Size(57, 48);
  static const double _row = 46;

  /// A drag this far changes the page.
  static const double _threshold = 48;

  static const double _labelHeight = 13 / 11;
  static const double _textHeight = 18 / 14;
  static const double _lineHeight = 19 / 16;

  static double _line(TextScaler scaler, TextStyle style, double height) =>
      scaler.scale(style.fontSize!) * height;

  // Whole dp; a sum of scaled heights may land a hair off.
  static double _whole(double v) => (v - 1e-6).ceilToDouble();

  static double _nameHeight(TextScaler scaler) =>
      math.max(_nameRow, _whole(scaler.scale(16) + 6));

  static double _oneLine(TextScaler scaler) =>
      math.max(_nameRow, _whole(scaler.scale(16) * _lineHeight));

  /// The compact row: one line always fits under the name.
  static double _rowHeight(TextScaler scaler) =>
      math.max(_row, _oneLine(scaler) + _nameHeight(scaler) - headHeight);

  /// What the deck stands higher than its row.
  static const double headHeight = 27;

  /// The highest a row gets.
  static const double maxRowHeight = 176;

  /// Height of the deck with its compact row, for the page to keep free.
  static double heightOf({
    required TextScaler scaler,
    required double bottomInset,
  }) => headHeight + _rowHeight(scaler) + bottomInset;

  /// Height of the first row of a tall page: the label and the text always
  /// fit in it.
  static double firstRowHeight(TextScaler scaler, TextTheme text) => math.max(
    _row,
    _line(scaler, text.labelSmall!, _labelHeight) +
        _line(scaler, text.titleSmall!, _textHeight) +
        KSpace.x1,
  );

  /// Height of one row under the first one.
  static double extraRowHeight(TextScaler scaler) => scaler.scale(32);

  /// The height a tall row wants and the least it is worth, for a deck of
  /// lists or, with [lyrics], for one with a page of lyrics: a sung line on
  /// two lines, its reading, translation and the next line.
  static ({double want, double min}) tallRowHeights({
    required TextScaler scaler,
    required TextTheme text,
    required bool lyrics,
  }) {
    final ({double want, double min}) heights;
    if (lyrics) {
      final least =
          _line(scaler, text.labelSmall!, _labelHeight) +
          scaler.scale(18) * 24 / 18 * 2 +
          scaler.scale(12) * 18 / 12;
      heights = (
        want: least + scaler.scale(14) * 20 / 14 + scaler.scale(16) * 1.5 + 21,
        min: least + 17,
      );
    } else {
      final first = firstRowHeight(scaler, text);
      final extra = extraRowHeight(scaler);
      heights = (want: first + extra + KSpace.x1, min: first + extra);
    }
    return (
      want: math.min(_whole(heights.want), maxRowHeight),
      min: _whole(heights.min),
    );
  }

  @override
  State<KBottomDeck> createState() => _KBottomDeckState();
}

class _PageShown extends InheritedWidget {
  const _PageShown({required this.shown, required super.child});

  final bool shown;

  @override
  bool updateShouldNotify(_PageShown old) => shown != old.shown;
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
    final scaler = MediaQuery.textScalerOf(context);
    final compact = KBottomDeck._rowHeight(scaler);
    final row = math.max(widget.row ?? compact, compact);
    final name = KBottomDeck._nameHeight(scaler);
    final height = KBottomDeck.headHeight + row;
    final foot = widget.bottomInset;
    final index = _index;
    final page = widget.pages[index];
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final previous = index > 0;
    final next = index < widget.pages.length - 1;

    // One button: the other pages are out of reach of a screen reader and of
    // focus. It lies over what is drawn, so its press and focus show on any
    // ground, and it stops above the system bar.
    final button = CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _go(_index + (rtl ? 1 : -1)),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            _go(_index + (rtl ? -1 : 1)),
      },
      child: MergeSemantics(
        child: Semantics(
          button: true,
          label: page.spoken == null
              ? page.label
              : '${page.label}, ${page.spoken}',
          customSemanticsActions: {
            if (previous)
              CustomSemanticsAction(label: widget.previousLabel): () =>
                  _go(_index - 1),
            if (next)
              CustomSemanticsAction(label: widget.nextLabel): () =>
                  _go(_index + 1),
          },
          child: KPressable(
            radius: BorderRadius.zero,
            // What it covers would stand still under a shrinking overlay.
            shrinks: false,
            onTap: page.onOpen,
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) => Listener(
        onPointerDown: (_) => _cancelled = false,
        onPointerCancel: (_) => _cancelled = true,
        child: GestureDetector(
          // Horizontal only: a vertical drag belongs to the parent.
          dragStartBehavior: DragStartBehavior.down,
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onHorizontalDragStart: _onDragStart,
          onHorizontalDragUpdate: (d) => _onDragUpdate(d, constraints.maxWidth),
          onHorizontalDragEnd: _onDragEnd,
          child: SizedBox(
            height: height + foot,
            width: double.infinity,
            child: Stack(
              children: [
                Positioned.fill(
                  top: name,
                  child: ExcludeSemantics(
                    child: ExcludeFocus(
                      child: ClipRect(
                        child: _strip(rtl, (
                          size: Size(
                            constraints.maxWidth,
                            height - name + foot,
                          ),
                          foot: foot,
                          line: row <= compact,
                          moves: _position,
                        )),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: name,
                  child: ExcludeSemantics(
                    child: _name(context, page.label, constraints.maxWidth),
                  ),
                ),
                Positioned.fill(bottom: foot, child: button),
                PositionedDirectional(
                  top: 0,
                  end: KBottomDeck._side,
                  height: name,
                  child: IgnorePointer(
                    child: ExcludeSemantics(child: _dots(context, index)),
                  ),
                ),
                // A half that leads nowhere is left out: its tap opens the
                // page.
                if (previous) _half(1, () => _go(_index - 1)),
                if (next) _half(0, () => _go(_index + 1)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// A place to tap on the dots, [fromEnd] halves in from the end.
  Widget _half(int fromEnd, VoidCallback onTap) => PositionedDirectional(
    key: ValueKey(fromEnd),
    top: 0,
    end: fromEnd * KBottomDeck._half.width,
    width: KBottomDeck._half.width,
    height: KBottomDeck._half.height,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTap: onTap,
    ),
  );

  Widget _name(BuildContext context, String label, double width) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    final scaler = MediaQuery.textScalerOf(context);
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: KBottomDeck._side),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: math.max(
              0,
              width - KBottomDeck._side - KBottomDeck._dotsRoom,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium!.copyWith(
                    height: 16 / 12,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
              ),
              Icon(
                Directionality.of(context) == TextDirection.rtl
                    ? KIcons.chevronLeft
                    : KIcons.chevronRight,
                size: math.min(scaler.scale(14), 22),
                color: color,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _strip(bool rtl, KDeckRoom room) {
    // Built here, not per frame: a swipe only moves them.
    final rows = [
      for (final page in widget.pages)
        (
          id: page.id,
          child: Builder(builder: (context) => page.build(context, room)),
        ),
    ];
    return AnimatedBuilder(
      animation: _position,
      builder: (context, _) => Stack(
        fit: StackFit.expand,
        children: [
          for (final (i, row) in rows.indexed)
            FractionalTranslation(
              key: ValueKey(row.id),
              translation: Offset((i - _position.value) * (rtl ? -1 : 1), 0),
              // A page at rest beside the shown one is a whole page away.
              child: _shownAt((i - _position.value).abs() < 0.99, row.child),
            ),
        ],
      ),
    );
  }

  /// A page at rest off screen ticks nothing and asks its providers for
  /// nothing new.
  Widget _shownAt(bool shown, Widget child) => _PageShown(
    shown: shown,
    child: TickerMode(
      enabled: shown,
      child: RepaintBoundary(child: child),
    ),
  );

  Widget _dots(BuildContext context, int index) {
    final ink = Theme.of(context).colorScheme.onSurface;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: KSpace.x2,
      children: [
        for (var i = 0; i < widget.pages.length; i++)
          AnimatedContainer(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : KMotion.fast,
            width: i == index
                ? KBottomDeck._dotActiveWidth
                : KBottomDeck._dotSize,
            height: KBottomDeck._dotSize,
            decoration: BoxDecoration(
              color: ink.withValues(alpha: i == index ? 0.9 : 0.38),
              borderRadius: KRadius.full,
            ),
          ),
      ],
    );
  }
}

/// A further row of a tall page: a [leading] square or its empty place, one
/// line of [text] and a [trailing] word.
class KDeckRow extends StatelessWidget {
  const KDeckRow({super.key, required this.text, this.leading, this.trailing});

  final String? text;
  final Widget? leading;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = theme.colorScheme.onSurface;
    final main = theme.textTheme.titleSmall!.copyWith(
      height: KBottomDeck._textHeight,
      color: ink.withValues(alpha: 0.72),
    );
    return SizedBox(
      height: KBottomDeck.extraRowHeight(MediaQuery.textScalerOf(context)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(
          children: [
            SizedBox.square(dimension: KBottomDeck.leadingSize, child: leading),
            const SizedBox(width: KSpace.x2),
            Expanded(
              child: Text(
                text ?? '',
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.fade,
                style: main,
              ),
            ),
            if (trailing case final word?) ...[
              const SizedBox(width: KSpace.x2),
              Text(
                word,
                style: theme.textTheme.labelSmall!.copyWith(
                  color: ink.withValues(alpha: 0.5),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A one line page: a [leading] square if it has one, then [text].
class KDeckLine extends StatelessWidget {
  const KDeckLine({
    super.key,
    required this.text,
    this.action,
    this.leading,
    this.content,
  });

  /// Null while it is not known yet: a skeleton line of the same height,
  /// unless [content] is given.
  final String? text;

  /// What a tap does, after [text] and a dot. It is always shown whole: where
  /// both do not fit, [text] is cut.
  final String? action;
  final Widget? leading;

  /// Drawn as the line in place of [text], with its style and height: for a
  /// line that changes by itself, so the deck is not rebuilt for it. A screen
  /// reader hears [text] only.
  final Widget? content;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final main = theme.textTheme.titleMedium!.copyWith(
      height: KBottomDeck._lineHeight,
      fontWeight: FontWeight.w600,
      color: theme.colorScheme.onSurface,
    );
    final Widget words;
    if (content case final content?) {
      words = SizedBox(
        height: KBottomDeck._line(scaler, main, KBottomDeck._lineHeight),
        child: DefaultTextStyle(style: main, child: content),
      );
    } else if ((text, action) case (final text?, final action?)) {
      // The action takes its width first; only a line narrower than the
      // action alone scales it down.
      words = LayoutBuilder(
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
      );
    } else if (text case final text?) {
      words = Text(
        text,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.fade,
        style: main,
      );
    } else {
      words = KSkeletonLine(
        fontSize: main.fontSize!,
        lineHeight: KBottomDeck._lineHeight,
        widthFactor: 0.6,
      );
    }
    return Align(
      alignment: Alignment.topCenter,
      child: SizedBox(
        height: KBottomDeck._oneLine(scaler),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: KBottomDeck._side),
          child: Row(
            children: [
              if (leading case final leading?) ...[
                SizedBox.square(
                  dimension: KBottomDeck.leadingSize,
                  child: leading,
                ),
                const SizedBox(width: KSpace.x2),
              ],
              Expanded(child: words),
            ],
          ),
        ),
      ),
    );
  }
}
