part of 'media_kit_engine.dart';

/// Longest a finished file is waited for before [EngineEnded].
const _tailLimit = Duration(seconds: 1);

/// What is needed to know when a finished file has also been heard. At the end
/// mpv's `time-pos` jumps to the last sample queued and stays there, so the
/// part still to be heard is the step from the last position before that.
class _Tail {
  late final _clock = clock.stopwatch()..start();
  final _heard = <(Duration, Duration)>[];
  Timer? timer;

  /// Bumped by [reset]: a report already queued is void.
  int gen = 0;

  void heard(Duration position) {
    if (_heard.isNotEmpty && _heard.last.$1 == position) return;
    _heard.add((position, _clock.elapsed));
    if (_heard.length > 2) _heard.removeAt(0);
  }

  void reset() {
    gen++;
    timer?.cancel();
    _heard.clear();
  }

  /// How long until [end] is heard at [speed].
  Duration left(Duration end, double speed) {
    for (final (position, at) in _heard.reversed) {
      if (position >= end - const Duration(milliseconds: 50)) continue;
      final left = (end - position) * (1 / speed) - (_clock.elapsed - at);
      return left > _tailLimit ? _tailLimit : left;
    }
    return _tailLimit;
  }
}

extension _ReportEnd on MediaKitEngine {
  /// Sends [e] once its tail is out. The controller pauses or loads on it, and
  /// either one flushes what the device has not played yet. A load, seek, stop
  /// or a next handed over meanwhile wins: nothing is sent.
  Future<void> _reportEnd(EngineEnded e) async {
    final gen = _tail.gen;
    Future<void> send() async {
      if (gen != _tail.gen ||
          _tracker.currentToken != e.token ||
          _tracker.nextToken != null) {
        return;
      }
      if (!_events.isClosed) _events.add(e);
    }

    final end = await tryDouble('time-pos');
    final left = end == null
        ? Duration.zero
        : _tail.left(
            Duration(microseconds: (end * 1e6).round()),
            await tryDouble('speed') ?? 1,
          );
    if (left <= Duration.zero) return send();
    _tail.timer?.cancel();
    _tail.timer = Timer(left, () => unawaited(_run(send)));
  }
}
