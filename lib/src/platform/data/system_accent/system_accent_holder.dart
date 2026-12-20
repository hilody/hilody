import 'dart:async';

import '../../domain/system_accent.dart';

/// Shared state holder for [SystemAccentSource] implementations: tracks
/// [current], drops equal updates, ignores writes after [dispose], and closes
/// [changes] once disposed.
abstract class SystemAccentHolder implements SystemAccentSource {
  SystemAccentHolder([SystemAccentState initial = const SystemAccentPending()])
    : _current = initial;

  SystemAccentState _current;
  final _controller = StreamController<SystemAccentState>.broadcast();
  bool _disposed = false;

  /// Whether [dispose] has been called.
  bool get isDisposed => _disposed;

  @override
  SystemAccentState get current => _current;

  @override
  Stream<SystemAccentState> get changes => _controller.stream;

  /// Records [next]; listeners hear it only when it differs from [current] and
  /// this holder has not been disposed.
  void update(SystemAccentState next) {
    if (_disposed || next == _current) return;
    _current = next;
    _controller.add(next);
  }

  /// Releases underlying subscriptions or clients. Called once by [dispose].
  Future<void> stopWatching();

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    try {
      await stopWatching();
    } finally {
      // Do not await `_controller.close()` indefinitely when a downstream
      // broadcast listener is paused; closing still delivers done once resumed.
      unawaited(_controller.close());
    }
  }
}
