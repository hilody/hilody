import 'dart:async';

import 'package:flutter/services.dart';
import 'package:logging/logging.dart';

import '../../domain/system_accent.dart';
import 'system_accent_holder.dart';

final _log = Logger('platform.system_accent');

/// Parses a native Android payload `{"argb": int?, "reason": String?}`, or
/// returns `null` when the message is malformed.
SystemAccentState? parseAndroidSystemAccent(Object? message) {
  if (message is! Map) return null;
  final argb = message['argb'];
  final reason = message['reason'];
  if (argb != null) {
    if (argb is! int || reason != null) return null;
    return SystemAccentAvailable(normalizeOpaqueArgb(argb));
  }
  return switch (reason) {
    'needsAndroid12' => const SystemAccentUnavailable(
      SystemAccentUnavailableReason.needsAndroid12,
    ),
    'unsupported' => const SystemAccentUnavailable(
      SystemAccentUnavailableReason.unsupported,
    ),
    _ => null,
  };
}

/// Android: probes `hilody/system_accent` (`getSystemAccent`) first and only
/// subscribes to `hilody/system_accent/events` after a successful probe.
///
/// Probing over `MethodChannel` first prevents `EventChannel.receiveBroadcastStream`
/// from forwarding a `MissingPluginException` directly to `FlutterError.reportError`
/// when a headless engine starts before an Activity registers the channel.
/// Transient failures keep the current state (staying [SystemAccentPending]
/// until a later [refresh] succeeds).
class AndroidSystemAccent extends SystemAccentHolder {
  AndroidSystemAccent({MethodChannel? method, EventChannel? events})
    : _method = method ?? const MethodChannel('hilody/system_accent'),
      _events = events ?? const EventChannel('hilody/system_accent/events'),
      super(const SystemAccentPending()) {
    unawaited(refresh());
  }

  final MethodChannel _method;
  final EventChannel _events;
  StreamSubscription<Object?>? _sub;
  int _probeSeq = 0;
  int _eventVersion = 0;

  @override
  Future<void> refresh() async {
    if (isDisposed) return;
    final seq = ++_probeSeq;
    final startEventVersion = _eventVersion;
    try {
      final reply = await _method.invokeMethod<Object?>('getSystemAccent');
      if (isDisposed || seq != _probeSeq) return;
      final parsed = parseAndroidSystemAccent(reply);
      if (parsed == null) {
        _log.warning('getSystemAccent returned malformed payload');
        return;
      }
      if (_eventVersion == startEventVersion) {
        update(parsed);
      }
      _ensureListening();
    } on MissingPluginException {
      _log.fine('getSystemAccent unavailable: no native handler yet');
    } on PlatformException catch (e) {
      _log.fine('getSystemAccent failed transiently: ${e.code}');
    }
  }

  void _ensureListening() {
    if (_sub != null || isDisposed) return;
    _sub = _events.receiveBroadcastStream().listen(
      _onEvent,
      onError: _onEventError,
    );
  }

  void _onEvent(Object? message) {
    if (isDisposed) return;
    final parsed = parseAndroidSystemAccent(message);
    if (parsed == null) {
      _log.warning('dropped malformed system accent event');
      return;
    }
    _eventVersion++;
    update(parsed);
  }

  void _onEventError(Object error) {
    final detail = error is PlatformException
        ? error.code
        : error.runtimeType.toString();
    _log.fine('system accent event error: $detail');
  }

  @override
  Future<void> stopWatching() async {
    final sub = _sub;
    _sub = null;
    if (sub == null) return;
    try {
      await sub.cancel();
    } on Object catch (e) {
      _log.fine('system accent event cancel failed: ${e.runtimeType}');
    }
  }
}
