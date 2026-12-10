import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../icons/k_icons.dart';
import '../../tokens/k_icon_size.dart';
import '../../tokens/k_motion.dart';
import '../../tokens/k_space.dart';
import '../k_icon_button.dart';

part 'k_play_loading_shape.dart';

/// Play / pause button. While [loading] (the player's "shown" state: the delay
/// is counted by the caller) the disc itself changes shape, blank inside and
/// without an icon. A button without a disc (the mini player) shows a shape
/// a third larger than its icon in place of the icon.
///
/// Looks: plain (a [KIconButton], the default) or [filled] (the Material
/// disc, optionally [size] square). The shape is drawn under the icon and
/// has no layout size of its own; it takes no taps. In the filled look it
/// stays inside the disc box. In the plain look it is a third larger than
/// the icon, at most as wide as the button, and so may be taller than the
/// button's box. Its ticker runs only while loading and on screen. With
/// reduced motion one shape stands still and the icon stays on top of it.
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
  });

  /// Shows the pause icon; else the play icon.
  final bool playing;

  /// Shows the loading shape in place of the icon.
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

  @override
  State<KPlayButton> createState() => _KPlayButtonState();
}

class _KPlayButtonState extends State<KPlayButton>
    with SingleTickerProviderStateMixin {
  /// Gap between the shape and the keyboard focus ring.
  static const double _ringGap = 3;

  // Keeps the glyph (and the icon fade) alive when the button swaps its
  // focus ring layout as the shape comes and goes.
  final GlobalKey _plainGlyphKey = GlobalKey();

  final _ShapeClock _clock = _ShapeClock();
  late final Ticker _ticker = createTicker(_onTick);
  _Phase _phase = _Phase.idle;
  bool _still = false;
  bool _focused = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final was = _still;
    _still = MediaQuery.disableAnimationsOf(context);
    if (was != _still && _phase == _Phase.loading) {
      // Reduced motion changed during a load: snap to the still shape, or
      // start the morph again.
      _clock.reset(still: _still);
      if (_ticker.isActive) _ticker.stop();
      if (!_still) _ticker.start();
    }
    _reconcile();
  }

  @override
  void didUpdateWidget(KPlayButton old) {
    super.didUpdateWidget(old);
    _reconcile();
  }

  /// Brings the phase in line with `widget.loading`. A repeated `loading`
  /// keeps the running shape.
  void _reconcile() {
    if (widget.loading) {
      if (_phase != _Phase.loading) _enter();
      if (_still && _ticker.isActive) _ticker.stop();
    } else if (_phase == _Phase.loading) {
      _leave();
    } else if (_phase == _Phase.settling && _still) {
      _phase = _Phase.idle;
      _ticker.stop();
    }
  }

  void _enter() {
    _phase = _Phase.loading;
    _clock.reset(still: _still);
    if (_ticker.isActive) _ticker.stop();
    if (!_still) _ticker.start();
  }

  void _leave() {
    // The plain look has no disc to settle into: the shape just goes.
    final from = _still || !widget.filled
        ? _circle
        : _nearestShape(_clock.elapsed);
    if (from == _circle) {
      _phase = _Phase.idle;
      _ticker.stop();
      return;
    }
    _phase = _Phase.settling;
    _clock
      ..settleFrom = from
      ..settleStart = _clock.elapsed;
  }

  void _onTick(Duration elapsed) {
    _clock.tick(elapsed);
    if (_phase == _Phase.settling &&
        elapsed - _clock.settleStart >= KMotion.loadingSettle) {
      _ticker.stop();
      setState(() => _phase = _Phase.idle);
    }
  }

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addHighlightModeListener(_onHighlightMode);
  }

  void _onHighlightMode(FocusHighlightMode _) {
    if (mounted && widget.filled) setState(() {});
  }

  @override
  void dispose() {
    FocusManager.instance.removeHighlightModeListener(_onHighlightMode);
    _ticker.dispose();
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shown = _phase != _Phase.idle;
    final hideIcon = widget.loading && !_still;
    final icon = AnimatedOpacity(
      opacity: hideIcon ? 0 : 1,
      // Fades out when the shape starts; back at once when it ends, and
      // never fades with reduced motion.
      duration: widget.loading && !_still ? KMotion.normal : Duration.zero,
      child: Icon(widget.playing ? KIcons.pause : KIcons.play),
    );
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
    final disc = IconButton.filled(
      icon: icon,
      iconSize: widget.iconSize,
      style: size == null && !shown
          ? null
          : IconButton.styleFrom(
              fixedSize: size == null ? null : Size.square(size),
              // The shape is the disc while it shows.
              backgroundColor: shown ? const Color(0x00000000) : null,
            ),
      tooltip: widget.tooltip,
      onPressed: widget.onPressed,
    );
    final ring =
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
              if (shown) Positioned.fill(child: _overlay(scheme, ring: ring)),
              disc,
            ],
          ),
        ),
      ),
    );
  }

  Widget _plain(Widget icon, String label, bool shown, ColorScheme scheme) {
    final s = widget.iconSize ?? KIconSize.md;
    // A third larger than the icon, but never wider than the button.
    final diameter = math.min(s * 4 / 3, s + 2 * KSpace.x2);
    final grow = (diameter - s) / 2;
    return KIconButton(
      tooltip: widget.tooltip,
      semanticLabel: label,
      onPressed: widget.onPressed,
      size: s,
      // Only while the shape shows: idle focus looks as it always did.
      busy: shown,
      // The icon sits on the primary shape while it shows.
      color: shown ? scheme.onPrimary : null,
      child: SizedBox.square(
        key: _plainGlyphKey,
        dimension: s,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            if (shown)
              Positioned(
                left: -grow,
                top: -grow,
                right: -grow,
                bottom: -grow,
                child: _overlay(scheme),
              ),
            Center(child: icon),
          ],
        ),
      ),
    );
  }

  /// The shape, plus (filled look) the keyboard focus ring outside it.
  Widget _overlay(ColorScheme scheme, {bool ring = false}) {
    return ExcludeSemantics(
      child: IgnorePointer(
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _PlayLoadingShapePainter(
                    clock: _clock,
                    color: scheme.primary,
                  ),
                ),
              ),
            ),
            if (ring)
              Positioned.fill(
                left: -_ringGap,
                top: -_ringGap,
                right: -_ringGap,
                bottom: -_ringGap,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: scheme.onSurface, width: 2),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
