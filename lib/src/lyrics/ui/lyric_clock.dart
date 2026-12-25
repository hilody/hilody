import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../playback/domain/playback_loading.dart';
import '../../playback/domain/playback_views.dart';
import '../../playback/state/playback_position_provider.dart';
import '../../playback/state/playback_providers.dart';

/// A stretch of the track the clock has to run over.
typedef LyricRange = ({Duration from, Duration to});

/// The position of the queue entry [entryId], run on between the player's
/// reports so words can be swept between them.
///
/// While playing it never goes back for a difference within 300 ms, and after a jump, a press of
/// play or a wait for sound it stands still until the next report shows the
/// song moving. Its timer runs only while [watch]'s range is being played and the
/// app is shown; a place whose tickers are off watches nothing.
class LyricClock extends ValueNotifier<Duration> {
  LyricClock(WidgetRef ref, {required this.entryId}) : super(Duration.zero) {
    // A hidden or paused app draws no frames; a timer would run on.
    _lifecycle = AppLifecycleListener(onStateChange: (_) => _run());
    ref.listenManual(isPlayingProvider, (before, playing) {
      _playing = playing;
      if (before == false && playing) _held = true;
      _run();
    }, fireImmediately: true);
    ref.listenManual(
      playbackLoadingProvider.select(
        (l) => (l.value?.kind ?? LoadingKind.none) != LoadingKind.none,
      ),
      (before, loading) {
        _loading = loading;
        if (before == true && !loading) _held = true;
        _run();
      },
      fireImmediately: true,
    );
    ref.listenManual(
      activeSpeedProvider,
      (_, speed) => _speed = speed,
      fireImmediately: true,
    );
    ref.listenManual(playbackPositionProvider, (_, next) {
      _onReport(next.value);
    }, fireImmediately: true);
  }

  /// A report further off than this is taken as it is.
  static const _jump = Duration(milliseconds: 300);

  /// Share of a smaller difference one report corrects.
  static const _correction = 0.2;

  /// How far the clock runs on without a new report.
  static const _longestAhead = Duration(seconds: 1);

  /// Longest step of one tick: a late one does not leap.
  static const _longestStep = Duration(milliseconds: 100);

  /// About 30 a second: each move may cost a frame of the whole screen.
  static const _tick = Duration(milliseconds: 33);

  final int? entryId;
  late final AppLifecycleListener _lifecycle;

  /// Real time, faked with the timers in widget tests.
  final Stopwatch _watch = clock.stopwatch()..start();
  Timer? _timer;

  /// Whether the clock is running.
  @visibleForTesting
  bool get running => _timer != null;

  Duration? _reported;

  /// The estimate at the last report, and the track time run since.
  Duration _base = Duration.zero;
  Duration _ahead = Duration.zero;
  Duration _last = Duration.zero;
  LyricRange? _range;
  double _speed = 1;
  bool _playing = false;
  bool _loading = false;
  bool _held = false;

  /// Sets the stretch to run over; null stops the clock.
  void watch(LyricRange? range) {
    _range = range;
    _run();
  }

  /// Starts the time run since [at] over.
  void _rebase(Duration at) {
    _base = at;
    _ahead = Duration.zero;
    _last = _watch.elapsed;
  }

  void _set(Duration at) {
    _rebase(at);
    value = at;
  }

  /// [_set] while playing: a report only a little behind what is shown keeps
  /// that, and the clock stands until the song catches up.
  void _follow(Duration at) {
    final shown = value;
    _set(at);
    if (at < shown && shown - at <= _jump) value = shown;
  }

  void _onReport(PlaybackPosition? report) {
    if (report == null || report.entryId != entryId) return;
    final at = report.position;
    final before = _reported;
    // The same position published again keeps the clock running on.
    if (at == before) return;
    _reported = at;
    if (before == null || !_playing || _loading) {
      _set(at);
    } else if (_held) {
      // Only a small step forward shows the song moving again.
      _held = at < before || at - before > _longestAhead;
      _follow(at);
    } else if (running && (at - value).abs() <= _jump) {
      _rebase(value + (at - value) * _correction);
      if (_base > value) value = _base;
    } else {
      _held = running
          ? true
          : (at < before && value - at > _jump) || at - before > _longestAhead;
      _follow(at);
    }
    _run();
  }

  bool get _shouldRun {
    final range = _range;
    return range != null &&
        SchedulerBinding.instance.framesEnabled &&
        _playing &&
        !_loading &&
        !_held &&
        value < range.to &&
        value + _longestAhead >= range.from;
  }

  void _run() {
    if (!_shouldRun) {
      _stop();
    } else if (!running) {
      _last = _watch.elapsed;
      _timer = Timer.periodic(_tick, _onTick);
    }
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
  }

  void _onTick(Timer _) {
    final now = _watch.elapsed;
    var step = now - _last;
    if (step > _longestStep) step = _longestStep;
    _last = now;
    _ahead += step * _speed;
    if (_ahead > _longestAhead) _ahead = _longestAhead;
    final next = _base + _ahead;
    if (next > value) value = next;
    if (!_shouldRun) _stop();
  }

  @override
  void dispose() {
    _stop();
    _lifecycle.dispose();
    super.dispose();
  }
}
