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
    Duration readTimeout = defaultReadTimeout,
    this.disposeTimeout = defaultDisposeTimeout,
  }) : _source =
           source ??
           DBusPortalAccentSource(
             readTimeout: readTimeout,
             closeTimeout: disposeTimeout,
           ),
       super(const SystemAccentPending()) {
    unawaited(refresh());
  }

  static const Duration defaultReadTimeout =
      DBusPortalAccentSource.defaultReadTimeout;
  static const Duration defaultDisposeTimeout =
      DBusPortalAccentSource.defaultCloseTimeout;

  final PortalAccentSource _source;
  final Duration disposeTimeout;

  StreamSubscription<PortalAccentValue>? _sub;
  int _readGeneration = 0;
  int _appliedReadGeneration = 0;
  int _signalVersion = 0;

  @override
  Future<void> refresh() async {
    if (isDisposed) return;
    final generation = ++_readGeneration;
    final startSignalVersion = _signalVersion;
    try {
      final result = await _source.read();
      if (isDisposed) return;
      final isFresh =
          generation >= _appliedReadGeneration &&
          _signalVersion == startSignalVersion;
      switch (result) {
        case PortalAccentColor(:final argb):
          if (isFresh) {
            _appliedReadGeneration = generation;
            update(SystemAccentAvailable(argb));
            _ensureListening();
          }
        case PortalAccentUnset():
          if (isFresh) {
            _appliedReadGeneration = generation;
            update(
              const SystemAccentUnavailable(
                SystemAccentUnavailableReason.unsupported,
              ),
            );
            _ensureListening();
          }
        case PortalAccentNotFound():
          if (isFresh) {
            _appliedReadGeneration = generation;
            update(
              const SystemAccentUnavailable(
                SystemAccentUnavailableReason.unsupported,
              ),
            );
          }
        case PortalAccentTransientError(:final detail):
          _log.fine('portal accent read deferred: $detail');
      }
    } on Exception catch (e, st) {
      _log.fine(
        'portal accent read failed transiently: ${e.runtimeType}',
        e,
        st,
      );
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
    final sub = _sub;
    _sub = null;
    final cleanup = <Future<void>>[];
    if (sub != null) {
      cleanup.add(
        sub.cancel().catchError((Object e, StackTrace st) {
          _log.fine(
            'portal accent signal cancel failed: ${e.runtimeType}',
            e,
            st,
          );
        }),
      );
    }
    cleanup.add(
      _source.close().catchError((Object e, StackTrace st) {
        _log.fine('portal accent source close failed: ${e.runtimeType}', e, st);
      }),
    );
    try {
      await Future.wait(cleanup).timeout(disposeTimeout);
    } on TimeoutException {
      _log.fine('portal accent dispose timed out after $disposeTimeout');
    }
  }
}
