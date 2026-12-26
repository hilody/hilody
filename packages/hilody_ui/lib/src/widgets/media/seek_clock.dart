import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

import 'k_seek_frozen_time.dart';

/// How long a seek bar animation takes to fade in or out when playback
/// starts or stops.
const Duration seekEnergyFade = Duration(milliseconds: 300);

/// Longest step of one frame, in seconds.
const double seekMaxFrameTime = 0.05;

/// The clock of the moving looks (squiggle drift, flat effects).
///
/// [energy] eases to 1 while playing and to 0 on pause over
/// [seekEnergyFade]; [time] (seconds) advances while the energy is above 0.
/// Its ticker runs only while one of them still changes, so a paused bar that
/// has settled schedules no frames. The ticker comes from the owner's
/// [TickerProvider], so `TickerMode` mutes it. Painters listen to the clock
/// (no widget rebuild per frame).
///
/// With a `rest` (slow motion) the ticker stops after each frame and a timer
/// starts it again, so frames are asked for only that often. Fades still run
/// every frame.
class SeekClock extends ChangeNotifier {
  SeekClock(TickerProvider vsync) : _frozen = false {
    _ticker = vsync.createTicker(_onTick);
  }

  /// A clock frozen at [time] seconds with full [energy] and no ticker.
  SeekClock.frozen(double time, {this.energy = 1})
    : _frozen = true,
      _ticker = null,
      time = validateSeekFrozenTime(time);

  final bool _frozen;
  late final Ticker? _ticker;
  Duration _last = Duration.zero;
  double _target = 0;
  bool _usesTime = false;
  bool _configured = false;
  Duration _rest = Duration.zero;
  Timer? _timer;

  /// Frame time of the last tick before a rest; the restarted ticker counts
  /// from zero, so the step comes from this.
  Duration? _restedSince;

  /// 0..1.
  double energy = 0;

  /// Seconds of animation, only moving while [energy] is above 0.
  double time = 0;

  /// Whether this clock is frozen at a fixed timestamp (no ticker).
  bool get isFrozen => _frozen;

  /// Whether the clock is scheduled or resting between two frames (not
  /// necessarily delivering: a ticker muted by `TickerMode` stays active
  /// without frames).
  bool get running => (_ticker?.isActive ?? false) || resting;

  /// Whether a timer is waiting to ask for the next frame.
  @visibleForTesting
  bool get resting => _timer != null;

  /// Sets the goal. [target] is the energy to reach; [usesTime] says that
  /// [time] matters while energy is above 0 (drift, shine, sparks). [instant]
  /// jumps to the target (first configuration, or no fade wanted). [rest] is
  /// the pause between two frames of a settled, slow motion.
  void configure({
    required double target,
    required bool usesTime,
    bool instant = false,
    Duration rest = Duration.zero,
  }) {
    if (_frozen) return;
    _target = target;
    _usesTime = usesTime;
    _rest = rest;
    if (instant || !_configured) {
      final changed = energy != target;
      energy = target;
      if (changed) notifyListeners();
    }
    _configured = true;
    _sync();
  }

  bool get _slow =>
      _rest > Duration.zero && _usesTime && energy > 0 && energy == _target;

  void _sync() {
    final ticker = _ticker;
    if (ticker == null) return;
    final needed = energy != _target || (_usesTime && energy > 0);
    if (!needed) {
      _timer?.cancel();
      _timer = null;
      _restedSince = null;
      if (ticker.isActive) ticker.stop();
      return;
    }
    if (resting) {
      if (_slow) return;
      _timer!.cancel();
      _timer = null;
    }
    if (!ticker.isActive) _start();
  }

  void _start() {
    _last = Duration.zero;
    _ticker!.start();
  }

  void _onTick(Duration elapsed) {
    // A frame never moves more than this: a muted ticker keeps its start, so
    // the first frame after unmuting would bring the whole muted span. After a
    // rest the step holds the rest too, or the motion would run slow.
    final now = SchedulerBinding.instance.currentFrameTimeStamp;
    final since = _restedSince;
    _restedSince = null;
    final dt = math.min(
      seekMaxFrameTime + (since == null ? 0 : _rest.inMicroseconds / 1e6),
      (since == null ? elapsed - _last : now - since).inMicroseconds / 1e6,
    );
    _last = elapsed;
    if (energy != _target) {
      final step =
          math.min(seekMaxFrameTime, dt) /
          (seekEnergyFade.inMicroseconds / 1e6);
      energy = _target > energy
          ? (energy + step).clamp(0.0, _target)
          : (energy - step).clamp(_target, 1.0);
    }
    if (_usesTime && energy > 0) time += dt;
    notifyListeners();
    _sync();
    if (_slow) {
      _ticker!.stop();
      _restedSince = now;
      _timer = Timer(_rest, () {
        _timer = null;
        // Muted or with frames off, the ticker waits here without a timer.
        _start();
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _ticker?.dispose();
    super.dispose();
  }
}
