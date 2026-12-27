import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// A row that fills a height this large did not size itself.
///
/// Below the 100000 an [ErrorWidget] takes, so that one inside a column of the
/// row still reaches it.
const double _probeHeight = 50000;

/// What a row gets that fills any height and cannot tell that of its content.
const double _fallbackHeight = 800;

/// One row of a source in a list: as high as its content. One without such a
/// height (a failed build, a list) would put the songs out of reach, and gets
/// [_fallbackHeight].
class FiniteRow extends SingleChildRenderObjectWidget {
  const FiniteRow({super.key, super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderFiniteRow();
}

class _RenderFiniteRow extends RenderProxyBox {
  @override
  void performLayout() {
    final child = this.child!;
    child.layout(
      constraints.copyWith(maxHeight: _probeHeight),
      parentUsesSize: true,
    );
    if (child.size.height >= _probeHeight) {
      child.layout(
        constraints.copyWith(maxHeight: _contentHeight(child)),
        parentUsesSize: true,
      );
    }
    size = constraints.constrain(child.size);
  }

  /// The height of what [child] holds. An [Align] or a [Column] fills any
  /// height that ends, and still has to show all of its content.
  double _contentHeight(RenderBox child) {
    var height = 0.0;
    try {
      height = child.getMaxIntrinsicHeight(constraints.maxWidth);
    } catch (_) {
      // Debug builds throw for what cannot tell, such as a list.
    }
    return height > 0 && height < _probeHeight ? height : _fallbackHeight;
  }
}

/// A [SliverList] of columns that keeps what is at the top of the view where it
/// is when something above it changes height, such as a row that comes late.
/// At the start of the list nothing is kept, so such a row shows.
///
/// Each item is a [Column] with keyed children, which keep their render objects
/// while others come and go.
class SteadySliverList extends SliverList {
  SteadySliverList.builder({
    super.key,
    required NullableIndexedWidgetBuilder itemBuilder,
    required int itemCount,
  }) : super(
         delegate: SliverChildBuilderDelegate(
           itemBuilder,
           childCount: itemCount,
         ),
       );

  @override
  RenderSliverList createRenderObject(BuildContext context) =>
      _RenderSteadySliverList(
        childManager: context as SliverMultiBoxAdaptorElement,
      );
}

class _RenderSteadySliverList extends RenderSliverList {
  _RenderSteadySliverList({required super.childManager});

  /// The parts of the built items with where each starts and ends, top to
  /// bottom. Only the parent of a part may read its size, so a part ends where
  /// the next one starts.
  Iterable<(RenderBox, double, double)> _parts() sync* {
    for (var item = firstChild; item != null; item = childAfter(item)) {
      final start = childScrollOffset(item);
      if (start == null) continue;
      RenderBox? box = item;
      while (box is RenderProxyBox) {
        box = box.child;
      }
      if (box is! RenderFlex) continue;
      for (var part = box.firstChild; part != null;) {
        final next = box.childAfter(part);
        yield (
          part,
          start + _dy(part),
          start + (next == null ? paintExtentOf(item) : _dy(next)),
        );
        part = next;
      }
    }
  }

  static double _dy(RenderBox part) =>
      (part.parentData! as FlexParentData).offset.dy;

  /// The parts as the last layout left them. Not read again before the next
  /// one: a part that is new or has moved in its column has no offset yet.
  List<(RenderBox, double, double)> _laidOut = const [];

  @override
  void performLayout() {
    super.performLayout();
    final before = _laidOut;
    if (geometry!.scrollOffsetCorrection case final by?) {
      // The list found out where it starts and is laid out again from there:
      // what is on screen has the same place in the view, at new offsets.
      _laidOut = [
        for (final (part, at, end) in before) (part, at + by, end + by),
      ];
      return;
    }
    _laidOut = _parts().toList();
    final top = constraints.scrollOffset;
    if (top <= 0) return;
    final after = {for (final (part, at, _) in _laidOut) part: at};
    for (final (part, was, end) in before) {
      final now = after[part];
      if (end <= top || now == null) continue;
      // Never past the start of the page.
      final by = math.max(now - was, -top);
      if (by.abs() > Tolerance.defaultTolerance.distance) {
        geometry = SliverGeometry(scrollOffsetCorrection: by);
      }
      return;
    }
  }
}
