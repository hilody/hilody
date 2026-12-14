import '../../platform/domain/system_audio.dart';

/// One settled look at the volumes: the system's (null where the platform has
/// none) and the app's own level.
class SilenceReading {
  const SilenceReading({
    this.system,
    required this.ownLevel,
    required this.ownCounts,
  });

  final SystemAudioState? system;

  /// The app's own level, 0-100.
  final int ownLevel;

  /// Whether the own level is the one that counts (own-volume mode, or no
  /// system volume).
  final bool ownCounts;

  /// Muted or at step 0, on a volume that can change. The step reads [min]
  /// while muted, so both are checked; a [min] above 0 that is not muted is
  /// audible.
  bool get systemSilent {
    final s = system;
    if (s == null || s.fixed) return false;
    return s.muted || s.index <= 0;
  }

  bool get ownSilent => ownCounts && ownLevel <= 0;

  bool get silent => systemSilent || ownSilent;

  /// This reading with the output's name of [last] kept when this one has
  /// none and the output otherwise matches, so a name that goes missing is not
  /// forgotten and a later different name still shows as a change.
  SilenceReading carryNameFrom(SilenceReading? last) {
    final s = system;
    final l = last?.system;
    if (s == null || l == null || s.output.name != null) return this;
    if (l.output.name == null || !_sameShape(s, l)) return this;
    return SilenceReading(
      system: SystemAudioState(
        index: s.index,
        min: s.min,
        max: s.max,
        muted: s.muted,
        fixed: s.fixed,
        output: SystemAudioOutput(kind: s.output.kind, name: l.output.name),
      ),
      ownLevel: ownLevel,
      ownCounts: ownCounts,
    );
  }
}

bool _sameShape(SystemAudioState a, SystemAudioState b) =>
    a.output.kind == b.output.kind && a.min == b.min && a.max == b.max;

bool _sameOutput(SystemAudioState a, SystemAudioState b) {
  if (!_sameShape(a, b)) return false;
  final x = a.output.name;
  final y = b.output.name;
  return x == null || y == null || x == y;
}

enum SilencePlayback { playing, held }

enum SilenceAction { nothing, pauseAndHold, pauseOnly, resume, endWait }

/// What to do when [next] settles after [last]. [last] null is the first
/// reading: a starting point, nothing to do.
SilenceAction silenceActionFor({
  required SilenceReading? last,
  required SilenceReading next,
  required SilencePlayback playback,
}) {
  if (last == null) return SilenceAction.nothing;
  final playing = playback == SilencePlayback.playing;

  // The level that counts changed: a new starting point.
  if (last.ownCounts != next.ownCounts) {
    return playing ? SilenceAction.nothing : SilenceAction.endWait;
  }

  final a = last.system;
  final b = next.system;
  // The system side starts to be read: a starting point, not a new output.
  if (a == null && b != null) return SilenceAction.nothing;
  final outputChanged =
      (a == null) != (b == null) ||
      (a != null && b != null && !_sameOutput(a, b));
  if (outputChanged) {
    if (!playing) return SilenceAction.endWait;
    if (!next.systemSilent) return SilenceAction.nothing;
    return b!.output.kind == SystemAudioOutputKind.speaker
        ? SilenceAction.pauseOnly
        : SilenceAction.pauseAndHold;
  }

  if (playing) {
    return !last.silent && next.silent
        ? SilenceAction.pauseAndHold
        : SilenceAction.nothing;
  }
  if (next.silent) return SilenceAction.nothing;
  // A name that vanished while the level rose: not sure it is the same
  // device, so no resume.
  if (a != null &&
      b != null &&
      a.output.name != null &&
      b.output.name == null) {
    return SilenceAction.endWait;
  }
  return SilenceAction.resume;
}
