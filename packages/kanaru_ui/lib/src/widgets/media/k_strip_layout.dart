import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import 'now_playing_split_geometry.dart';

/// Where the parts of the strip go in a body [width] wide. Pure, so the order
/// in which a narrow body takes room away is tested without a widget.
class KStripPlan {
  const KStripPlan({
    required this.textWidth,
    required this.seekWidth,
    required this.groupLeft,
  });

  /// Room beside the strip's cover and between its edges: left and right
  /// padding, the gap around the seek group, the gap between the time labels
  /// and the bar.
  static const double edge = 24;
  static const double gap = 12;
  static const double timeGap = 8;

  /// The title is dropped when less than this is left for it, and the seek
  /// bar never gets shorter than this.
  static const double minTextWidth = 72;
  static const double minSeekWidth = 160;

  /// Width given to the text; 0 when it is dropped.
  final double textWidth;
  final double seekWidth;

  /// Left edge of the group (elapsed, bar, total).
  final double groupLeft;

  bool get showsText => textWidth >= minTextWidth;

  /// [leading] and [controls] are the natural widths of the cover and the
  /// buttons, [elapsed] and [total] those of the time labels.
  factory KStripPlan.compute({
    required double width,
    required double leading,
    required double controls,
    required double elapsed,
    required double total,
    required double desiredSeek,
  }) {
    final times = elapsed + total + 2 * timeGap;
    final minLeft = edge + leading + gap;
    final maxRight = width - edge - controls - gap;
    var seek = desiredSeek;
    // Last resort: shorten the bar, but not below its minimum.
    if (times + seek > maxRight - minLeft) {
      seek = math.max(minSeekWidth, maxRight - minLeft - times);
    }
    final group = times + seek;
    // Centred in the body while both sides fit; otherwise as near as it can.
    final centred = (width - group) / 2;
    final left = centred
        .clamp(minLeft, math.max(minLeft, maxRight - group))
        .toDouble();
    final text = left - gap - minLeft;
    return KStripPlan(
      textWidth: text >= minTextWidth ? text : 0,
      seekWidth: seek,
      groupLeft: left,
    );
  }
}

/// Lays out the six slots of `KNowPlayingStrip` by [KStripPlan]: leading,
/// text, elapsed, seek, total, controls.
class KStripLayout extends MultiChildRenderObjectWidget {
  const KStripLayout({super.key, required super.children})
    : assert(children.length == 6, 'six slots');

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderStrip();
}

class _StripData extends ContainerBoxParentData<RenderBox> {}

class _RenderStrip extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _StripData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _StripData> {
  List<RenderBox> _slots = const [];
  bool _textShown = true;

  List<RenderBox> _collect() {
    final out = <RenderBox>[];
    visitChildren((c) => out.add(c as RenderBox));
    return out;
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _StripData) child.parentData = _StripData();
  }

  @override
  void performLayout() {
    final slots = _slots = _collect();
    final [leading, text, elapsed, seek, total, controls] = slots;
    final width = constraints.maxWidth;
    final height = constraints.hasBoundedHeight
        ? constraints.maxHeight
        : constraints.minHeight;
    final loose = BoxConstraints.loose(Size(double.infinity, height));
    for (final c in [leading, elapsed, total, controls]) {
      c.layout(loose, parentUsesSize: true);
    }
    // Both labels get the room of the wider one, so the bar does not move
    // when the elapsed time gains a digit.
    final slot = math.max(elapsed.size.width, total.size.width);
    final plan = KStripPlan.compute(
      width: width,
      leading: leading.size.width,
      controls: controls.size.width,
      elapsed: slot,
      total: slot,
      desiredSeek: splitSeekWidth(width),
    );
    _textShown = plan.showsText;
    if (_textShown) {
      text.layout(
        BoxConstraints(maxWidth: plan.textWidth, maxHeight: height),
        parentUsesSize: true,
      );
    } else {
      text.layout(
        const BoxConstraints.tightFor(width: 0, height: 0),
        parentUsesSize: true,
      );
    }
    seek.layout(
      BoxConstraints(
        minWidth: plan.seekWidth,
        maxWidth: plan.seekWidth,
        maxHeight: height,
      ),
      parentUsesSize: true,
    );
    size = constraints.constrain(Size(width, height));
    double centre(RenderBox c) => (height - c.size.height) / 2;
    void put(RenderBox c, double x) =>
        (c.parentData! as _StripData).offset = Offset(x, centre(c));
    put(leading, KStripPlan.edge);
    put(text, KStripPlan.edge + leading.size.width + KStripPlan.gap);
    // The elapsed time sits against the bar, the total too.
    put(elapsed, plan.groupLeft + slot - elapsed.size.width);
    put(seek, plan.groupLeft + slot + KStripPlan.timeGap);
    put(total, plan.groupLeft + slot + 2 * KStripPlan.timeGap + plan.seekWidth);
    put(controls, width - KStripPlan.edge - controls.size.width);
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.constrain(
    Size(
      constraints.maxWidth,
      constraints.hasBoundedHeight
          ? constraints.maxHeight
          : constraints.minHeight,
    ),
  );

  @override
  void paint(PaintingContext context, Offset offset) {
    for (final child in _collect()) {
      if (child == _slots[1] && !_textShown) continue;
      context.paintChild(
        child,
        (child.parentData! as _StripData).offset + offset,
      );
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (final child in _collect().reversed) {
      if (child == _slots[1] && !_textShown) continue;
      final offset = (child.parentData! as _StripData).offset;
      final hit = result.addWithPaintOffset(
        offset: offset,
        position: position,
        hitTest: (result, transformed) =>
            child.hitTest(result, position: transformed),
      );
      if (hit) return true;
    }
    return false;
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    visitChildren((child) {
      if (child == _slots[1] && !_textShown) return;
      visitor(child);
    });
  }
}
