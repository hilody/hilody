import '../../media/domain/play_context.dart';
import '../../platform/domain/setting.dart';
import 'equalizer.dart';
import 'fade_lengths.dart';
import 'listen_accumulator.dart';
import 'listen_clear_scope.dart';
import 'playback_speed.dart';
import 'repeat_mode.dart';
import 'replay_gain.dart';
import 'silence_resume_limits.dart';

int _int(Object? json) {
  if (json is int) return json;
  if (json is double && json.isFinite && json == json.roundToDouble()) {
    return json.toInt();
  }
  throw FormatException('Not an integer: $json');
}

/// Entry id of the loaded queue entry; null = none.
final Setting<int?> currentEntrySetting = Setting<int?>(
  'playback.queue.current_entry',
  null,
  decode: (json) => json == null ? null : _int(json),
  encode: (v) => v,
);

/// Entry ids of the play-next run: the entries added with "play next" that
/// still wait right after the current one. Kept so that a later "play next"
/// goes behind them after a restart. Ids that are no longer a contiguous run
/// after the current entry are ignored on restore.
final Setting<List<int>> playNextRunSetting = Setting<List<int>>(
  'playback.queue.play_next_run',
  const [],
  decode: (json) {
    if (json is! List) throw FormatException('Not a list: $json');
    return [for (final v in json) _int(v)];
  },
  encode: (v) => v,
);

/// Last saved position in the loaded entry, ms.
final Setting<int> positionMsSetting = Setting<int>(
  'playback.position_ms',
  0,
  decode: (json) => _int(json) < 0 ? 0 : _int(json),
  encode: (v) => v,
);

final Setting<bool> shuffleSetting = Setting<bool>(
  'playback.shuffle',
  false,
  decode: (json) {
    if (json is bool) return json;
    throw FormatException('Not a bool: $json');
  },
  encode: (v) => v,
);

/// Stored as `'off' | 'all' | 'one' | 'allShuffled'`: the first three are the
/// original values, the last one is the reshuffled repeat of the whole queue.
final Setting<RepeatMode> repeatSetting = Setting<RepeatMode>(
  'playback.repeat',
  RepeatMode.off,
  decode: (json) => enumByName(RepeatMode.values, json),
  encode: (v) => v.name,
);

/// Extra plays of the loaded entry still to come under a counted repeat
/// (0 = none, at most 99). Out-of-range stored values are clamped.
final Setting<int> repeatCountSetting = Setting<int>(
  'playback.repeat_count',
  0,
  decode: (json) => _int(json).clamp(0, maxRepeatTimes),
  encode: (v) => v.clamp(0, maxRepeatTimes),
);

/// Where the queue was started: `{kind, ref, label}`. An unknown kind (a
/// newer version wrote it) reads as a plain [PlayContextKind.queue], without
/// its label and ref.
final Setting<PlayContext?> contextSetting = Setting<PlayContext?>(
  'playback.context',
  null,
  decode: (json) {
    if (json == null) return null;
    if (json is! Map) throw FormatException('Not a context: $json');
    final kind = json['kind'];
    final ref = json['ref'];
    final label = json['label'];
    if ((ref != null && ref is! String) ||
        (label != null && label is! String)) {
      throw FormatException('Bad context: $json');
    }
    final known = PlayContextKind.values.asNameMap()[kind];
    // A kind this build does not know keeps neither its label nor its ref:
    // saving them as a named queue would lose the real kind for good.
    if (known == null) return const PlayContext(PlayContextKind.queue);
    return PlayContext(known, ref: ref as String?, label: label as String?);
  },
  encode: (v) =>
      v == null ? null : {'kind': v.kind.name, 'ref': v.ref, 'label': v.label},
);

/// Volume 0-100 (desktop). Out-of-range stored values are clamped.
final Setting<int> volumeSetting = Setting<int>(
  'playback.volume',
  100,
  decode: (json) => _int(json).clamp(0, 100),
  encode: (v) => v.clamp(0, 100),
);

/// The level to return to when unmuting, set while the volume is 0 and null
/// otherwise. Kept so that a muted start still unmutes to the earlier level.
final Setting<int?> volumeBeforeMuteSetting = Setting<int?>(
  'playback.volume_before_mute',
  null,
  decode: (json) => json == null ? null : _int(json).clamp(1, 100),
  encode: (v) => v?.clamp(1, 100),
);

/// Which button of the transport row "previous" is.
enum PreviousButtonPolicy {
  /// Always the previous track (today's behaviour).
  alwaysPrevious,

  /// After 3 s of the track the button restarts it; within the first 3 s it
  /// goes to the previous track.
  restartAfter3s,
}

/// Settings key `playback.previous_button`, default
/// [PreviousButtonPolicy.alwaysPrevious]. Applies to the buttons and the
/// system media controls, never to swipes.
final Setting<PreviousButtonPolicy> previousButtonSetting =
    Setting<PreviousButtonPolicy>(
      'playback.previous_button',
      PreviousButtonPolicy.alwaysPrevious,
      decode: (json) => enumByName(PreviousButtonPolicy.values, json),
      encode: (v) => v.name,
    );

/// Settings key `playback.listen_rule`: `{afterMs, percent}`. Not a map, a
/// missing or non-finite number reads as the default; numbers off the grid
/// are snapped to it.
final Setting<ListenRule> listenRuleSetting = Setting<ListenRule>(
  'playback.listen_rule',
  ListenRule.standard,
  decode: (json) {
    if (json is! Map) throw FormatException('Not a listen rule: $json');
    return ListenRule.snapped(_int(json['afterMs']), _int(json['percent']));
  },
  encode: (v) => {'afterMs': v.afterMs, 'percent': v.percent},
);

/// Settings key `playback.cleared_ranges`: what history clears removed lately,
/// as `[from, to, at]` lists. See `OutsideListens`.
final Setting<List<ClearedRange>> clearedRangesSetting =
    Setting<List<ClearedRange>>(
      'playback.cleared_ranges',
      const [],
      decode: (json) {
        if (json is! List) throw FormatException('Not a list: $json');
        return [
          for (final r in json)
            if (r case [final int? from, final int to, final int at])
              (from: from, to: to, at: at),
        ];
      },
      encode: (v) => [
        for (final r in v) [r.from, r.to, r.at],
      ],
    );

/// Settings key `playback.preload_next`, default on: with the stream cache on,
/// the next song is downloaded ahead on a network that costs nothing.
final Setting<bool> preloadNextSetting = Setting<bool>(
  'playback.preload_next',
  true,
  decode: (json) {
    if (json is bool) return json;
    throw FormatException('Not a bool: $json');
  },
  encode: (v) => v,
);

/// Settings key `playback.history_enabled`, default on. Off: no new listen is
/// written to the play log; the rows already there stay.
final Setting<bool> historyEnabledSetting = Setting<bool>(
  'playback.history_enabled',
  true,
  decode: (json) {
    if (json is bool) return json;
    throw FormatException('Not a bool: $json');
  },
  encode: (v) => v,
);

/// Settings key `playback.replay_gain_mode`, default [ReplayGainMode.off].
final Setting<ReplayGainMode> replayGainModeSetting = Setting<ReplayGainMode>(
  'playback.replay_gain_mode',
  ReplayGainMode.off,
  decode: (json) => enumByName(ReplayGainMode.values, json),
  encode: (v) => v.name,
);

/// Settings key `playback.replay_gain_preamp_db`, default 0. A stored number
/// is snapped to the nearest of [replayGainPreampPresets]; a non-finite one
/// reads as 0.
final Setting<double> replayGainPreampSetting = Setting<double>(
  'playback.replay_gain_preamp_db',
  0,
  decode: (json) {
    if (json is! num) throw FormatException('Not a number: $json');
    return snapReplayGainPreamp(json.toDouble());
  },
  encode: snapReplayGainPreamp,
);

/// Settings key `playback.replay_gain_prevent_clipping`, default on.
final Setting<bool> replayGainPreventClippingSetting = Setting<bool>(
  'playback.replay_gain_prevent_clipping',
  true,
  decode: (json) {
    if (json is bool) return json;
    throw FormatException('Not a bool: $json');
  },
  encode: (v) => v,
);

/// Settings key `playback.fade_in_ms`, default 0 (Off): how long the volume
/// takes to rise when the user presses Play. A stored length off the presets
/// is snapped to the nearest one.
final Setting<int> fadeInMsSetting = Setting<int>(
  'playback.fade_in_ms',
  0,
  decode: (json) => snapFadeLength(_int(json)),
  encode: snapFadeLength,
);

/// Settings key `playback.fade_out_ms`, default 0 (Off): how long the volume
/// takes to fall when the user presses Pause. Snapped like [fadeInMsSetting].
final Setting<int> fadeOutMsSetting = Setting<int>(
  'playback.fade_out_ms',
  0,
  decode: (json) => snapFadeLength(_int(json)),
  encode: snapFadeLength,
);

/// Settings key `playback.own_volume`, default off: where the platform has a
/// system volume, the app keeps a level of its own on top of it. Ignored on
/// platforms without a system volume, where the app's level is the only one.
final Setting<bool> ownVolumeSetting = Setting<bool>(
  'playback.own_volume',
  false,
  decode: (json) {
    if (json is bool) return json;
    throw FormatException('Not a bool: $json');
  },
  encode: (v) => v,
);

/// General speed for songs without their own speed. Defaults to 1. Stored
/// numbers snap to the grid and range of [PlaybackSpeed]. A non-finite
/// number reads as 1.
final Setting<double> speedSetting = Setting<double>(
  'playback.speed',
  PlaybackSpeed.normal,
  decode: (json) {
    if (json is! num) throw FormatException('Not a number: $json');
    return PlaybackSpeed.snap(json.toDouble());
  },
  encode: PlaybackSpeed.snap,
);

/// Settings key `playback.pause_at_silence`, default on: playing pauses when
/// the volume reaches 0.
final Setting<bool> pauseAtSilenceSetting = Setting<bool>(
  'playback.pause_at_silence',
  true,
  decode: (json) {
    if (json is bool) return json;
    throw FormatException('Not a bool: $json');
  },
  encode: (v) => v,
);

/// Settings key `playback.resume_after_silence_min`, default 5: minutes a
/// pause at silence still plays again when the volume rises (0 = never,
/// -1 = always). A stored value off the stops is snapped to the nearest one.
final Setting<int> resumeAfterSilenceMinSetting = Setting<int>(
  'playback.resume_after_silence_min',
  silenceResumeDefaultMin,
  decode: (json) => snapSilenceResumeMin(_int(json)),
  encode: snapSilenceResumeMin,
);

List<double> _equalizerGains(Object? json) => json is List
    ? [for (final g in json) g is num ? g.toDouble() : 0]
    : const [];

/// Settings key `playback.equalizer`: `{enabled, gains, preset, auto_volume}`.
/// `gains` are the band levels. A bad field reads as its default (a bad
/// `preset` as null, edited by hand), a bad band as 0, a level is rounded to 0.1 dB and clamped.
final Setting<EqualizerState> equalizerSetting = Setting<EqualizerState>(
  'playback.equalizer',
  EqualizerState(),
  decode: (json) {
    if (json is! Map) throw FormatException('Not an equalizer: $json');
    final enabled = json['enabled'];
    final preset = json['preset'];
    final autoVolume = json['auto_volume'];
    return EqualizerState(
      enabled: enabled is bool && enabled,
      gains: _equalizerGains(json['gains']),
      preset: preset is String ? preset : null,
      autoVolume: autoVolume is! bool || autoVolume,
    );
  },
  encode: (v) => {
    'enabled': v.enabled,
    'gains': v.gains,
    'preset': v.preset,
    'auto_volume': v.autoVolume,
  },
);

/// Settings key `playback.equalizer_presets`: the user's presets, a list of
/// `{id, name, gains}`. A broken entry (or a repeated id or name; the headphone
/// preset may repeat a name) is dropped, the others stay.
final Setting<List<EqualizerUserPreset>> equalizerPresetsSetting =
    Setting<List<EqualizerUserPreset>>(
      'playback.equalizer_presets',
      const [],
      decode: (json) {
        if (json is! List) throw FormatException('Not a list: $json');
        final presets = <EqualizerUserPreset>[];
        for (final entry in json) {
          if (entry is! Map) continue;
          final id = entry['id'];
          final name = entry['name'];
          final gains = entry['gains'];
          if (id is! String || id.isEmpty) continue;
          if (name is! String || gains is! List) continue;
          if (presets.any((p) => p.id == id)) continue;
          // A headphone's name is not the user's: no length or repeat rule.
          if (isHeadphonePreset(id)
              ? name.trim().isEmpty
              : equalizerNameProblem(
                      name,
                      presets.where((p) => !isHeadphonePreset(p.id)),
                    ) !=
                    null) {
            continue;
          }
          presets.add(
            EqualizerUserPreset(
              id: id,
              name: name,
              gains: _equalizerGains(gains),
            ),
          );
        }
        return presets;
      },
      encode: (v) => [
        for (final p in v) {'id': p.id, 'name': p.name, 'gains': p.gains},
      ],
    );

/// The size limits offered for the stream cache, in MB; zero is off.
const streamCacheSizesMb = [0, 512, 1024, 2048, 5120, 10240];

/// Settings key `playback.stream_cache_mb`, default 1 GB. A value that is not
/// one of [streamCacheSizesMb] reads as the default.
final Setting<int> streamCacheMbSetting = Setting<int>(
  'playback.stream_cache_mb',
  1024,
  decode: (json) {
    final mb = _int(json);
    if (!streamCacheSizesMb.contains(mb)) {
      throw FormatException('Not a stream cache size: $json');
    }
    return mb;
  },
  encode: (v) => v,
);
