import 'package:hilody_source_api/hilody_source_api.dart';

/// Thrown inside a request that was stopped from outside.
class StoppedCall implements Exception {
  const StoppedCall(this.kind);
  final SourceNetErrorKind kind;
}

/// The stop switch of one request: whoever owns the request registers what
/// aborts the step in flight, and a timer or a cancel flips the switch.
class SourceCall {
  SourceNetErrorKind? _reason;
  void Function()? _onStop;

  /// Why the call was stopped; null while it runs.
  SourceNetErrorKind? get reason => _reason;

  /// Sets what [stop] runs for the step in flight; null when no step runs.
  /// Runs it at once when the call is already stopped.
  void onStop(void Function()? abort) {
    _onStop = abort;
    if (abort != null && _reason != null) abort();
  }

  /// Stops the call; the first reason wins.
  void stop(SourceNetErrorKind kind) {
    if (_reason != null) return;
    _reason = kind;
    _onStop?.call();
  }

  /// Throws when the call was stopped.
  void check() {
    final kind = _reason;
    if (kind != null) throw StoppedCall(kind);
  }
}
