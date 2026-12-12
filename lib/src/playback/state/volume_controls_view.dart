import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../platform/domain/system_audio.dart';

/// Whose level the volume controls show and change.
enum VolumeMode {
  /// The phone's media volume (Android, own volume off).
  system,

  /// The app's own level, 0-100 (Linux, iOS, or own volume on).
  app,
}

/// A volume the user asked for that the real level has not caught up with.
/// It belongs to one [mode]; [before] is the level before a mute (app mode).
typedef VolumeWanted = ({VolumeMode mode, int value, bool muted, int? before});

/// App level moved by one key or wheel step.
const int appVolumeStep = 5;

/// Native step of a key or wheel notch: 5 % of the range, at least one index.
int systemStepOf(int min, int max) => math.max(1, ((max - min) * 0.05).round());

/// The level a muted system volume comes back to when none is remembered: a
/// third of the range above the minimum.
int systemFallbackLevel(int min, int max) =>
    math.min(max, min + math.max(1, ((max - min) / 3).round()));

/// What a volume control draws, and nothing else. Slider values are in
/// [min]..[max] units of the mode; [percent] is for text and the icon.
@immutable
class VolumeView {
  const VolumeView({
    required this.mode,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.muted,
    required this.enabled,
    required this.step,
    this.known = true,
    this.stepFrom,
  });

  /// Nothing known yet: locked, and neither muted nor at any level. Every new
  /// watcher starts here (the state is dropped when the last one leaves) until
  /// the phone answers, so a control that must never look locked or dim (the
  /// sound bar) should draw these first frames quietly.
  const VolumeView.unknown()
    : mode = VolumeMode.system,
      value = 0,
      min = 0,
      max = 100,
      divisions = null,
      muted = false,
      enabled = false,
      known = false,
      step = 5,
      stepFrom = null;

  /// The phone's volume. [wanted] shows at once while a write is under way.
  factory VolumeView.system({
    required SystemAudioState state,
    required VolumeWanted? wanted,
    required int? levelBeforeMute,
  }) {
    final min = state.min;
    final max = state.max > min ? state.max : min + 1;
    final value = (wanted?.value ?? state.index).clamp(min, max);
    final muted = (wanted?.muted ?? state.muted) || value == 0;
    // A device that reports its real level while muted tells it here.
    final before =
        levelBeforeMute ??
        (state.muted && state.index > min ? state.index : null);
    return VolumeView(
      mode: VolumeMode.system,
      value: value.toDouble(),
      min: min.toDouble(),
      max: max.toDouble(),
      divisions: max - min,
      muted: muted,
      enabled: !state.fixed,
      step: systemStepOf(min, max).toDouble(),
      stepFrom: muted
          ? (before ?? systemFallbackLevel(min, max)).toDouble()
          : null,
    );
  }

  /// The app's own level. [before] is the level before a mute: the wanted
  /// record's while something is wanted, else the setting's.
  factory VolumeView.app({
    required int volume,
    required int? before,
    required VolumeWanted? wanted,
  }) {
    final value = wanted?.value ?? volume;
    return VolumeView(
      mode: VolumeMode.app,
      value: value.toDouble(),
      min: 0,
      max: 100,
      divisions: null,
      muted: value == 0,
      enabled: true,
      step: appVolumeStep.toDouble(),
      stepFrom: value == 0 ? (before ?? 0).toDouble() : null,
    );
  }

  final VolumeMode mode;
  final double value;
  final double min;
  final double max;

  /// Steps of the slider; null in app mode (any whole level).
  final int? divisions;

  /// Muted by the system flag or at level 0.
  final bool muted;

  /// False while locked: a fixed-volume output, or no state read yet.
  final bool enabled;

  /// False until the level is known (first system state not read yet).
  final bool known;

  /// Key and wheel step in slider units.
  final double step;

  /// The level a muted change counts from; null while not muted.
  final double? stepFrom;

  /// [value] as a rounded percentage of the top step.
  int get percent => percentOf(value);

  int percentOf(double v) => max <= 0 ? 0 : (v * 100 / max).round();

  @override
  bool operator ==(Object other) =>
      other is VolumeView &&
      other.mode == mode &&
      other.value == value &&
      other.min == min &&
      other.max == max &&
      other.divisions == divisions &&
      other.muted == muted &&
      other.enabled == enabled &&
      other.known == known &&
      other.step == step &&
      other.stepFrom == stepFrom;

  @override
  int get hashCode => Object.hash(
    mode,
    value,
    min,
    max,
    divisions,
    muted,
    enabled,
    known,
    step,
    stepFrom,
  );
}
