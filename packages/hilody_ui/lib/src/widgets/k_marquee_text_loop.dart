import 'package:material_ui/material_ui.dart';

import '../tokens/k_motion.dart';

/// The moving part of `KMarqueeText`: one controller covers the wait and the
/// slide of a loop, so there is no timer, and a frame only repaints the
/// transform and the fade (no `setState` per frame).
///
/// Not exported; the state is public only so tests can read [offset] and
/// [leftFade].
class KMarqueeLoop extends StatefulWidget {
  const KMarqueeLoop({
    required this.text,
    required this.style,
    required this.active,
    required this.boxWidth,
    required this.boxHeight,
    required this.textWidth,
    super.key,
  });

  final String text;
  final TextStyle? style;
  final bool active;
  final double boxWidth;
  final double boxHeight;
  final double textWidth;

  @override
  State<KMarqueeLoop> createState() => KMarqueeLoopState();
}

class KMarqueeLoopState extends State<KMarqueeLoop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: _duration,
  );
  bool? _tickerOn;
  bool _hover = false;

  /// Distance after which the copy sits where the text started.
  double get loop => widget.textWidth + KMotion.marqueeGap;

  Duration get _duration => Duration(
    microseconds:
        KMotion.marqueeWait.inMicroseconds +
        (loop / KMotion.marqueeSpeed * Duration.microsecondsPerSecond).round(),
  );

  /// How far the text has moved left, in logical px.
  double get offset {
    final elapsed = _controller.value * _duration.inMicroseconds;
    final moving = elapsed - KMotion.marqueeWait.inMicroseconds;
    if (moving <= 0) return 0;
    return (moving / Duration.microsecondsPerSecond * KMotion.marqueeSpeed)
        .clamp(0, loop)
        .toDouble();
  }

  /// Width of an edge fade: the token, but never more than half the box, so
  /// the two fades cannot overlap in a narrow box.
  double get fadeWidth => widget.boxWidth / 2 < KMotion.marqueeFade
      ? widget.boxWidth / 2
      : KMotion.marqueeFade;

  /// Width of the fade on the left edge for the current [offset].
  double get leftFade {
    final o = offset;
    final f = o < loop - o ? o : loop - o;
    return f.clamp(0, fadeWidth).toDouble();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final on = TickerMode.valuesOf(context).enabled;
    if (on != _tickerOn) {
      _tickerOn = on;
      _restart();
    }
  }

  @override
  void didUpdateWidget(KMarqueeLoop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text ||
        oldWidget.style != widget.style ||
        oldWidget.boxWidth != widget.boxWidth ||
        oldWidget.textWidth != widget.textWidth ||
        oldWidget.active != widget.active) {
      _restart();
    }
  }

  /// Back to the start, waiting again (when allowed to run).
  void _restart() {
    _controller
      ..stop()
      ..duration = _duration
      ..value = 0;
    _sync();
  }

  /// Runs from the current value, or holds it, depending on the state.
  void _sync() {
    if (widget.active && (_tickerOn ?? false) && !_hover) {
      if (!_controller.isAnimating) _controller.repeat();
    } else {
      _controller.stop();
    }
  }

  void _setHover(bool hover) {
    _hover = hover;
    _sync();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final copy = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(widget.text, style: widget.style, maxLines: 1, softWrap: false),
        const SizedBox(width: KMotion.marqueeGap),
        ExcludeSemantics(
          child: Text(
            widget.text,
            style: widget.style,
            maxLines: 1,
            softWrap: false,
          ),
        ),
      ],
    );
    return MouseRegion(
      onEnter: (_) => _setHover(true),
      onExit: (_) => _setHover(false),
      child: AnimatedBuilder(
        animation: _controller,
        child: copy,
        builder: (context, child) {
          final left = leftFade;
          final w = widget.boxWidth;
          return ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (_) => LinearGradient(
              colors: [
                left > 0 ? const Color(0x00000000) : const Color(0xFF000000),
                const Color(0xFF000000),
                const Color(0xFF000000),
                const Color(0x00000000),
              ],
              stops: [0, left / w, (w - fadeWidth) / w, 1],
            ).createShader(Rect.fromLTWH(0, 0, w, widget.boxHeight)),
            child: SizedBox(
              width: w,
              height: widget.boxHeight,
              child: ClipRect(
                child: OverflowBox(
                  alignment: AlignmentDirectional.centerStart,
                  minWidth: 0,
                  maxWidth: double.infinity,
                  child: Transform.translate(
                    offset: Offset(-offset, 0),
                    child: child,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
