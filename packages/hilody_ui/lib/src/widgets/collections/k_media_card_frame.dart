import 'package:material_color_utilities/material_color_utilities.dart'
    show Hct;
import 'package:material_ui/material_ui.dart';

import '../../theme/k_row_colors.dart';
import '../../tokens/k_motion.dart';
import '../../tokens/k_shape.dart';
import '../k_check_mark.dart';
import '../k_icon_button_colors.dart';
import '../media/colour_contrast.dart';
import '../media/page_ground.dart';

/// Frame of a `KMediaCard`: hover and focus tracking, background
/// material, text and icon colours, the focus ring and the tap ink.
/// Package-private: not exported from the library.
///
/// State changes keep the content mounted in the same slot.
///
/// [builder] gets whether the pointer hovers or focus is inside the card
/// (the desktop play button reveals on it).
class KMediaCardFrame extends StatefulWidget {
  const KMediaCardFrame({
    super.key,
    required this.background,
    required this.ink,
    required this.soft,
    required this.radius,
    required this.onTap,
    required this.onLongPress,
    required this.builder,
    this.missing = false,
    this.focusable = false,
  });

  final Color background;
  final Color ink;
  final Color soft;
  final BorderRadius radius;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Widget Function(BuildContext context, bool engaged) builder;

  /// Draws a dashed outline (the item's file is gone); the focus ring
  /// replaces it while the row has keyboard focus.
  final bool missing;

  /// Keeps the row focusable by Tab and click when it has no tap action.
  final bool focusable;

  /// Width of the keyboard focus ring.
  static const double ringWidth = 2;

  /// Dashed outline of a missing row: width, dash and gap lengths.
  static const double dashWidth = 1;
  static const double dashLength = 4;
  static const double dashGap = 3;

  /// Key of the dashed outline, for tests.
  @visibleForTesting
  static const Key dashedKey = ValueKey('kMediaCardDashedOutline');

  @override
  State<KMediaCardFrame> createState() => _KMediaCardFrameState();
}

class _KMediaCardFrameState extends State<KMediaCardFrame> {
  bool _hovered = false;
  bool _focused = false;

  // The row's own focus node (the InkWell's): the ring shows when this node,
  // not a button inside the row, has primary focus.
  final FocusNode _node = FocusNode(debugLabel: 'KMediaCard');

  // Focus of a row that is focusable without any tap action (an editing
  // row): no InkWell action, so no tap semantics, cursor or Enter activation.
  final FocusNode _editNode = FocusNode(debugLabel: 'KMediaCard editing');

  bool get _hasTap => widget.onTap != null || widget.onLongPress != null;
  bool get _editOnly => widget.focusable && !_hasTap;
  bool get _primary => _node.hasPrimaryFocus || _editNode.hasPrimaryFocus;

  bool get _engaged => _hovered || _focused;

  @override
  void initState() {
    super.initState();
    _node.addListener(_onFocus);
    _editNode.addListener(_onFocus);
  }

  @override
  void dispose() {
    // A row disposed while focused never gets the blur notification.
    FocusManager.instance.removeHighlightModeListener(_onHighlightMode);
    _node.removeListener(_onFocus);
    _editNode.removeListener(_onFocus);
    _editNode.dispose();
    _node.dispose();
    super.dispose();
  }

  void _refresh() => setState(() {});

  bool _listening = false;

  // Only the row whose own node has primary focus can change its ring, so
  // only that row listens to the highlight mode.
  void _onFocus() {
    final focused = _primary;
    if (focused != _listening) {
      _listening = focused;
      if (focused) {
        FocusManager.instance.addHighlightModeListener(_onHighlightMode);
      } else {
        FocusManager.instance.removeHighlightModeListener(_onHighlightMode);
      }
    }
    _refresh();
  }

  void _onHighlightMode(FocusHighlightMode _) => _refresh();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ring =
        _primary &&
        FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Focus(
        focusNode: _editNode,
        canRequestFocus: _editOnly,
        skipTraversal: !_editOnly,
        onFocusChange: (v) => setState(() => _focused = v),
        child: Listener(
          // A click puts a focusable row in focus (an InkWell does not on
          // its own), so an editing row can be driven by keys.
          onPointerDown: widget.focusable
              ? (_) => (_hasTap ? _node : _editNode).requestFocus()
              : null,
          child: Material(
            color: widget.background,
            shape: RoundedRectangleBorder(borderRadius: widget.radius),
            clipBehavior: Clip.antiAlias,
            child: DefaultTextStyle.merge(
              style: TextStyle(color: widget.ink),
              child: IconTheme.merge(
                data: IconThemeData(color: widget.soft),
                // Light icon buttons read these: on a tinted row they keep
                // the row's ink instead of the theme colours.
                child: KIconButtonColors(
                  rest: widget.soft,
                  hover: widget.ink,
                  child: InkWell(
                    focusNode: _node,
                    onTap: widget.onTap,
                    onLongPress: widget.onLongPress,
                    // Hover and press are a state layer over the fill; the
                    // focus ring below replaces the default focus overlay.
                    overlayColor: WidgetStateProperty.resolveWith((states) {
                      if (states.contains(WidgetState.pressed)) {
                        return scheme.onSurface.withValues(
                          alpha: KRowColors.pressAlpha,
                        );
                      }
                      if (states.contains(WidgetState.hovered)) {
                        return scheme.onSurface.withValues(
                          alpha: KRowColors.hoverAlpha,
                        );
                      }
                      return Colors.transparent;
                    }),
                    child: Stack(
                      fit: StackFit.passthrough,
                      children: [
                        widget.builder(context, _engaged),
                        // Always present, so the content keeps its slot.
                        Positioned.fill(
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: widget.radius,
                                border: ring
                                    ? Border.all(
                                        color: scheme.primary,
                                        width: KMediaCardFrame.ringWidth,
                                      )
                                    : null,
                              ),
                              position: DecorationPosition.foreground,
                              child: widget.missing && !ring
                                  ? CustomPaint(
                                      key: KMediaCardFrame.dashedKey,
                                      painter: _DashedBorderPainter(
                                        color: scheme.outline,
                                        radius: widget.radius,
                                      ),
                                    )
                                  : null,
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
    );
  }
}

/// Keeps its room when hidden so the card does not shift; hidden children
/// stay focusable (Tab reveals them) but ignore the pointer.
class KMediaCardRevealed extends StatelessWidget {
  const KMediaCardRevealed({
    super.key,
    required this.visible,
    required this.child,
  });

  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      opacity: visible ? 1 : 0,
      duration: KMotion.duration(context, KMotion.fast),
      child: IgnorePointer(ignoring: !visible, child: child),
    );
  }
}

/// Selection overlay of a cover: a 35 % black scrim and an "on" [KCheckMark]
/// when selected, the bare ring while a selection is active. Stays mounted
/// across toggles so the mark animates.
class KMediaCardCoverCheck extends StatelessWidget {
  const KMediaCardCoverCheck({
    super.key,
    required this.circle,
    required this.selected,
    required this.selecting,
    this.radius = KRadius.sm,
  });

  final bool circle;

  /// Corners of a square cover (ignored for [circle]).
  final BorderRadius radius;
  final bool selected;

  /// A selection is active. Without it and without [selected] the overlay
  /// stays mounted (so the off animation plays) but its ring fades out.
  final bool selecting;

  @override
  Widget build(BuildContext context) {
    final instant = MediaQuery.disableAnimationsOf(context);
    return AnimatedContainer(
      duration: instant ? Duration.zero : KMotion.fast,
      decoration: BoxDecoration(
        color: selected
            ? Colors.black.withValues(alpha: 0.35)
            : Colors.transparent,
        shape: circle ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: circle ? null : radius,
      ),
      child: Center(
        child: AnimatedOpacity(
          opacity: selecting || selected ? 1 : 0,
          duration: instant ? Duration.zero : KMotion.fast,
          child: KCheckMark(
            size: 28,
            style: KCheckMarkStyle.cover,
            state: selected ? KCheckState.on : KCheckState.off,
          ),
        ),
      ),
    );
  }
}

/// Dashed 1 dp outline along a rounded rect (flat rows: a plain rect).
class _DashedBorderPainter extends CustomPainter {
  const _DashedBorderPainter({required this.color, required this.radius});

  final Color color;
  final BorderRadius radius;

  @override
  void paint(Canvas canvas, Size size) {
    const inset = KMediaCardFrame.dashWidth / 2;
    final path = Path()
      ..addRRect(radius.toRRect(Offset.zero & size).deflate(inset));
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = KMediaCardFrame.dashWidth;
    for (final metric in path.computeMetrics()) {
      var at = 0.0;
      while (at < metric.length) {
        final end = at + KMediaCardFrame.dashLength;
        canvas.drawPath(metric.extractPath(at, end), paint);
        at = end + KMediaCardFrame.dashGap;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorderPainter old) =>
      color != old.color || radius != old.radius;
}

/// Last child of a media row's Stack. The grid positions it against its
/// text block alone, which already excludes the cover and bottom padding.
class KMediaPlayingStripe extends StatelessWidget {
  const KMediaPlayingStripe({super.key, this.footer = false});

  final bool footer;

  @override
  Widget build(BuildContext context) => PositionedDirectional(
    start: 0,
    top: footer ? 0 : 10,
    bottom: footer ? 0 : 10,
    width: 4,
    child: IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.primary,
          borderRadius: const BorderRadiusDirectional.horizontal(
            end: Radius.circular(4),
          ),
        ),
      ),
    ),
  );
}

/// A page accent alone can fall below 4.5:1 once the translucent row fill
/// is added. Check the composed colour at every stop of a cover tint, even
/// when the cover arrives after the row. Only the playing title listens.
Widget kMediaTitle(
  BuildContext context, {
  required Color color,
  required Color fill,
  required Widget Function(Color) builder,
}) {
  final ground = KPageGround.maybeOf(context);
  if (ground == null) return builder(color);
  final scheme = Theme.of(context).colorScheme;
  final accent = color == scheme.primary;
  // Keep the same widget slot when playback or selection changes.
  return ListenableBuilder(
    listenable: accent ? ground : const AlwaysStoppedAnimation(0.0),
    builder: (context, _) {
      if (!accent || !ground.drawn) return builder(color);
      bool readable(Color ink) => ground.gradient.colors.every((stop) {
        final base = Color.alphaBlend(stop, ground.base);
        return contrastRatio(ink, Color.alphaBlend(fill, base)) >= 4.5;
      });
      if (readable(color)) return builder(color);
      final primary = Hct.fromInt(color.toARGB32());
      final tone = scheme.brightness == Brightness.light ? 30.0 : 90.0;
      final adjusted = Color(
        Hct.from(primary.hue, primary.chroma, tone).toInt(),
      );
      return builder(readable(adjusted) ? adjusted : scheme.onSurface);
    },
  );
}
