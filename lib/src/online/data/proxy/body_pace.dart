import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'playthroughs.dart';

/// The pacing of one response body: it sends only while the client reads
/// (never while paused) and keeps the times the silence deadline counts
/// from.
mixin BodyPace {
  Playthroughs get hub;

  /// Whether the body is over (stopped by any path).
  bool get stopped;

  /// Adds one piece to the response and moves the body's position.
  void emit(Uint8List piece);

  bool _paused = false;
  Completer<void>? _waiter;

  /// When the body was created.
  late final DateTime bodyStart;

  /// When the last piece was sent; null before the first one.
  DateTime? lastByteAt;

  /// When the client last resumed after a pause; null if it never paused.
  DateTime? resumedAt;

  /// Starts the clock of the body; the constructor calls it once.
  void startPace() => bodyStart = hub.clock.now();

  /// Whether the client has the response paused.
  bool get isPaused => _paused;

  /// The client paused the response.
  void paused() => _paused = true;

  /// The client resumed the response.
  void resumed() {
    _paused = false;
    resumedAt = hub.clock.now();
    wake();
  }

  /// Wakes a [waitResumed] (resume, or the body stopped).
  void wake() {
    final w = _waiter;
    _waiter = null;
    w?.complete();
  }

  Future<void> waitResumed() async {
    while (_paused && !stopped) {
      await (_waiter = Completer<void>()).future;
    }
  }

  /// Sends [bytes], a piece at a time, as fast as the client reads.
  Future<void> send(Uint8List bytes) async {
    final read = hub.limits.readBytes;
    for (var at = 0; at < bytes.length; at += read) {
      await waitResumed();
      if (stopped) return;
      emit(Uint8List.sublistView(bytes, at, math.min(at + read, bytes.length)));
      lastByteAt = hub.clock.now();
      // Lets the client's pause arrive before the next piece.
      await Future<void>.delayed(Duration.zero);
    }
  }
}
