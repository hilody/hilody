import 'dart:async';

/// Tracks timed-out writes that have not settled. It lives for the whole app
/// run, and each write is released when it settles.
class DetachedWriteTracker {
  final Set<Future<Object?>> _pending = {};

  /// Number of detached write futures still unsettled.
  int get count => _pending.length;

  /// Whether any detached write future is still unsettled.
  bool get hasPending => _pending.isNotEmpty;

  /// Registers [pending] until it settles. Late errors are forwarded to
  /// [onError] (when provided) after releasing the registration so they are
  /// never unhandled.
  void track(
    Future<Object?> pending, {
    void Function(Object error, StackTrace stack)? onError,
  }) {
    if (!_pending.add(pending)) return;
    unawaited(
      pending.then<void>(
        (_) => _pending.remove(pending),
        onError: (Object error, StackTrace stack) {
          _pending.remove(pending);
          onError?.call(error, stack);
        },
      ),
    );
  }
}
