import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../domain/equalizer.dart';

/// Height of dB values above and below the plot.
const double equalizerPlotInset = 24;

/// Where [db] sits in a graph [height] tall.
double equalizerDbToY(double db, double height) =>
    height / 2 - db / equalizerMaxDb * (height / 2 - equalizerPlotInset);

/// Horizontal centre of [band] in a graph [width] wide.
double equalizerBandX(int band, double width) =>
    (band + 0.5) * width / equalizerFrequencies.length;

/// The true response of [levels] across [size], passing through every band's
/// dot. The filters are solved once for the whole line.
List<Offset> equalizerCurve(List<double> levels, Size size) {
  final gains = equalizerFilterGains(levels);
  final band = size.width / equalizerFrequencies.length;
  final xs = [
    for (var x = 0.0; x < size.width; x += 3) x,
    size.width,
    for (var i = 0; i < equalizerFrequencies.length; i++)
      equalizerBandX(i, size.width),
  ]..sort();
  return [
    for (final x in xs)
      Offset(
        x,
        equalizerDbToY(
          equalizerResponseDb(
            gains,
            math.min(
              23500,
              equalizerFrequencies.first * math.pow(2, x / band - 0.5),
            ),
          ).clamp(-13, 13).toDouble(),
          size.height,
        ),
      ),
  ];
}

Path equalizerPath(List<Offset> points) => Path()..addPolygon(points, false);
