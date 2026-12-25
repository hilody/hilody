import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../playback/domain/playback_loading.dart';
import '../../playback/domain/playback_views.dart';
import '../../playback/state/playback_position_provider.dart';
import '../../playback/state/playback_providers.dart';

/// A stretch of the track the clock has to run over.
typedef LyricRange = ({Duration from, Duration to});

/// The position of the queue entry [entryId], run on between the player's
/// reports so words can be swept every frame.
///
/// While playing it never goes back for a difference within 300 ms, and after a jump, a press of
/// play or a wait for sound it stands still until the next report shows the
/// song moving. Its ticker runs only while [watch]'s range is being played.
class LyricClock extends ValueNotifier<Duration> {
  LyricClock(WidgetRef ref, TickerProvider vsync, {required this.entryId})
    : super(Duration.zero) {
    _ticker = vsync.createTicker(_onTick);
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

  /// Longest step of one frame: an unmuted ticker brings the whole muted span.
  static const _longestFrame = Duration(milliseconds: 100);

  final int? entryId;
  late final Ticker _ticker;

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

  void _set(Duration at) {
    _base = at;
    _ahead = Duration.zero;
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
    } else if (_ticker.isActive && (at - value).abs() <= _jump) {
      _base = value + (at - value) * _correction;
      _ahead = Duration.zero;
      if (_base > value) value = _base;
    } else {
      _held = _ticker.isActive
          ? true
          : (at < before && value - at > _jump) || at - before > _longestAhead;
      _follow(at);
    }
    _run();
  }

  bool get _shouldRun {
    final range = _range;
    return range != null &&
        _playing &&
        !_loading &&
        !_held &&
        value < range.to &&
        value + _longestAhead >= range.from;
  }

  void _run() {
    if (!_shouldRun) {
      _ticker.stop();
    } else if (!_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  void _onTick(Duration elapsed) {
    var step = elapsed - _last;
    if (step > _longestFrame) step = _longestFrame;
    _last = elapsed;
    _ahead += step * _speed;
    if (_ahead > _longestAhead) _ahead = _longestAhead;
    final next = _base + _ahead;
    if (next > value) value = next;
    if (!_shouldRun) _ticker.stop();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}
