part of 'volume_controls.dart';

/// Commands on the app's own 0-100 level, written by the controller later,
/// inside its command chain; until then the wanted value is shown.
mixin _AppCommands on _VolumeCore {
  ({int value, int? before}) _appNow() {
    final w = state.wanted;
    if (w != null && w.mode == VolumeMode.app) {
      return (value: w.value, before: w.before);
    }
    return (
      value: ref.read(volumeSettingProvider),
      before: ref.read(volumeBeforeMuteSettingProvider),
    );
  }

  Future<void> _setApp(int value) {
    final now = _appNow();
    final v = value.clamp(0, 100);
    return _runApp(now, v, (c) => c.setVolume(v));
  }

  Future<void> _muteApp() {
    final now = _appNow();
    final v = now.value == 0 ? (now.before ?? 100) : 0;
    return _runApp(now, v, (c) => c.toggleMute());
  }

  Future<void> _stepApp(int sign) {
    final now = _appNow();
    final delta = sign * appVolumeStep;
    final base = now.value == 0 ? (now.before ?? 0) : now.value;
    return _runApp(
      now,
      (base + delta).clamp(0, 100),
      (c) => c.changeVolumeBy(delta),
    );
  }

  Future<void> _runApp(
    ({int value, int? before}) now,
    int v,
    Future<void> Function(PlayerController c) run,
  ) async {
    // The level before a mute: this one when it mutes, none once audible.
    final before = v == 0 ? (now.value > 0 ? now.value : now.before) : null;
    _appBusy++;
    state = (
      system: state.system,
      wanted: (mode: VolumeMode.app, value: v, muted: v == 0, before: before),
    );
    try {
      await run(ref.read(playerControllerProvider));
    } on Object catch (e) {
      _log.warning('volume command failed: ${e.runtimeType}');
    } finally {
      _appBusy--;
    }
    // The setting arrives from the store a little after the command ends.
    await Future<void>.delayed(Duration.zero);
    if (ref.mounted && _appBusy == 0) _clearWanted(VolumeMode.app);
  }
}
