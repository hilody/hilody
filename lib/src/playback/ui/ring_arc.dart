import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/scheduler.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

/// What a progress ring draws: an arc in turns from the top, or with [dashed]
/// a still dashed ring (loading with reduced motion).
typedef RingArc = ({double start, double sweep, bool dashed});

enum _Move { none, spin, land, retract }

/// The motion of a progress ring between progress and loading. Its ticker runs
/// only while the arc loads or moves; plain progress asks for no frame.
class RingArcMotion extends ValueNotifier<RingArc> {
  RingArcMotion(TickerProvider vsync)
    : super((start: 0, sweep: 0, dashed: false)) {
    _ticker = vsync.createTicker(_tick);
  }

  /// Share of the ring the loading arc covers.
  static const double loadingSweep = 0.28;

  late final Ticker _ticker;

  /// Reduced motion: no frames, and loading is the dashed ring.
  bool still = false;

  double _progress = 0;
  _Move _move = _Move.none;
  double _fromStart = 0;
  double _fromSweep = 0;

  /// The share of the song. With [newSong] the arc of the last one draws back
  /// instead of jumping.
  void progress(double share, {bool newSong = false}) {
    _progress = share;
    if (value.dashed) return;
    if (newSong && !still && _move != _Move.spin && value.sweep > share) {
      _fromStart = 0;
      _fromSweep = value.sweep;
      _run(_Move.retract);
    } else if (_move == _Move.none) {
      value = (start: 0, sweep: share, dashed: false);
    }
  }

  /// Loading: the arc turns into a segment going round.
  void load() {
    if (still) {
      _end();
      value = (start: 0, sweep: _progress, dashed: true);
    } else if (_move != _Move.spin) {
      _fromSweep = value.dashed ? _progress : value.sweep;
      _run(_Move.spin);
    }
  }

  /// Sound came: the segment runs to the top and becomes the progress.
  void land() {
    if (still || value.dashed) {
      snap();
    } else if (_move == _Move.spin) {
      _fromStart = value.start;
      _fromSweep = value.sweep;
      _run(_Move.land);
    }
  }

  /// The plain progress at once (pause, error).
  void snap() {
    _end();
    value = (start: 0, sweep: _progress, dashed: false);
  }

  void _run(_Move move) {
    _move = move;
    _ticker
      ..stop()
      ..start();
  }

  void _end() {
    _move = _Move.none;
    _ticker.stop();
  }

  void _tick(Duration elapsed) {
    double part(Duration of) => elapsed.inMicroseconds / of.inMicroseconds;
    double eased(double t) => Curves.easeOutCubic.transform(math.min(t, 1));
    if (_move == _Move.spin) {
      final grow = eased(part(KMotion.ringLoadingIn));
      value = (
        start: part(KMotion.ringLoadingTurn) % 1,
        sweep: lerpDouble(_fromSweep, loadingSweep, grow)!,
        dashed: false,
      );
      return;
    }
    final landing = _move == _Move.land;
    final t = part(landing ? KMotion.ringLoadingOut : KMotion.ringRetract);
    if (t >= 1) return snap();
    final q = eased(t);
    value = (
      start: landing ? lerpDouble(_fromStart, 1, q)! : 0,
      sweep: lerpDouble(_fromSweep, _progress, q)!,
      dashed: false,
    );
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}

/// A 2 dp ring: the track and the [RingArc] over it.
class RingArcPainter extends CustomPainter {
  RingArcPainter(this.arc, {required this.track, required this.done})
    : super(repaint: arc);

  static const double _width = 2;

  /// Dashes of the still loading ring; each is 3 of the mockup's 119 dp long.
  static const int _dashes = 16;
  static const double _dash = 3 / 19;

  final ValueListenable<RingArc> arc;
  final Color track;
  final Color done;

  @override
  void paint(Canvas canvas, Size size) {
    final ring = (Offset.zero & size).deflate(_width / 2);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _width
      ..color = track;
    canvas.drawOval(ring, line);
    line
      ..strokeCap = StrokeCap.round
      ..color = done;
    final (:start, :sweep, :dashed) = arc.value;
    if (dashed) {
      for (var i = 0; i < _dashes; i++) {
        canvas.drawArc(ring, 2 * math.pi * i / _dashes, _dash, false, line);
      }
      return;
    }
    canvas.drawArc(
      ring,
      -math.pi / 2 + 2 * math.pi * start,
      2 * math.pi * sweep,
      false,
      line,
    );
  }

  @override
  bool shouldRepaint(RingArcPainter old) =>
      old.arc != arc || old.track != track || old.done != done;
}
