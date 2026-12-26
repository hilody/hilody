import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../tokens/k_motion.dart';
import '../tokens/k_shape.dart';
import 'k_focus_ring.dart';
import 'media/seek_focus_tracker.dart';

/// Tappable surface: slight scale and tonal overlay while pressed, haptic on
/// long press, focusable (Enter and Space activate it).
///
/// With [focusRing] the surface shows the 2 px `primary` keyboard ring, 2 px
/// clear of it, in place of the grey focus fill, and only while this surface
/// itself holds focus by the keyboard (not a child of it, not after a click).
class KPressable extends StatefulWidget {
  const KPressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.radius,
    this.focusRing = false,
    this.shrinks = true,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final BorderRadius? radius;
  final bool focusRing;

  /// Whether the surface scales down while pressed; off for one that covers
  /// other widgets, which would stand still under it.
  final bool shrinks;

  /// Gap between the surface and its keyboard ring, ring width included.
  static const double ringInset = 4;

  @override
  State<KPressable> createState() => _KPressableState();
}

class _KPressableState extends State<KPressable> {
  bool _pressed = false;

  // Only a surface that draws a ring needs its own node and a tracker (the
  // rest of the lists' rows pay nothing). Kept if `focusRing` goes off again.
  FocusNode? _node;
  SeekFocusTracker? _tracker;
  bool _wasPrimary = false;

  void _rebuild() {
    if (mounted && widget.focusRing) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _prepareRing();
  }

  @override
  void didUpdateWidget(KPressable oldWidget) {
    super.didUpdateWidget(oldWidget);
    _prepareRing();
  }

  void _prepareRing() {
    if (!widget.focusRing || _node != null) return;
    _node = FocusNode(debugLabel: 'KPressable')..addListener(_onFocus);
    _tracker = SeekFocusTracker(_rebuild);
  }

  /// The ring follows this node alone: a child (the seek band) that takes
  /// focus has its own ring and the surface gives its own up.
  void _onFocus() {
    final primary = _node!.hasPrimaryFocus;
    if (primary == _wasPrimary) return;
    _wasPrimary = primary;
    _tracker!.focusChanged(primary);
  }

  @override
  void dispose() {
    _node?.removeListener(_onFocus);
    _node?.dispose();
    _tracker?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final radius = widget.radius ?? KRadius.md;
    final animate = !MediaQuery.disableAnimationsOf(context);
    final longPress = widget.onLongPress;
    final surface = AnimatedScale(
      scale: widget.shrinks && _pressed && animate ? 0.97 : 1,
      duration: KMotion.fast,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          focusNode: _node,
          borderRadius: radius,
          focusColor: widget.focusRing ? Colors.transparent : null,
          onTap: widget.onTap,
          onLongPress: longPress == null
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  longPress();
                },
          onHighlightChanged: (v) => setState(() => _pressed = v),
          child: widget.child,
        ),
      ),
    );
    if (!widget.focusRing) return surface;
    const gap = KPressable.ringInset;
    return KFocusRing(
      focused: _tracker!.keyboardFocus(dragging: false),
      radius: BorderRadius.only(
        topLeft: Radius.elliptical(
          radius.topLeft.x + gap,
          radius.topLeft.y + gap,
        ),
        topRight: Radius.elliptical(
          radius.topRight.x + gap,
          radius.topRight.y + gap,
        ),
        bottomLeft: Radius.elliptical(
          radius.bottomLeft.x + gap,
          radius.bottomLeft.y + gap,
        ),
        bottomRight: Radius.elliptical(
          radius.bottomRight.x + gap,
          radius.bottomRight.y + gap,
        ),
      ),
      inset: gap,
      child: Listener(
        onPointerDown: (_) => _tracker!
          ..pointerDown()
          ..pointerFocuses(),
        child: surface,
      ),
    );
  }
}
