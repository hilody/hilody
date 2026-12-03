import 'dart:math' as math;
import 'dart:ui' as ui;

import 'seek_look.dart';

/// The dots or dashes of a flat bar's track: laid out once from the bar's
/// start, so the pattern never moves while playing; the played part is this
/// pattern clipped at the position (an element may be half played).
///
/// Dots: circles of diameter = thickness (at least 3 dp), gap 0.8 x diameter
/// (at least 3 dp). Dashes: rounded dashes of length 2.5 x thickness (at least
/// 8 dp), gap 1.2 x thickness (at least 4 dp), as high as the track; the
/// leftover is spread into the gaps so the last dash is whole and ends at the
/// track's end.
class FlatStrokePattern {
  FlatStrokePattern._(
    this.width,
    this.thickness,
    this.stroke,
    this.centreY,
    this.elements,
  ) : path = _pathOf(stroke, elements);

  /// The pattern of [stroke] over [width] for a track [thickness] thick,
  /// centred on [centreY].
  /// [KFlatStroke.solid] has no pattern: no elements.
  factory FlatStrokePattern.layout({
    required double width,
    required double thickness,
    required KFlatStroke stroke,
    required double centreY,
  }) {
    final elements = <ui.Rect>[];
    if (width > 0 && thickness > 0) {
      switch (stroke) {
        case KFlatStroke.solid:
          break;
        case KFlatStroke.dots:
          final d = math.max(3.0, thickness);
          final gap = math.max(3.0, d * 0.8);
          for (var x = 0.0; x + d <= width + 0.01; x += d + gap) {
            elements.add(ui.Rect.fromLTWH(x, centreY - d / 2, d, d));
          }
        case KFlatStroke.dashes:
          final length = math.max(8.0, thickness * 2.5);
          final gap = math.max(4.0, thickness * 1.2);
          // Whole dashes only: the leftover is spread into the gaps so the
          // last dash ends flush with the track instead of being cut. A track
          // shorter than two dashes keeps one dash cut to the width.
          final count = ((width + gap) / (length + gap)).floor();
          if (count < 2) {
            elements.add(
              ui.Rect.fromLTWH(
                0,
                centreY - thickness / 2,
                math.min(length, width),
                thickness,
              ),
            );
          } else {
            final step = (width - length) / (count - 1);
            for (var i = 0; i < count; i++) {
              elements.add(
                ui.Rect.fromLTWH(
                  i * step,
                  centreY - thickness / 2,
                  length,
                  thickness,
                ),
              );
            }
          }
      }
    }
    return FlatStrokePattern._(width, thickness, stroke, centreY, elements);
  }

  final double width;
  final double thickness;
  final KFlatStroke stroke;
  final double centreY;

  /// Bounds of each element, vertically centred on [centreY].
  final List<ui.Rect> elements;

  /// All elements as one path.
  final ui.Path path;

  bool matches(
    double width,
    double thickness,
    KFlatStroke stroke,
    double centreY,
  ) =>
      this.width == width &&
      this.thickness == thickness &&
      this.stroke == stroke &&
      this.centreY == centreY;

  static ui.Path _pathOf(KFlatStroke stroke, List<ui.Rect> elements) {
    final path = ui.Path();
    for (final r in elements) {
      if (stroke == KFlatStroke.dots) {
        path.addOval(r);
      } else {
        path.addRRect(
          ui.RRect.fromRectAndRadius(
            r,
            ui.Radius.circular(math.min(r.height / 2, r.width / 2)),
          ),
        );
      }
    }
    return path;
  }
}
