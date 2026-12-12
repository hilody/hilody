import 'dart:async';

import 'package:logging/logging.dart';

import '../../platform/domain/system_audio.dart';

final _log = Logger('volume_controls');

/// One write to the system volume.
sealed class VolumeWrite {
  const VolumeWrite();
}

class SetLevel extends VolumeWrite {
  const SetLevel(this.value);
  final int value;
}

class SetMuted extends VolumeWrite {
  const SetMuted(this.muted);
  final bool muted;
}

/// One native step; only for a command that could read no state.
class StepBy extends VolumeWrite {
  const StepBy(this.delta);
  final int delta;
}

/// Sends writes to [SystemAudio] one at a time. While a call runs at most one
/// level and one mute wait, in that order: a level that waits when a mute comes
/// is sent before it, a newer mute replaces the waiting mute, and a newer
/// level replaces both (setting a level unmutes). Never throws.
class SystemVolumeWriter {
  SystemVolumeWriter({
    required this._audio,
    required this._onReply,
    required this._onIdle,
  });

  final SystemAudio Function() _audio;
  final VolumeWrite? Function(SystemAudioState?, VolumeWrite) _onReply;
  final void Function() _onIdle;

  final _queue = <VolumeWrite>[];
  Future<void>? _loop;
  bool _disposed = false;

  /// A call is in flight or a write is queued.
  bool get busy => _loop != null;

  /// A write is waiting behind the call in flight.
  bool get hasQueued => _queue.isNotEmpty;

  /// Queues [write]; completes when nothing is left to send.
  Future<void> submit(VolumeWrite write) {
    if (_disposed) return Future<void>.value();
    if (write is SetMuted) {
      _queue.removeWhere((w) => w is! SetLevel);
    } else {
      _queue.clear();
    }
    _queue.add(write);
    return _loop ??= _run();
  }

  /// A mute or unmute is waiting behind the call in flight.
  bool get hasQueuedMute => _queue.any((w) => w is SetMuted);

  /// Drops the waiting writes (the call in flight still ends).
  void clearQueue() => _queue.clear();

  /// Drops a waiting level only: a mute is for the phone's whole stream, not
  /// for one output.
  void dropQueuedLevel() => _queue.removeWhere((w) => w is SetLevel);

  void dispose() {
    _disposed = true;
    _queue.clear();
  }

  Future<void> _run() async {
    try {
      while (!_disposed && _queue.isNotEmpty) {
        final sent = _queue.removeAt(0);
        final reply = await _send(sent);
        if (_disposed) break;
        final follow = _onReply(reply, sent);
        // A write that came in during the call is newer than a follow-up.
        if (follow != null && _queue.isEmpty) _queue.add(follow);
      }
    } finally {
      _loop = null;
      if (!_disposed) _onIdle();
    }
  }

  Future<SystemAudioState?> _send(VolumeWrite write) async {
    final audio = _audio();
    try {
      return switch (write) {
        SetLevel(:final value) => await audio.setVolume(value),
        StepBy(:final delta) => await audio.step(delta),
        SetMuted(:final muted) => await audio.setMuted(muted),
      };
    } on Object catch (e, st) {
      _log.warning('system volume write failed: ${e.runtimeType}', null, st);
      return null;
    }
  }
}
