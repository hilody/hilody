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
import '../domain/position_report.dart';

/// A stretch of the track the clock has to run over.
typedef LyricRange = ({Duration from, Duration to});

/// The position of the queue entry [entryId], run on between the player's
/// reports so words can be swept between them.
///
/// While playing it never goes back for a difference within 300 ms, and after a
/// jump, a press of play or a wait for sound it stands still until the next
/// report shows the song moving. Its timer runs only while [watch]'s range is
/// being played and the app is shown; a place whose tickers are off watches
/// nothing. A seek sent beside it holds it at its target (see [hold]).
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

  /// Share of a smaller difference one report corrects.
  static const _correction = 0.2;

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
  bool get running => _timer != null;

  /// [value] run on since the last tick, for what draws on every frame; just
  /// [value] while the clock stands, stopped or waiting for the song.
  Duration get now {
    if (!running) return value;
    final since = _watch.elapsed - _last;
    var ahead = _ahead + since * _speed;
    if (ahead > longestAhead) ahead = longestAhead;
    final next = _base + ahead;
    if (next <= value) return value;
    final most = value + _longestStep;
    return next < most ? next : most;
  }

  Duration? _reported;

  /// The last report, also one that was not applied.
  Duration? _latest;

  /// Calls of [hold]; [_holding] while the last one waits for its seek.
  int _holds = 0;
  bool _holding = false;
  bool _disposed = false;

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

  /// Stands at [at], the target of a seek being sent, until the returned
  /// function tells how it ended. Reports are only remembered meanwhile: one
  /// made before the seek must not move the clock. After a seek that moved the
  /// song it stands until the song is seen moving; otherwise it takes the last
  /// report. The end of a seek with a newer one after it does nothing.
  void Function({required bool moved}) hold(Duration at) {
    final mine = ++_holds;
    _holding = true;
    _set(at);
    _stop();
    return ({required moved}) {
      if (_disposed || mine != _holds) return;
      _holding = false;
      final latest = _latest;
      if (moved) {
        _reported = at;
        _held = true;
      } else if (latest != null) {
        _reported = latest;
        _held = false;
        _set(latest);
      }
      _run();
    };
  }

  void _set(Duration at) {
    _base = at;
    _ahead = Duration.zero;
    _last = _watch.elapsed;
    value = at;
  }

  /// [_set] while playing: a report only a little behind what is shown keeps
  /// that, and the clock stands until the song catches up.
  void _follow(Duration at) {
    final shown = value;
    _set(at);
    if (at < shown && shown - at <= positionJump) value = shown;
  }

  void _onReport(PlaybackPosition? report) {
    if (report == null || report.entryId != entryId) return;
    final at = report.position;
    _latest = at;
    if (_holding) return;
    final before = _reported;
    // The same position published again keeps the clock running on.
    if (at == before) return;
    _reported = at;
    if (before == null || !_playing || _loading) {
      _set(at);
    } else if (!_held && running && (at - value).abs() <= positionJump) {
      // Shown by the next tick, which also adds the time since the last one.
      _base = value + (at - value) * _correction;
      _ahead = Duration.zero;
    } else {
      _held = reportStands(
        held: _held,
        running: running,
        before: before,
        at: at,
        shown: value,
      );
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
        !_holding &&
        value < range.to &&
        value + longestAhead >= range.from;
  }

  void _run() {
    if (!_shouldRun) {
      _stop();
    } else if (!running) {
      // A range watched after the song ran on (the next line, taken at its
      // time) starts where the song is; the next tick shows it.
      final now = _watch.elapsed;
      _advance(now - _last);
      _last = now;
      _timer = Timer.periodic(_tick, _onTick);
    }
  }

  void _advance(Duration step) {
    _ahead += step * _speed;
    if (_ahead > longestAhead) _ahead = longestAhead;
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
    _advance(step);
    final next = _base + _ahead;
    if (next > value) value = next;
    if (!_shouldRun) _stop();
  }

  @override
  void dispose() {
    _disposed = true;
    _stop();
    _lifecycle.dispose();
    super.dispose();
  }
}
