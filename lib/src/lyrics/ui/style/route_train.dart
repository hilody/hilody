import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:super_sliver_list/super_sliver_list.dart';

import '../../domain/lyric_stanzas.dart';
import '../../domain/lyrics.dart';
import 'lyric_rows.dart';
import 'lyrics_row_geometry.dart';
import 'route_row.dart';

/// Finds the layer of the train (tests read its painter and its [RouteTrain]).
const Key routeTrainKey = ValueKey('route-train');

/// How much of [line], that ends at [end], has been sung [at] this position;
/// nothing without an end.
double routeShare(LyricLine line, Duration? end, Duration at) {
  if (end == null) return 0;
  final length = (end - line.time).inMicroseconds;
  if (length <= 0) return 0;
  return clampDouble((at - line.time).inMicroseconds / length, 0, 1);
}

/// Where the leg from each line ends: the time of the next station shown, so a
/// short stretch without words does not bring the train in early.
List<Duration?> routeLegEnds(List<LyricLine> lines, List<LyricRow> rows) {
  final ends = lyricLineEnds(lines);
  Duration? end;
  for (var i = lines.length - 1; i >= 0; i--) {
    // Nothing is shown after these: they keep their own end.
    ends[i] = end == null || end <= lines[i].time ? ends[i] : end;
    if (!rows[i].hidden) end = lines[i].time;
  }
  return ends;
}

/// Says when the train has to be drawn again: after a scroll, a change of the
/// sung line or of the rows' heights, and for the [clock] only once the train
/// has moved by a pixel of the screen.
class RouteTrain extends ChangeNotifier {
  RouteTrain({
    required this.lines,
    required this.rows,
    required this.ends,
    required this.active,
    required this.scroll,
    required this.clock,
  }) {
    active.addListener(moved);
    scroll.addListener(moved);
    clock?.addListener(_tick);
  }

  final List<LyricLine> lines;
  final List<LyricRow> rows;
  final List<Duration?> ends;
  final ValueListenable<int> active;
  final Listenable scroll;
  final ValueListenable<Duration>? clock;

  /// The box the layer is drawn in.
  final GlobalKey frame = GlobalKey();

  /// Reduced motion: the train waits at the station of the sung line.
  bool still = false;

  /// One pixel of the screen.
  double pixel = 1;

  /// Where the train was last drawn; null when it was not.
  Offset? drawn;

  /// How often the layer has been drawn.
  @visibleForTesting
  int paints = 0;

  /// The leg from the sung station to the next and how far down it the train
  /// was, as drawn.
  double _leg = 0;
  double _travel = 0;

  /// The sung line, the first before any.
  int get index => active.value < 0 ? 0 : active.value;

  double get share {
    final at = active.value;
    if (still || clock == null || at < 0 || rows[at].last) return 0;
    return routeShare(lines[at], ends[at], clock!.value);
  }

  /// The rows may stand elsewhere.
  void moved() => notifyListeners();

  void _tick() {
    if (drawn != null && (share * _leg - _travel).abs() >= pixel) moved();
  }

  @override
  void dispose() {
    active.removeListener(moved);
    scroll.removeListener(moved);
    clock?.removeListener(_tick);
    super.dispose();
  }
}

/// The part of the track being run and the train on it, over the rows: the
/// train lies across two of them. Rows are measured while it paints, so it
/// stands with them in every frame.
class RouteTrainPainter extends CustomPainter {
  RouteTrainPainter({
    required this.train,
    required this.built,
    required this.list,
    required this.station,
    required this.centered,
    required this.scaler,
    required this.scheme,
  }) : super(repaint: train);

  final RouteTrain train;
  final Map<int, BuildContext> built;
  final ListController list;

  /// [routeStation] of a line.
  final double Function(int index) station;
  final bool centered;
  final TextScaler scaler;
  final ColorScheme scheme;

  static const double _side = 28;

  @override
  void paint(Canvas canvas, Size size) {
    train.paints++;
    train.drawn = null;
    final box = train.frame.currentContext?.findRenderObject();
    if (box is! RenderBox || train.rows.isEmpty) return;
    final index = train.index;
    final rect = lyricsRowPlace(
      index,
      built: built,
      list: list,
      frame: box,
    ).rect;
    if (rect == null) return;
    final row = train.rows[index];
    final gap = train.lines[index].isGap;
    // The train runs to the next station, which stands lower or higher than
    // this one when only one of the two lines has readings above it.
    final next = train.rows.indexWhere((r) => !r.hidden, index + 1);
    // A row that is not shown has no station: the train waits at the next.
    final from = station(row.hidden && next >= 0 ? next : index);
    final below = next < 0 ? from : station(next);
    final leg = rect.height + below - from;
    final travel = train.share * leg;
    final x =
        rect.left + routeTrackX(scaler, width: rect.width, centered: centered);
    train
      .._leg = leg
      .._travel = travel
      ..drawn = Offset(x, rect.top + from + travel);
    canvas.clipRect(Offset.zero & size);

    if (travel > 0) {
      // Not across the station it left.
      final ring = row.again != null
          ? 10.0
          : gap
          ? 5.0
          : 8.0;
      final rail = Paint()..color = scheme.primary;
      for (final (top, bottom) in routeRail(
        height: rect.height,
        station: from,
        next: below,
        centered: centered,
        gap: gap,
      )) {
        final start = math.max(top, from + ring);
        final end = math.min(bottom, from + travel);
        if (end <= start) continue;
        paintRouteRail(
          canvas,
          x,
          rect.top + start,
          rect.top + end,
          rail,
          dashed: gap,
          from: rect.top + top,
        );
      }
    }

    // A centred name stands on the track; the train goes behind it.
    if (centered &&
        travel > math.max(32, scaler.scale(16)) - from - _side / 2 &&
        travel < rect.height - (gap ? 30 : 16)) {
      return;
    }
    paintRouteTrain(
      canvas,
      Rect.fromCenter(center: train.drawn!, width: _side, height: _side),
      scheme,
    );
  }

  @override
  bool shouldRepaint(RouteTrainPainter old) => true;
}

/// The train: a rounded box with a note, ringed in the surface colour.
void paintRouteTrain(Canvas canvas, Rect rect, ColorScheme scheme) {
  final shape = RRect.fromRectAndRadius(
    rect,
    Radius.circular(rect.height * .32),
  );
  final at = rect.center;
  // The note is drawn on a box of 28.
  final k = rect.height / 28;
  Offset p(double dx, double dy) => at + Offset(dx * k, dy * k);
  canvas
    ..drawRRect(shape.inflate(3), Paint()..color = scheme.surface)
    ..drawRRect(shape, Paint()..color = scheme.primary)
    ..drawCircle(p(-2.8, 4.2), 3.6 * k, Paint()..color = scheme.onPrimary)
    ..drawPath(
      Path()
        ..moveTo(p(.6, 4.2).dx, p(.6, 4.2).dy)
        ..lineTo(p(.6, -5.6).dx, p(.6, -5.6).dy)
        ..lineTo(p(6.2, -7).dx, p(6.2, -7).dy),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2 * k
        ..color = scheme.onPrimary,
    );
}

/// One level leg of the track for the bottom card: the train runs to the
/// station of the next line. Without a [position] it waits at the start.
class RouteLegPainter extends CustomPainter {
  RouteLegPainter({
    required this.line,
    required this.end,
    required this.position,
    required this.scheme,
  }) : super(repaint: position);

  /// The sung line; null before the first.
  final LyricLine? line;
  final Duration? end;
  final ValueListenable<Duration>? position;
  final ColorScheme scheme;

  static const Size trainSize = Size(28, 20);

  double get share => line == null || position == null
      ? 0
      : routeShare(line!, end, position!.value);

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    final track = RRect.fromLTRBR(
      6,
      y - 3,
      size.width - 6,
      y + 3,
      const Radius.circular(3),
    );
    final left = share * (size.width - trainSize.width - 2);
    canvas
      ..drawRRect(
        track,
        Paint()..color = scheme.onSurface.withValues(alpha: .24),
      )
      ..drawRect(
        Rect.fromLTRB(track.left, track.top, math.max(6, left), track.bottom),
        Paint()..color = scheme.primary,
      )
      ..drawCircle(
        Offset(size.width - 8, y),
        8,
        Paint()..color = scheme.onSurfaceVariant,
      )
      ..drawCircle(
        Offset(size.width - 8, y),
        4,
        Paint()..color = scheme.surface,
      );
    paintRouteTrain(
      canvas,
      Offset(left + 1, y - trainSize.height / 2) & trainSize,
      scheme,
    );
  }

  @override
  bool shouldRepaint(RouteLegPainter old) =>
      old.line != line ||
      old.end != end ||
      old.position != position ||
      old.scheme != scheme;
}
