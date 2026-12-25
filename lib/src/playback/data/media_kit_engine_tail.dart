part of 'media_kit_engine.dart';

/// Longest a finished file is waited for before [EngineEnded]: about 0.6 s of
/// buffers, more with Bluetooth. mpv trusts no longer output delay either.
const _tailLimit = Duration(seconds: 2);

/// What is needed to know when a finished file has also been heard. At the end
/// mpv's `time-pos` jumps to the last sample queued and stays there, so the
/// part still to be heard is the step from the last position before that.
class _Tail {
  late final _clock = clock.stopwatch()..start();
  final _heard = <(Duration, Duration)>[];
  Timer? timer;

  /// The end report being held back; null once sent or dropped.
  EngineEnded? pending;

  /// The entry whose output was flushed at its end: that end is not news.
  EngineToken? flushed;

  void heard(Duration position) {
    if (_heard.isNotEmpty && _heard.last.$1 == position) return;
    _heard.add((position, _clock.elapsed));
    if (_heard.length > 2) _heard.removeAt(0);
  }

  void reset() {
    pending = null;
    flushed = null;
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
    final end = await tryDouble('time-pos');
    final left = end == null
        ? Duration.zero
        : _tail.left(
            Duration(microseconds: (end * 1e6).round()),
            await tryDouble('speed') ?? 1,
          );
    if (!identical(_tail.pending, e)) return;
    if (left <= Duration.zero) return _sendEnd(e);
    _tail.timer?.cancel();
    _tail.timer = Timer(
      left,
      () => unawaited(
        _run(() async {
          // mpv may have left the end since (an `eof-reached` read just before
          // a seek took effect).
          if (await tryGet('eof-reached') == 'yes') {
            _sendEnd(e);
          } else if (identical(_tail.pending, e)) {
            _dropTail();
          }
        }),
      ),
    );
  }

  void _sendEnd(EngineEnded e) {
    if (!identical(_tail.pending, e)) return;
    _tail.pending = null;
    _tail.timer?.cancel();
    // No current at all is the end of a file mpv went idle on, not a new one.
    final current = _tracker.currentToken;
    if ((current == null || current == e.token) && _tracker.nextToken == null) {
      if (!_events.isClosed) _events.add(e);
    }
    _publishSounding();
  }

  /// Stops the output of a finished file for good, once it was paused. mpv no
  /// longer counts a pull output as playing when its queue ran dry, so its
  /// pause does not reach the device (mpv 0.35, Android): AudioTrack would
  /// stream silence until the next load. A seek resets the output whatever its
  /// state; the pause keeps it from starting again.
  Future<void> _stopEndedOutput() async {
    // The end may not have been seen yet, and must be before it is flushed.
    await _poll();
    final token = _tracker.currentToken;
    if (token == null ||
        _tracker.nextToken != null ||
        await tryGet('eof-reached') != 'yes') {
      return;
    }
    // The pause cuts what is left of the tail: nothing more to wait for.
    if (_tail.pending case final e?) _sendEnd(e);
    _tail.flushed = token;
    await command(['seek', '100', 'absolute-percent+exact']);
  }

  void _dropTail() {
    final waiting = _tail.pending != null;
    _tail.reset();
    if (waiting) _publishSounding();
  }
}
