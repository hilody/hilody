import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../icons/k_icons.dart';
import '../../tokens/k_icon_size.dart';
import '../../tokens/k_motion.dart';
import '../k_icon_button.dart';

part 'k_play_loading_shape.dart';

/// Play / pause button. While [loading] (the player's "shown" state: the delay
/// is counted by the caller) the disc itself changes shape, blank inside and
/// without an icon. A button without a disc (the mini player) shows a shape
/// a third larger than its icon in place of the icon.
///
/// Looks: plain (a [KIconButton], the default) or [filled] (the Material
/// disc, optionally [size] square). The shape is drawn over the button: it
/// has no size of its own, takes no taps and never leaves the box of the
/// disc. Its ticker runs only while loading and on screen. With reduced
/// motion one shape stands still and the icon stays.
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

  final _ShapeClock _clock = _ShapeClock();
  late final Ticker _ticker = createTicker(_onTick);
  _Phase _phase = _Phase.idle;
  bool _still = false;
  bool _focused = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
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
    final from = _still ? _circle : _nearestShape(_clock.elapsed);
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
  void dispose() {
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
      // Fades out when the shape starts; back at once when it ends.
      duration: widget.loading ? KMotion.normal : Duration.zero,
      child: Icon(widget.playing ? KIcons.pause : KIcons.play),
    );
    final label = widget.semanticLabel ?? widget.tooltip;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) => setState(() => _focused = focused),
      child: widget.filled
          ? _filled(icon, label, shown)
          : _plain(icon, label, shown, scheme),
    );
  }

  Widget _filled(Widget icon, String label, bool shown) {
    final scheme = Theme.of(context).colorScheme;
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
    return KIconButton.yieldSpace(
      child: Semantics(
        container: true,
        button: true,
        label: label,
        onTap: widget.onPressed,
        excludeSemantics: true,
        child: Stack(
          fit: StackFit.passthrough,
          clipBehavior: Clip.none,
          children: [
            disc,
            if (shown) Positioned.fill(child: _overlay(scheme.primary, scheme)),
          ],
        ),
      ),
    );
  }

  Widget _plain(Widget icon, String label, bool shown, ColorScheme scheme) {
    return KIconButton(
      tooltip: widget.tooltip,
      semanticLabel: label,
      onPressed: widget.onPressed,
      size: widget.iconSize ?? KIconSize.md,
      child: LayoutBuilder(
        builder: (context, box) {
          // The shape is a third larger than the icon, centred on it.
          final grow = box.biggest.shortestSide / 6;
          return Stack(
            fit: StackFit.passthrough,
            clipBehavior: Clip.none,
            children: [
              icon,
              if (shown)
                Positioned(
                  left: -grow,
                  top: -grow,
                  right: -grow,
                  bottom: -grow,
                  child: _overlay(scheme.primary, scheme),
                ),
            ],
          );
        },
      ),
    );
  }

  /// The shape, plus the focus ring while the keyboard has focus.
  Widget _overlay(Color color, ColorScheme scheme) {
    final ring =
        _focused &&
        FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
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
                    color: color,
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
