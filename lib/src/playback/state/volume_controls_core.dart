part of 'volume_controls.dart';

/// The level the system keeps for the output and range it was seen on.
typedef _Remembered = ({int level, SystemAudioOutput output, int min, int max});

/// State and helpers shared by the system and app commands.
abstract class _VolumeCore extends Notifier<VolumeControlsState> {
  late final SystemVolumeWriter _writer;

  /// Last level above 0 asked for or seen unmuted on this output (system
  /// mode). Kept for the run; an output or range change forgets it.
  _Remembered? _remembered;

  /// Views listening to the system volume now.
  int _feeds = 0;

  /// App-mode commands not finished yet.
  int _appBusy = 0;

  Future<SystemAudioState?>? _reading;

  /// Ends the read of a state in progress (its listener goes away).
  void Function()? _cancelRead;

  /// Whether volume controls act on the phone's volume now.
  bool get _inSystemMode =>
      ref.read(systemAudioProvider).available &&
      !ref.read(ownVolumeSettingProvider);

  /// The level a muted system volume comes back to, if one is remembered.
  int? get levelBeforeMute => _remembered?.level;

  /// A system state from an event or a reply.
  void observe(SystemAudioState s) {
    if (!ref.mounted) return;
    final prev = state.system;
    final r = _remembered;
    if (r != null && !_sameDevice(s, r.output, r.min, r.max)) {
      _remembered = null;
    }
    var wanted = state.wanted;
    if (prev != null && !_sameDevice(s, prev.output, prev.min, prev.max)) {
      // Another output or range: the level that was asked, and the one that
      // waits to be sent, were meant for the old one. A waiting mute is for
      // the whole stream and still goes out.
      _writer.dropQueuedLevel();
      if (wanted?.mode == VolumeMode.system && !_writer.hasQueuedMute) {
        wanted = null;
      }
    }
    // While a write is under way the level asked for is newer than any state.
    if (wanted?.mode != VolumeMode.system) _rememberSeen(s);
    state = (system: s, wanted: wanted);
  }

  /// A device may report its real level while muted.
  void _rememberSeen(SystemAudioState s) {
    if (s.index > 0 && (!s.muted || s.index > s.min)) _remember(s, s.index);
  }

  bool _sameDevice(SystemAudioState s, SystemAudioOutput o, int min, int max) =>
      s.output == o && s.min == min && s.max == max;

  void _remember(SystemAudioState s, int level) {
    _remembered = (level: level, output: s.output, min: s.min, max: s.max);
  }

  void _feedStarted() => _feeds++;

  void _feedStopped() {
    _feeds--;
    // After the dispose is over: a view that comes back at once takes its
    // newest state after this runs.
    scheduleMicrotask(_dropSystemIfUnwatched);
  }

  /// With nobody listening a held state goes stale: forget it and read a new
  /// one on demand. Left unmuted, the remembered level goes too: what happens
  /// to the phone's volume after that is not seen, and a step from an old loud
  /// level would jump. A mute seen while watched keeps its level.
  void _dropSystemIfUnwatched() {
    if (!ref.mounted || _feeds > 0 || _writer.busy) return;
    final s = state.system;
    if (s != null) {
      if (!s.muted) _remembered = null;
      state = (system: null, wanted: state.wanted);
    }
  }

  void _clearWanted(VolumeMode mode) {
    if (ref.mounted && state.wanted?.mode == mode) {
      state = (system: state.system, wanted: null);
    }
  }

  /// A level change by the user ends a running sleep fade; without a player
  /// there is none, and none is made for it. Hardware keys and system events
  /// never come through here.
  void _endSleepFade() {
    if (!ref.read(playerControllerProvider.exists)) return;
    try {
      unawaited(
        ref.read(playerControllerProvider).endSleepFade().catchError((
          Object e,
        ) {
          _log.warning('ending the sleep fade failed: ${e.runtimeType}');
        }),
      );
    } on Object catch (e) {
      _log.warning('ending the sleep fade failed: ${e.runtimeType}');
    }
  }
}
