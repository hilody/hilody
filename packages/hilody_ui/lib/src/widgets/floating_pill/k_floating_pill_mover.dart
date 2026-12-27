import 'package:material_ui/material_ui.dart';

import '../../tokens/k_motion.dart';
import 'k_floating_pill_motion.dart';

typedef PillBox = ({double x, double y, double width});

/// Where the pill stands and how it gets there. The owner fills in the area,
/// the insets and the floor, then calls [settle] or [retarget].
class KPillMover {
  KPillMover({required TickerProvider vsync, required this.side, this.height})
    : _clock = AnimationController.unbounded(vsync: vsync) {
    _clock.addListener(() {
      final spring = _spring;
      if (spring != null) box.value = spring.at(_clock.value);
    });
  }

  /// The drawn pill; null until first laid out.
  final box = ValueNotifier<PillBox?>(null);
  final AnimationController _clock;
  PillSpring? _spring;
  PillBox? _goal;
  late PillBox _start;

  /// The remembered edge and height ([KFloatingPill.height]), and whether it
  /// is tucked.
  KPillSide side;
  double? height;
  bool tucked = false;
  bool dragging = false;

  /// A finger is on it, from [catchAt] until [letGo] or [release]: only the
  /// drag moves it.
  bool held = false;

  int actions = 0;
  Size? area;
  late MediaQueryData media;
  double? floor;

  ({double top, double bottom}) get range => pillRange(
    areaHeight: area!.height,
    padding: media.viewPadding,
    keyboard: media.viewInsets.bottom,
    floor: floor,
  );

  /// The range heights are measured on: no floor, no keyboard, so neither of
  /// them changes what is remembered.
  ({double top, double bottom}) get _scale => pillRange(
    areaHeight: area!.height,
    padding: media.viewPadding,
    keyboard: 0,
  );

  /// The height that puts the top of the pill at [y].
  double heightOf(double y) {
    final (:top, :bottom) = _scale;
    if (bottom <= top) return height ?? KPillFeel.defaultHeight;
    return ((y - top) / (bottom - top)).clamp(0, 1);
  }

  PillBox get rest {
    final (:top, :bottom) = range;
    final width = tucked
        ? KPillGeometry.tuckedWidth
        : KPillGeometry.width(actions);
    return (
      x: pillRestX(
        side: side,
        tucked: tucked,
        width: width,
        areaWidth: area!.width,
        padding: media.viewPadding,
      ),
      y: pillClampY(
        _scale.top +
            (_scale.bottom - _scale.top) * (height ?? KPillFeel.defaultHeight),
        top,
        bottom,
      ),
      width: width,
    );
  }

  /// The first layout puts it in place; there is nothing to move from.
  void place() => box.value ??= _goal = rest;

  /// Goes to the resting place, from wherever the pill is now. A pill in
  /// flight keeps its speed unless [velocity] is given; without [animate] it is
  /// there at once.
  void settle({Offset? velocity, bool animate = true}) {
    final from = box.value;
    if (held || area == null || from == null) return;
    final to = _goal = rest;
    if (!animate || media.disableAnimations) {
      _clock.stop();
      box.value = to;
    } else if (_clock.isAnimating) {
      // The clock runs on: a restarted one stands still for a frame, so a
      // place that changes every frame would never be approached.
      _spring!.redirect(_clock.value, to, vx: velocity?.dx, vy: velocity?.dy);
    } else if (from != to) {
      final spring = _spring = PillSpring(
        from: from,
        to: to,
        vx: velocity?.dx ?? 0,
        vy: velocity?.dy ?? 0,
      );
      _clock.animateWith(spring);
    }
  }

  /// Moves only when the resting place changed by something one can see.
  void retarget({bool animate = true}) {
    if (held || area == null) return;
    final to = rest;
    final goal = _goal;
    if (goal != null &&
        (to.x - goal.x).abs() < 0.5 &&
        (to.y - goal.y).abs() < 0.5 &&
        (to.width - goal.width).abs() < 0.5) {
      return;
    }
    settle(animate: animate);
  }

  /// A finger landed: stop where it is.
  void catchAt() {
    held = true;
    _clock.stop();
    _goal = null;
    _start = box.value!;
  }

  /// The finger left without a drag; [settle] next.
  void letGo() => held = false;

  void drag(Offset total) {
    dragging = true;
    final (:top, :bottom) = range;
    const half = KPillGeometry.tuckedWidth / 2;
    final width = _start.width;
    final safe = media.viewPadding;
    box.value = (
      x: (_start.x + total.dx).clamp(
        safe.left + half - width,
        area!.width - safe.right - half,
      ),
      y: pillClampY(_start.y + total.dy, top, bottom),
      width: width,
    );
  }

  /// Takes the new side, height and tuck of a released drag; [settle] next.
  void release(Offset velocity) {
    final (:top, :bottom) = range;
    final now = box.value!;
    final to = pillRelease(
      side: side,
      start: _start.x,
      x: now.x,
      y: now.y,
      width: now.width,
      vx: velocity.dx,
      vy: velocity.dy,
      areaWidth: area!.width,
      padding: media.viewPadding,
      top: top,
      bottom: bottom,
    );
    dragging = false;
    held = false;
    side = to.side;
    height = heightOf(to.y);
    tucked = to.tucked;
  }

  void dispose() {
    _clock.dispose();
    box.dispose();
  }
}
