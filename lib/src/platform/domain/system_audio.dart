/// What the device's media output is, by how it connects.
enum SystemAudioOutputKind { speaker, wired, bluetooth, usb, hdmi, other }

/// Where the media sound goes now. [name] is the device's own name; it is null
/// for the built-in speaker or when the system gives none. Never log it.
class SystemAudioOutput {
  const SystemAudioOutput({required this.kind, this.name});

  final SystemAudioOutputKind kind;
  final String? name;

  @override
  bool operator ==(Object other) =>
      other is SystemAudioOutput && other.kind == kind && other.name == name;

  @override
  int get hashCode => Object.hash(kind, name);
}

/// The device's media volume as the system keeps it. Every output has its own
/// level, so a new [output] usually comes with a new [index].
class SystemAudioState {
  const SystemAudioState({
    required this.index,
    required this.min,
    required this.max,
    required this.muted,
    required this.fixed,
    required this.output,
  });

  /// Current step, from [min] to [max]. Reads [min] while [muted] on most
  /// devices; callers that need the level before the mute keep it themselves.
  final int index;

  /// Lowest step. Usually 0; some devices have a higher stream minimum.
  final int min;

  /// Highest step. The step count is the device's own.
  final int max;

  /// Whether the media stream is muted.
  final bool muted;

  /// The device has a fixed volume (set and mute do nothing); the UI shows the
  /// slider disabled.
  final bool fixed;

  final SystemAudioOutput output;

  @override
  bool operator ==(Object other) =>
      other is SystemAudioState &&
      other.index == index &&
      other.min == min &&
      other.max == max &&
      other.muted == muted &&
      other.fixed == fixed &&
      other.output == output;

  @override
  int get hashCode => Object.hash(index, min, max, muted, fixed, output);
}

/// The phone's own media volume and output. Not available on Linux and iOS,
/// where the app keeps its own level.
abstract interface class SystemAudio {
  /// False: no system volume and no output switcher; every other member does
  /// nothing.
  bool get available;

  /// The state as soon as it is listened to, then on every change (hardware
  /// keys, other apps, a new output). Equal states are not repeated. The native
  /// side listens only while someone listens here.
  Stream<SystemAudioState> watch();

  /// Sets the step (clamped into min..max) without any system UI. Setting 0
  /// also mutes. Returns the state read back: the system may refuse or cap the
  /// value. On an error the last known state, or null when there never was
  /// one. Never throws.
  Future<SystemAudioState?> setVolume(int index);

  /// Moves by [delta] steps, read and set on the native side. When muted it
  /// unmutes first and goes on from the level before the mute. Returns the
  /// state read back, as [setVolume] does.
  Future<SystemAudioState?> step(int delta);

  /// Mutes or unmutes the media stream without system UI. Unmuting a stream
  /// that was set to 0 stays at 0. Returns the state read back,
  /// as [setVolume] does.
  Future<SystemAudioState?> setMuted(bool muted);

  /// Shows the system volume panel.
  Future<void> showVolumePanel();

  /// Opens the system output switcher, or the nearest system screen that lists
  /// outputs. False when nothing could be opened.
  Future<bool> openOutputSwitcher();
}
