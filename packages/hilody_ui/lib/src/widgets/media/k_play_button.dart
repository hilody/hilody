import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../icons/k_icons.dart';
import '../../tokens/k_icon_size.dart';
import '../k_icon_button.dart';
import '../k_icon_button_face.dart' show busyShapeDiameter;
import 'k_ring_arc.dart';

/// Play / pause button. While [loading] (the player's "shown" state: the delay
/// is counted by the caller) a ring turns and the icon stays.
///
/// Looks: plain (a [KIconButton], the default) or [filled] (the Material
/// disc, optionally [size] square). The filled disc steps back inside its own
/// box and the ring runs on its old edge; the plain look has a 32 dp ring round
/// the icon, so it may be taller than the button's box. The ring has no layout
/// size and takes no taps. Its ticker runs only while loading or ending it, and
/// on screen. Not [playing] ends it at once. With reduced motion a dashed ring
/// stands still.
class KPlayButton extends StatefulWidget {
  const KPlayButton({
    super.key,
    required this.playing,
    required this.loading,
    required this.onPressed,
    required this.tooltip,
    this.semanticLabel,
    this.filled = false,
    this.iconSize,
    this.size,
    this.fill = 1,
  });

  /// Where the loading look is painted.
  @visibleForTesting
  static const loadingKey = ValueKey('k-play-button-loading');

  /// Shows the pause icon; else the play icon.
  final bool playing;

  /// Shows the loading ring.
  final bool loading;
  final VoidCallback onPressed;
  final String tooltip;

  /// Spoken label; [tooltip] when null.
  final String? semanticLabel;

  /// The Material disc, primary (the desktop player bar's main control).
  final bool filled;
  final double? iconSize;

  /// Width and height of the filled disc when it must be bigger than the icon
  /// needs. The plain look is its icon plus padding and ignores it.
  final double? size;

  /// How much of the filled disc is there, 0 to 1: at 0 the button looks
  /// plain. For a flight between the two looks.
  final double fill;

  @override
  State<KPlayButton> createState() => _KPlayButtonState();
}

class _KPlayButtonState extends State<KPlayButton>
    with SingleTickerProviderStateMixin {
  /// Gap between the loading ring and the keyboard focus ring.
  static const double _ringGap = 3;

  /// The Material icon button: its least disc and the padding round its glyph.
  static const double _minDisc = 40;
  static const double _discPadding = 8;

  late final KRingArcMotion _motion = KRingArcMotion(this)
    ..onRest = () => setState(() {});
  bool _focused = false;
  bool _built = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addHighlightModeListener(_onHighlightMode);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _motion.still = MediaQuery.disableAnimationsOf(context);
    _sync();
  }

  @override
  void didUpdateWidget(KPlayButton old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (!widget.playing) {
      _motion.snap();
    } else if (widget.loading) {
      _motion.load(settled: !_built);
    } else {
      _motion.land();
    }
    _built = true;
  }

  void _onHighlightMode(FocusHighlightMode _) {
    if (mounted && widget.filled) setState(() {});
  }

  @override
  void dispose() {
    FocusManager.instance.removeHighlightModeListener(_onHighlightMode);
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shown = _motion.loading;
    final icon = Icon(widget.playing ? KIcons.pause : KIcons.play);
    final label = widget.semanticLabel ?? widget.tooltip;
    return widget.filled
        ? Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onFocusChange: (focused) => setState(() => _focused = focused),
            child: _filled(icon, label, shown, scheme),
          )
        : _plain(icon, label, shown, scheme);
  }

  Widget _filled(Widget icon, String label, bool shown, ColorScheme scheme) {
    final size = widget.size;
    final diameter = math.max(
      _minDisc,
      size ?? (widget.iconSize ?? KIconSize.md) + 2 * _discPadding,
    );
    final disc = IconButton.filled(
      icon: icon,
      iconSize: widget.iconSize,
      style: size == null && !shown && widget.fill == 1
          ? null
          : IconButton.styleFrom(
              fixedSize: size == null ? null : Size.square(size),
              // Keep small discs tappable even on narrow desktop windows.
              tapTargetSize: size == null ? null : MaterialTapTargetSize.padded,
              // While loading the disc is painted below, where it can shrink.
              backgroundColor: shown
                  ? const Color(0x00000000)
                  : widget.fill == 1
                  ? null
                  : scheme.primary.withValues(alpha: widget.fill),
              foregroundColor: widget.fill == 1
                  ? null
                  : Color.lerp(
                      scheme.onSurfaceVariant,
                      scheme.onPrimary,
                      widget.fill,
                    ),
            ),
      tooltip: widget.tooltip,
      onPressed: widget.onPressed,
    );
    final focusRing =
        _focused &&
        shown &&
        FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
    return KIconButton.yieldSpace(
      // The label joins the button's own node: it stays focusable, focused
      // and enabled.
      child: MergeSemantics(
        child: Semantics(
          label: label,
          child: Stack(
            fit: StackFit.passthrough,
            clipBehavior: Clip.none,
            children: [
              // Always in the tree, so the button below keeps its state.
              Positioned.fill(
                child: _overlay(
                  scheme,
                  shown: shown,
                  diameter: diameter,
                  disc: scheme.primary.withValues(alpha: widget.fill),
                  focusRing: focusRing,
                ),
              ),
              disc,
            ],
          ),
        ),
      ),
    );
  }

  Widget _plain(Widget icon, String label, bool shown, ColorScheme scheme) {
    final s = widget.iconSize ?? KIconSize.md;
    final diameter = busyShapeDiameter(s);
    final grow = (diameter - s) / 2;
    return KIconButton(
      tooltip: widget.tooltip,
      semanticLabel: label,
      onPressed: widget.onPressed,
      size: s,
      // Only while the ring shows: idle focus looks as it always did.
      busy: shown,
      child: SizedBox.square(
        dimension: s,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: -grow,
              top: -grow,
              right: -grow,
              bottom: -grow,
              child: _overlay(scheme, shown: shown, diameter: diameter),
            ),
            Center(child: icon),
          ],
        ),
      ),
    );
  }

  /// The loading look, plus (filled) the keyboard focus ring outside it.
  Widget _overlay(
    ColorScheme scheme, {
    required bool shown,
    required double diameter,
    Color? disc,
    bool focusRing = false,
  }) {
    return ExcludeSemantics(
      child: IgnorePointer(
        child: Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: RepaintBoundary(
                child: CustomPaint(
                  key: KPlayButton.loadingKey,
                  painter: shown
                      ? _LoadingPainter(
                          _motion,
                          diameter: diameter,
                          disc: disc,
                          track: scheme.outlineVariant,
                          done: scheme.primary,
                        )
                      : null,
                ),
              ),
            ),
            if (focusRing)
              OverflowBox(
                maxWidth: diameter + 2 * _ringGap,
                maxHeight: diameter + 2 * _ringGap,
                child: SizedBox.square(
                  dimension: diameter + 2 * _ringGap,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: scheme.onSurface, width: 2),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The [disc] stepping back (filled look) and the ring on the circle of
/// [diameter] round the centre.
class _LoadingPainter extends CustomPainter {
  _LoadingPainter(
    this.motion, {
    required this.diameter,
    required this.disc,
    required this.track,
    required this.done,
  }) : super(repaint: motion);

  /// Share of the disc's radius given up while loading.
  static const double _shrink = 0.21;

  final KRingArcMotion motion;
  final double diameter;
  final Color? disc;
  final Color track;
  final Color done;

  @override
  void paint(Canvas canvas, Size size) {
    final soft = motion.soft;
    final centre = size.center(Offset.zero);
    if (disc case final color?) {
      canvas.drawCircle(
        centre,
        diameter / 2 * (1 - _shrink * soft),
        Paint()..color = color,
      );
    }
    final box = Rect.fromCircle(center: centre, radius: diameter / 2);
    canvas
      ..save()
      ..translate(box.left, box.top);
    KRingArcPainter(
      motion,
      track: track.withValues(alpha: track.a * soft),
      done: done.withValues(alpha: done.a * soft),
    ).paint(canvas, box.size);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LoadingPainter old) =>
      old.motion != motion ||
      old.diameter != diameter ||
      old.disc != disc ||
      old.track != track ||
      old.done != done;
}
