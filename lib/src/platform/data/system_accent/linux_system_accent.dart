import 'dart:async';

import 'package:logging/logging.dart';

import '../../domain/system_accent.dart';
import 'dbus_portal_accent_source.dart';
import 'system_accent_holder.dart';

final _log = Logger('platform.system_accent');

/// Linux: reads and watches `org.freedesktop.appearance` / `accent-color` via
/// the XDG Desktop Portal over pure-Dart D-Bus (no GTK fallback).
///
/// Runs `ReadOne` with a bounded timeout before subscribing to `SettingChanged`
/// so a missing or slow session bus cannot trigger unawaited `_addMatch`
/// errors or dispose deadlocks in `dbus 0.8.0`. Transient errors keep the
/// current state ([SystemAccentPending] initially) so a later [refresh] can
/// recover without clearing cached seeds.
class LinuxSystemAccent extends SystemAccentHolder {
  LinuxSystemAccent({
    PortalAccentSource? source,
    this.readTimeout = defaultReadTimeout,
    this.disposeTimeout = defaultDisposeTimeout,
  }) : _source = source ?? DBusPortalAccentSource(readTimeout: readTimeout),
       super(const SystemAccentPending()) {
    unawaited(refresh());
  }

  static const Duration defaultReadTimeout = Duration(seconds: 3);
  static const Duration defaultDisposeTimeout = Duration(milliseconds: 500);

  final PortalAccentSource _source;
  final Duration readTimeout;
  final Duration disposeTimeout;

  StreamSubscription<PortalAccentValue>? _sub;
  Timer? _activeReadTimer;
  Completer<PortalAccentReadResult?>? _activeReadCompleter;
  int _probeSeq = 0;
  int _signalVersion = 0;

  @override
  Future<void> refresh() async {
    if (isDisposed) return;
    final seq = ++_probeSeq;
    final startSignalVersion = _signalVersion;
    try {
      final result = await _readWithTimeout();
      if (isDisposed || seq != _probeSeq || result == null) return;
      switch (result) {
        case PortalAccentColor(:final argb):
          if (_signalVersion == startSignalVersion) {
            update(SystemAccentAvailable(argb));
          }
          _ensureListening();
        case PortalAccentUnset():
          if (_signalVersion == startSignalVersion) {
            update(
              const SystemAccentUnavailable(
                SystemAccentUnavailableReason.unsupported,
              ),
            );
          }
          _ensureListening();
        case PortalAccentNotFound():
          if (_signalVersion == startSignalVersion) {
            update(
              const SystemAccentUnavailable(
                SystemAccentUnavailableReason.unsupported,
              ),
            );
          }
        case PortalAccentTransientError(:final detail):
          _log.fine('portal accent read deferred: $detail');
      }
    } on TimeoutException {
      _log.fine('portal accent read timed out after $readTimeout');
    } on Object catch (e) {
      _log.fine('portal accent read failed transiently: ${e.runtimeType}');
    }
  }

  Future<PortalAccentReadResult?> _readWithTimeout() {
    _cancelActiveRead();
    final completer = Completer<PortalAccentReadResult?>();
    final timer = Timer(readTimeout, () {
      if (_activeReadCompleter == completer) {
        _activeReadTimer = null;
        _activeReadCompleter = null;
      }
      if (!completer.isCompleted) {
        completer.completeError(
          TimeoutException('portal accent read timed out', readTimeout),
        );
      }
    });
    _activeReadTimer = timer;
    _activeReadCompleter = completer;

    _source.read().then(
      (value) {
        timer.cancel();
        if (_activeReadTimer == timer) {
          _activeReadTimer = null;
          _activeReadCompleter = null;
        }
        if (!completer.isCompleted) completer.complete(value);
      },
      onError: (Object error, StackTrace stackTrace) {
        timer.cancel();
        if (_activeReadTimer == timer) {
          _activeReadTimer = null;
          _activeReadCompleter = null;
        }
        if (!completer.isCompleted) {
          completer.completeError(error, stackTrace);
        }
      },
    );
    return completer.future;
  }

  void _cancelActiveRead() {
    _activeReadTimer?.cancel();
    _activeReadTimer = null;
    final pending = _activeReadCompleter;
    _activeReadCompleter = null;
    if (pending != null && !pending.isCompleted) {
      pending.complete(null);
    }
  }

  void _ensureListening() {
    if (_sub != null || isDisposed) return;
    _sub = _source.changes.listen(
      _onSignal,
      onError: _onSignalError,
      onDone: () => _sub = null,
    );
  }

  void _onSignal(PortalAccentValue value) {
    if (isDisposed) return;
    _signalVersion++;
    switch (value) {
      case PortalAccentColor(:final argb):
        update(SystemAccentAvailable(argb));
      case PortalAccentUnset():
        update(
          const SystemAccentUnavailable(
            SystemAccentUnavailableReason.unsupported,
          ),
        );
    }
  }

  void _onSignalError(Object error) {
    _log.fine('portal accent signal error: ${error.runtimeType}');
  }

  @override
  Future<void> stopWatching() async {
    _cancelActiveRead();
    final sub = _sub;
    _sub = null;
    if (sub != null) {
      try {
        await sub.cancel().timeout(disposeTimeout);
      } on Object catch (e) {
        _log.fine('portal accent signal cancel failed: ${e.runtimeType}');
      }
    }
    try {
      await _source.close().timeout(disposeTimeout);
    } on Object catch (e) {
      _log.fine('portal accent source close failed: ${e.runtimeType}');
    }
  }
}
