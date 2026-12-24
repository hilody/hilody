import 'dart:math' as math;

import '../../state/sleep_timer_provider.dart';

/// What the custom screen sets: minutes, a clock time or a number of tracks.
enum SleepTimerKind { minutes, at, tracks }

/// Limits, steps and quick choices of one [SleepTimerKind]. The only place
/// the numbers live: the field, buttons, ruler and chips all read them here.
class SleepTimerRange {
  const SleepTimerRange({
    required this.min,
    required this.max,
    required this.rulerMax,
    required this.step,
    required this.defaultValue,
    required this.presets,
    this.rulerMajorEvery = 5,
    this.rulerLabelEvery = 15,
  });

  /// Fewest and most a typed number can be.
  final int min;
  final int max;

  /// The ruler runs from [min] to this; a larger typed number leaves it at
  /// the end.
  final int rulerMax;

  /// Ruler ticks: a taller one every [rulerMajorEvery] units, a number every
  /// [rulerLabelEvery].
  final int rulerMajorEvery;
  final int rulerLabelEvery;

  /// Amount of the − / + buttons.
  final int step;
  final int defaultValue;

  /// Quick choices: the chips of the custom screen (and, for minutes, the
  /// tiles of the first screen).
  final List<int> presets;

  int clamp(int value) => value < min ? min : (value > max ? max : value);
}

const sleepMinutesRange = SleepTimerRange(
  min: sleepTimerMinMinutes,
  max: sleepTimerMaxMinutes,
  rulerMax: 180,
  step: 5,
  defaultValue: 45,
  presets: [15, 30, 45, 60, 90],
);

const sleepTracksRange = SleepTimerRange(
  min: sleepTimerMinTracks,
  max: sleepTimerMaxTracks,
  rulerMax: sleepTimerMaxTracks,
  rulerLabelEvery: 1,
  step: 1,
  defaultValue: 3,
  presets: [1, 2, 3, 5, 10],
);

SleepTimerRange sleepRangeOf(SleepTimerKind kind) =>
    kind == SleepTimerKind.tracks ? sleepTracksRange : sleepMinutesRange;

/// First code point of each block of ten decimal digits that typed text may
/// use (ASCII, Arabic-Indic, Indic scripts, Thai, Lao, Tibetan, Myanmar,
/// Khmer, Mongolian, full-width). Other characters are dropped.
const _digitBlocks = <int>[
  0x0030, 0x0660, 0x06F0, 0x07C0, 0x0966, 0x09E6, 0x0A66, 0x0AE6, //
  0x0B66, 0x0BE6, 0x0C66, 0x0CE6, 0x0D66, 0x0E50, 0x0ED0, 0x0F20,
  0x1040, 0x17E0, 0x1810, 0xFF10,
];

/// The digits of [raw] as ASCII, every other character dropped
/// ("１２０" → "120", "45 phút" → "45", "-5" → "5").
String asciiDigitsOf(String raw) {
  final out = StringBuffer();
  for (final c in raw.runes) {
    for (final zero in _digitBlocks) {
      if (c >= zero && c <= zero + 9) {
        out.writeCharCode(0x30 + (c - zero));
        break;
      }
    }
  }
  return out.toString();
}

/// The number [raw] means for [range], or null when it is not a value (empty
/// or zero). It clamps the whole number before anything is cut, so a pasted
/// "1000" is the maximum, not "100".
int? parseTypedNumber(String raw, SleepTimerRange range) {
  final digits = asciiDigitsOf(raw).replaceFirst(RegExp('^0+'), '');
  if (digits.isEmpty) return null;
  // More digits than any int the range could hold is above the maximum.
  final value = digits.length > 9 ? range.max : int.parse(digits);
  return range.clamp(value);
}

const _dayMinutes = 24 * 60;

int _minuteOfDay(DateTime t) => t.hour * 60 + t.minute;

/// The first half hour, as a minute of the day, that is at least [lead] minutes
/// after [now].
int _halfHourAfter(DateTime now, int lead) {
  final part = now.second > 0 || now.millisecond > 0 ? 1 : 0;
  return ((_minuteOfDay(now) + part + lead + 29) ~/ 30 * 30) % _dayMinutes;
}

/// What the user has chosen on the custom screen and not started. Pure: the
/// field, buttons, ruler and chips all go through it.
class SleepTimerDraft {
  const SleepTimerDraft({
    this.kind = SleepTimerKind.minutes,
    this.minutes = 45,
    this.tracks = 3,
    this.atMinute,
    this.unfinished = false,
  });

  /// Starts from the running timer ("Đổi…"): minutes rounded up to whole
  /// minutes, tracks as they are left. Other modes (and off) give the
  /// defaults.
  factory SleepTimerDraft.fromState(SleepTimerState state) {
    switch (state.mode) {
      case SleepTimerMode.minutes:
        final seconds = state.remaining.inSeconds;
        return SleepTimerDraft(
          minutes: sleepMinutesRange.clamp((seconds + 59) ~/ 60),
        );
      case SleepTimerMode.tracks:
        return SleepTimerDraft(
          kind: SleepTimerKind.tracks,
          tracks: sleepTracksRange.clamp(state.tracksLeft),
        );
      case _:
        return const SleepTimerDraft();
    }
  }

  final SleepTimerKind kind;
  final int minutes;
  final int tracks;

  /// The clock time of the "at" kind as a minute of the day; set when that kind
  /// is first chosen, and it stays while the clock moves on.
  final int? atMinute;

  /// What is typed in the clock field is no time yet: nothing can be started.
  final bool unfinished;

  /// [atMinute], or the default for [now]: the next half hour at least 30
  /// minutes away.
  int clockMinute(DateTime now) => atMinute ?? _halfHourAfter(now, 30);

  /// The moment the chosen clock time next comes.
  DateTime moment(DateTime now) {
    final m = clockMinute(now);
    return nextClockTime(now, m ~/ 60, m % 60);
  }

  /// The ruler position of the chosen time: minutes since today's midnight,
  /// past 1440 for tomorrow.
  int clockRulerValue(DateTime now) {
    final m = clockMinute(now);
    return m > _minuteOfDay(now) ? m : m + _dayMinutes;
  }

  /// The ruler of the "at" kind: the 12 hours after [now].
  ({int min, int max}) clockRulerRange(DateTime now) {
    final nm = _minuteOfDay(now);
    return (min: nm + 1, max: nm + sleepTimerMaxMinutes);
  }

  /// Whether the chosen time is further ahead than a timer can be.
  bool tooFar(DateTime now) =>
      moment(now).difference(now).inMilliseconds >
      sleepTimerMaxMinutes * Duration.millisecondsPerMinute;

  int _clockStep(DateTime now, int direction) {
    // From a time too far ahead one − comes back to the last that can be set.
    final v = math.min(clockRulerValue(now), clockRulerRange(now).max + 1);
    return direction > 0 ? (v ~/ 5 + 1) * 5 : (v - 1) ~/ 5 * 5;
  }

  /// Whether − (`-1`) or + (`1`) still lands inside the ruler's window (or,
  /// from a time too far ahead, comes back towards it).
  bool canStepClock(DateTime now, int direction) {
    final next = _clockStep(now, direction);
    final range = clockRulerRange(now);
    return direction > 0 ? next <= range.max : next >= range.min;
  }

  /// The previous / next multiple of 5 minutes.
  SleepTimerDraft steppedClock(DateTime now, int direction) =>
      canStepClock(now, direction)
      ? withClock(_clockStep(now, direction))
      : this;

  /// The next five half hours 15 minutes away or more.
  List<int> clockPresets(DateTime now) {
    final first = _halfHourAfter(now, 15);
    return [for (var i = 0; i < 5; i++) (first + i * 30) % _dayMinutes];
  }

  /// Sets the clock time from a minute of the day or a ruler position.
  SleepTimerDraft withClock(int minute, {bool unfinished = false}) =>
      SleepTimerDraft(
        kind: kind,
        minutes: minutes,
        tracks: tracks,
        atMinute: minute % _dayMinutes,
        unfinished: unfinished,
      );

  SleepTimerRange get range => sleepRangeOf(kind);
  int get value => kind == SleepTimerKind.tracks ? tracks : minutes;

  bool get canStepDown => value > range.min;
  bool get canStepUp => value < range.max;

  /// The value the ruler shows: kept inside the ruler, so a typed 240 stays
  /// the draft's value while the ruler waits at its end.
  int get rulerValue =>
      value > range.rulerMax ? range.rulerMax : value; // min is the ruler's

  /// The chip to light: the one equal to the value, if any.
  int? get matchingPreset => range.presets.contains(value) ? value : null;

  /// Choosing the "at" kind with [now] fixes its default time.
  SleepTimerDraft withKind(SleepTimerKind next, [DateTime? now]) =>
      SleepTimerDraft(
        kind: next,
        minutes: minutes,
        tracks: tracks,
        atMinute: next == SleepTimerKind.at && now != null
            ? clockMinute(now)
            : atMinute,
      );

  /// Sets the current kind's number, kept within its range (chips, ruler).
  SleepTimerDraft withValue(int number) {
    final kept = range.clamp(number);
    final isTracks = kind == SleepTimerKind.tracks;
    return SleepTimerDraft(
      kind: kind,
      minutes: isTracks ? minutes : kept,
      tracks: isTracks ? kept : tracks,
      atMinute: atMinute,
    );
  }

  /// Text typed or pasted: not a value (empty, zero) keeps the last valid
  /// number; anything else is cleaned and clamped ([parseTypedNumber]).
  SleepTimerDraft withTyped(String raw) {
    final typed = parseTypedNumber(raw, range);
    return typed == null ? this : withValue(typed);
  }

  /// The − (`-1`) or + (`1`) button: one step from the current value (an
  /// off-step 24 goes to 29), kept within the range.
  SleepTimerDraft stepped(int direction) =>
      withValue(value + direction * range.step);

  /// Starts the timer the draft describes, replacing a running one. False
  /// when a clock time was refused (nothing changed).
  bool startOn(SleepTimer timer, DateTime now) {
    switch (kind) {
      case SleepTimerKind.minutes:
        timer.startMinutes(minutes);
      case SleepTimerKind.at:
        return timer.startAt(moment(now));
      case SleepTimerKind.tracks:
        timer.startTracks(tracks);
    }
    return true;
  }

  @override
  bool operator ==(Object other) =>
      other is SleepTimerDraft &&
      other.kind == kind &&
      other.minutes == minutes &&
      other.tracks == tracks &&
      other.atMinute == atMinute &&
      other.unfinished == unfinished;

  @override
  int get hashCode => Object.hash(kind, minutes, tracks, atMinute, unfinished);
}
