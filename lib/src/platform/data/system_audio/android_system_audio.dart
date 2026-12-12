import 'dart:async';

import 'package:flutter/services.dart';
import 'package:logging/logging.dart';

import '../../domain/system_audio.dart';

final _log = Logger('platform.system_audio');

/// The output kind named by the native side; an unknown name is `other`.
SystemAudioOutputKind systemAudioKindOfName(Object? name) => switch (name) {
  'speaker' => SystemAudioOutputKind.speaker,
  'wired' => SystemAudioOutputKind.wired,
  'bluetooth' => SystemAudioOutputKind.bluetooth,
  'usb' => SystemAudioOutputKind.usb,
  'hdmi' => SystemAudioOutputKind.hdmi,
  _ => SystemAudioOutputKind.other,
};

/// A state from a native message, or null when the message is malformed.
SystemAudioState? systemAudioStateOf(Object? message) {
  if (message is! Map) return null;
  final index = message['index'];
  final min = message['min'];
  final max = message['max'];
  final muted = message['muted'];
  final fixed = message['fixed'];
  final output = message['output'];
  if (index is! int ||
      min is! int ||
      max is! int ||
      muted is! bool ||
      fixed is! bool ||
      output is! Map ||
      max < min) {
    return null;
  }
  final name = output['name'];
  if (name != null && name is! String) return null;
  final trimmed = (name as String?)?.trim();
  return SystemAudioState(
    // A muted stream may read 0 below a higher minimum.
    index: index.clamp(min, max),
    min: min,
    max: max,
    muted: muted,
    fixed: fixed,
    output: SystemAudioOutput(
      kind: systemAudioKindOfName(output['kind']),
      name: (trimmed == null || trimmed.isEmpty) ? null : trimmed,
    ),
  );
}

/// Android: the channels `kanaru/system_audio` (calls) and
/// `kanaru/system_audio/events` (state). The native side
/// (`SystemAudioChannel.kt`) reads and sets the music stream of `AudioManager`
/// and sends the state when it is listened to and on every change; it watches
/// the system only while someone listens to [watch].
class AndroidSystemAudio implements SystemAudio {
  AndroidSystemAudio({MethodChannel? method, EventChannel? events})
    : _method = method ?? const MethodChannel('kanaru/system_audio'),
      _eventChannel =
          events ?? const EventChannel('kanaru/system_audio/events');

  final MethodChannel _method;
  final EventChannel _eventChannel;

  // One platform stream for the whole life: a second receiveBroadcastStream on
  // the same channel would take over the handler of the first.
  late final Stream<Object?> _events = _eventChannel.receiveBroadcastStream();

  final _listeners = <MultiStreamController<SystemAudioState>>{};
  StreamSubscription<Object?>? _subscription;

  // Last state handed to listeners; dropped when the last one leaves, so a
  // later listener never starts from a stale state.
  SystemAudioState? _sent;

  // Last state read in any way, for the answer to a failed call.
  SystemAudioState? _known;

  @override
  bool get available => true;

  @override
  Stream<SystemAudioState> watch() => Stream.multi((controller) {
    _listeners.add(controller);
    _subscription ??= _events.listen(_onMessage, onError: _onError);
    final sent = _sent;
    if (sent != null) controller.add(sent);
    controller.onCancel = () => _remove(controller);
  });

  void _onMessage(Object? message) {
    final state = systemAudioStateOf(message);
    if (state == null) {
      _log.warning('dropped a malformed state message');
      return;
    }
    _known = state;
    if (state == _sent) return;
    _sent = state;
    for (final listener in _listeners.toList()) {
      listener.add(state);
    }
  }

  void _onError(Object e) {
    // Only error events sent by the native side come here; a failed listen
    // (no native side) is reported to the Flutter error handler instead.
    _log.warning('state events failed: ${_describe(e)}');
  }

  Future<void> _remove(
    MultiStreamController<SystemAudioState> controller,
  ) async {
    if (!_listeners.remove(controller) || _listeners.isNotEmpty) return;
    final subscription = _subscription;
    _subscription = null;
    _sent = null;
    await subscription?.cancel();
  }

  @override
  Future<SystemAudioState?> setVolume(int index) =>
      _state('setVolume', {'index': index});

  @override
  Future<SystemAudioState?> step(int delta) => _state('step', {'delta': delta});

  @override
  Future<SystemAudioState?> setMuted(bool muted) =>
      _state('setMuted', {'muted': muted});

  Future<SystemAudioState?> _state(String method, Object? arguments) async {
    try {
      final reply = await _method.invokeMethod<Object?>(method, arguments);
      final state = systemAudioStateOf(reply);
      if (state == null) {
        _log.warning('$method: malformed reply');
        return _known;
      }
      return _known = state;
    } on PlatformException catch (e) {
      _log.warning('$method failed: ${e.code}');
    } on MissingPluginException {
      _log.warning('$method failed: no native side');
    }
    return _known;
  }

  @override
  Future<void> showVolumePanel() async {
    try {
      await _method.invokeMethod<void>('showVolumePanel');
    } on PlatformException catch (e) {
      _log.warning('showVolumePanel failed: ${e.code}');
    } on MissingPluginException {
      _log.warning('showVolumePanel failed: no native side');
    }
  }

  @override
  Future<bool> openOutputSwitcher() async {
    try {
      return await _method.invokeMethod<bool>('openOutputSwitcher') ?? false;
    } on PlatformException catch (e) {
      _log.warning('openOutputSwitcher failed: ${e.code}');
    } on MissingPluginException {
      _log.warning('openOutputSwitcher failed: no native side');
    }
    return false;
  }

  static String _describe(Object e) =>
      e is PlatformException ? e.code : e.runtimeType.toString();
}
