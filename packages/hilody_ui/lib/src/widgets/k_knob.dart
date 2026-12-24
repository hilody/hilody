import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../tokens/k_shape.dart';
import '../tokens/k_space.dart';
import 'k_drag_area.dart';
import 'k_focus_ring.dart';

/// A round control for one value: a ring from [min] to [max] filled from the
/// middle, the number inside, [label] and [caption] under it.
///
/// Dragging up or to the right raises the value (no turning needed). A finger
/// only turns it sideways: an up or down swipe scrolls the page. A double tap
/// goes to 0 (or runs [onDoubleTap]), the arrow keys step by [step], Page
/// Up / Page Down by [pageStep]. The wheel steps it too, but only while it has
/// the focus (pressed, or reached with Tab); otherwise the page scrolls.
///
/// [onChanged] runs for every new value, [onCommitted] once when the finger
/// lets go and after each key, wheel or screen reader step. [onCanceled] runs
/// when the system takes the pointer away from a drag that changed the value.
class KKnob extends StatefulWidget {
  const KKnob({
    super.key,
    required this.value,
    required this.onChanged,
    required this.label,
    required this.valueText,
    this.onCommitted,
    this.onCanceled,
    this.caption,
    this.color,
    this.min = -1,
    this.max = 1,
    this.step = 0.1,
    this.pageStep,
    this.semanticText,
    this.onDoubleTap,
    this.reachMin,
    this.reachMax,
  });

  /// How far the pointer travels for one unit of value.
  static const double pixelsPerUnit = 8;

  final double value;
  final double min;
  final double max;

  /// How far [onChanged] may go when the owner can take more than the ring
  /// shows; default [min] and [max].
  final double? reachMin;
  final double? reachMax;
  final double step;

  /// Default: ten steps.
  final double? pageStep;
  final ValueChanged<double> onChanged;
  final VoidCallback? onCommitted;
  final VoidCallback? onCanceled;
  final String label;
  final String? caption;
  final Color? color;

  /// Replaces the step to 0 of a double tap.
  final VoidCallback? onDoubleTap;

  /// The number shown inside the ring.
  final String Function(double value) valueText;

  /// What a screen reader says for a value; default [valueText].
  final String Function(double value)? semanticText;

  @override
  State<KKnob> createState() => _KKnobState();
}

class _KKnobState extends State<KKnob> {
  static const Size _dial = Size(104, 96);

  /// A step per this much scroll, so a high resolution wheel does not run away.
  static const double _wheelScroll = 40;

  final FocusNode _node = FocusNode(debugLabel: 'KKnob');
  bool _focused = false;

  /// The focus came from a press, which shows no ring until a key is used.
  bool _byPointer = false;
  bool _hover = false;
  double _scroll = 0;

  /// Where the running drag is counted from, and the value it started at.
  Offset _from = Offset.zero;
  double? _start;
  bool _touch = false;

  /// The last value reported, until the parent brings it back: steps within
  /// one frame add up.
  double? _sent;

  double get _origin => _sent ?? widget.value;

  @override
  void didUpdateWidget(KKnob old) {
    super.didUpdateWidget(old);
    if (_start == null) _sent = null;
  }

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  double _clamp(double v) => v.clamp(widget.min, widget.max).toDouble();

  double _reach(double v) => v
      .clamp(widget.reachMin ?? widget.min, widget.reachMax ?? widget.max)
      .toDouble();

  bool _send(double value) {
    final v = _reach(value);
    if (v == _origin) return false;
    _sent = v;
    widget.onChanged(v);
    return true;
  }

  void _stepTo(double value) {
    if (_send(value)) widget.onCommitted?.call();
  }

  void _drag(Offset at) {
    final start = _start;
    if (start == null) return;
    final travel = at.dx - _from.dx + (_touch ? 0 : _from.dy - at.dy);
    final steps = (travel / KKnob.pixelsPerUnit / widget.step).round();
    _send(start + steps * widget.step);
  }

  void _end({required bool canceled}) {
    final start = _start;
    if (start == null) return;
    final changed = _sent != null;
    _start = null;
    _sent = null;
    if (!changed) return;
    (canceled ? widget.onCanceled : widget.onCommitted)?.call();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final page = widget.pageStep ?? widget.step * 10;
    final delta = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowUp ||
      LogicalKeyboardKey.arrowRight => widget.step,
      LogicalKeyboardKey.arrowDown ||
      LogicalKeyboardKey.arrowLeft => -widget.step,
      LogicalKeyboardKey.pageUp => page,
      LogicalKeyboardKey.pageDown => -page,
      _ => null,
    };
    if (delta == null) return KeyEventResult.ignored;
    setState(() => _byPointer = false);
    _stepTo(_origin + delta);
    return KeyEventResult.handled;
  }

  void _onSignal(PointerSignalEvent event) {
    // Without focus the wheel is the page's: a knob that scrolls under a
    // resting pointer must not turn.
    if (event is! PointerScrollEvent || !_node.hasPrimaryFocus) return;
    // Claimed, so the page under the knob does not scroll.
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      _scroll += event.scrollDelta.dy;
      final notches = (_scroll / _wheelScroll).truncate();
      if (notches == 0) return;
      _scroll -= notches * _wheelScroll;
      _stepTo(_origin - notches.sign * widget.step);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final v = _clamp(widget.value);
    final spoken = widget.semanticText ?? widget.valueText;
    return Semantics(
      container: true,
      slider: true,
      focusable: true,
      label: widget.label,
      value: spoken(v),
      increasedValue: spoken(_clamp(v + widget.step)),
      decreasedValue: spoken(_clamp(v - widget.step)),
      onIncrease: () => _stepTo(_origin + widget.step),
      onDecrease: () => _stepTo(_origin - widget.step),
      child: ExcludeSemantics(
        child: Focus(
          focusNode: _node,
          onKeyEvent: _onKey,
          onFocusChange: (focused) => setState(() {
            _focused = focused;
            if (!focused) _byPointer = false;
          }),
          child: MouseRegion(
            cursor: SystemMouseCursors.resizeUpDown,
            onEnter: (_) => setState(() => _hover = true),
            onExit: (_) => setState(() => _hover = false),
            child: Listener(
              onPointerSignal: _onSignal,
              child: KDragArea(
                sidewaysTouch: true,
                onStart: (_, kind) {
                  _node.requestFocus();
                  _touch = kind == PointerDeviceKind.touch;
                  _start = _origin;
                  _sent = null;
                  setState(() => _byPointer = true);
                },
                onDragStart: (at) => _from = at,
                onUpdate: _drag,
                onEnd: () => _end(canceled: false),
                onCancel: () => _end(canceled: true),
                onDoubleTap: widget.onDoubleTap ?? () => _stepTo(0),
                child: KFocusRing(
                  focused: _focused && !_byPointer,
                  radius: KRadius.md,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: KSpace.x1),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CustomPaint(
                          size: _dial,
                          painter: _KnobPainter(
                            at: _angle(v),
                            zero: _angle(_clamp(0)),
                            color: widget.color ?? scheme.primary,
                            track: scheme.outlineVariant,
                            disc: _hover
                                ? scheme.surfaceContainerHighest
                                : scheme.surfaceContainerHigh,
                            text: widget.valueText(v),
                            style: theme.textTheme.titleLarge!.copyWith(
                              color: scheme.onSurface,
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                            direction: Directionality.of(context),
                          ),
                        ),
                        Text(
                          widget.label,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleSmall,
                        ),
                        if (widget.caption != null)
                          Text(
                            widget.caption!,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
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

  /// Degrees from twelve o'clock: [KKnob.min] at -135, [KKnob.max] at 135.
  double _angle(double v) =>
      (v - widget.min) / (widget.max - widget.min) * 270 - 135;
}

class _KnobPainter extends CustomPainter {
  _KnobPainter({
    required this.at,
    required this.zero,
    required this.color,
    required this.track,
    required this.disc,
    required this.text,
    required this.style,
    required this.direction,
  });

  final double at;
  final double zero;
  final Color color;
  final Color track;
  final Color disc;
  final String text;
  final TextStyle style;
  final TextDirection direction;

  static double _radians(double degrees) => (degrees - 90) * math.pi / 180;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = Offset(size.width / 2, size.width / 2);
    final arc = Rect.fromCircle(center: centre, radius: 42);
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      arc,
      _radians(-135),
      270 * math.pi / 180,
      false,
      ring..color = track,
    );
    if (at != zero) {
      canvas.drawArc(
        arc,
        _radians(math.min(zero, at)),
        (at - zero).abs() * math.pi / 180,
        false,
        ring..color = color,
      );
    }
    canvas.drawCircle(centre, 31, Paint()..color = disc);
    final way = Offset.fromDirection(_radians(at));
    canvas.drawLine(
      centre + way * 29,
      centre + way * 23,
      Paint()
        ..color = color
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round,
    );
    final number = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: direction,
    )..layout();
    number.paint(canvas, centre - number.size.center(Offset.zero));
    number.dispose();
  }

  @override
  bool shouldRepaint(_KnobPainter old) =>
      old.at != at ||
      old.zero != zero ||
      old.color != color ||
      old.track != track ||
      old.disc != disc ||
      old.text != text ||
      old.style != style;
}
