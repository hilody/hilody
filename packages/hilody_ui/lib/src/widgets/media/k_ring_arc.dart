import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../tokens/k_motion.dart';

/// What a progress ring draws: an arc in turns from the top, or with [dashed]
/// a still dashed ring (loading with reduced motion).
typedef KRingArc = ({double start, double sweep, bool dashed});

enum _Move { none, spin, land, retract }

/// The motion of a progress ring between progress and loading. Its ticker runs
/// only while the arc loads or moves; plain progress asks for no frame.
/// Shared by the progress rings and the loading ring of `KPlayButton`.
class KRingArcMotion extends ValueNotifier<KRingArc> {
  KRingArcMotion(TickerProvider vsync)
    : super((start: 0, sweep: 0, dashed: false)) {
    _ticker = vsync.createTicker(_tick);
  }

  /// Share of the ring the loading arc covers.
  static const double loadingSweep = 0.28;

  late final Ticker _ticker;

  /// Reduced motion: no frames, and loading is the dashed ring.
  bool still = false;

  /// Called when a move ends on a frame of its own.
  VoidCallback? onRest;

  /// How much of the loading look shows (0 to 1): in as loading starts, out
  /// as the arc lands. A button without a progress of its own fades its ring
  /// and shrinks its disc by this.
  double get soft => _soft;
  double _soft = 0;
  double _fromSoft = 0;

  /// The loading look is on screen (spinning, landing or still).
  bool get loading =>
      _move == _Move.spin || _move == _Move.land || value.dashed;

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

  /// Loading: the arc turns into a segment going round. With [settled] the
  /// whole loading look is there at once: a button built during a load (one
  /// that flies between two players) takes over from another that shows it.
  void load({bool settled = false}) {
    if (still) {
      _end();
      _soft = 1;
      value = (start: 0, sweep: _progress, dashed: true);
    } else if (_move != _Move.spin) {
      if (settled) {
        _soft = 1;
        value = (start: 0, sweep: loadingSweep, dashed: false);
      }
      _fromSweep = value.dashed ? _progress : value.sweep;
      _fromSoft = _soft;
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
      _fromSoft = _soft;
      _run(_Move.land);
    }
  }

  /// The plain progress at once (pause, error).
  void snap() {
    _end();
    _soft = 0;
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
      _soft = lerpDouble(_fromSoft, 1, eased(part(KMotion.ringLoadingSoft)))!;
      value = (
        start: part(KMotion.ringLoadingTurn) % 1,
        sweep: lerpDouble(_fromSweep, loadingSweep, grow)!,
        dashed: false,
      );
      return;
    }
    final landing = _move == _Move.land;
    final t = part(landing ? KMotion.ringLoadingOut : KMotion.ringRetract);
    if (t >= 1) {
      snap();
      onRest?.call();
      return;
    }
    final q = eased(t);
    if (landing) _soft = lerpDouble(_fromSoft, 0, q)!;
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

/// A ring, the track and the [KRingArc] over it, as thick as its size asks
/// (2 dp at least).
class KRingArcPainter extends CustomPainter {
  KRingArcPainter(this.arc, {required this.done}) : super(repaint: arc);

  /// How much of [done] the rest of the ring shows: enough to see the whole
  /// circle on a block tinted by a cover, which `outlineVariant` sinks into.
  static const double trackAlpha = 0.35;

  /// Thickness by diameter, and the least one.
  static const double _widthShare = 1.8 / 40;
  static const double _minWidth = 2;

  /// Dashes of the still loading ring; each with the gap after it is a sixteenth of the ring.
  static const int _dashes = 16;
  static const double _dash = 3 / 19;

  final ValueListenable<KRingArc> arc;
  final Color done;

  Color get track => done.withValues(alpha: done.a * trackAlpha);

  @override
  void paint(Canvas canvas, Size size) {
    final width = math.max(_minWidth, size.shortestSide * _widthShare);
    final ring = (Offset.zero & size).deflate(width / 2);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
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
  bool shouldRepaint(KRingArcPainter old) => old.arc != arc || old.done != done;
}
