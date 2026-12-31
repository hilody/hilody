import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';

import '../../../foundation/format/time_of_day_text.dart';
import '../../../../l10n/gen/app_localizations.dart';
import '../../domain/sleep_timer_state.dart';
import '../../state/sleep_estimates.dart';
import '../../../foundation/format/duration_clock.dart';

/// Every text of the sleep timer screens and entries, from l10n. Two kinds of
/// time: what is shown counts seconds ([formatClock]); what a screen reader
/// reads uses minutes rounded up ("24 phút"), so nothing talks every second.
class SleepTimerTexts {
  const SleepTimerTexts(this.l10n, this.clockAt);

  /// Texts for [context]: the app's language, and wall-clock times in 24
  /// hours.
  factory SleepTimerTexts.of(BuildContext context) =>
      SleepTimerTexts(AppLocalizations.of(context), timeOfDayText);

  final AppLocalizations l10n;

  /// A wall-clock time ("23:40").
  final String Function(DateTime) clockAt;

  // ---- durations ----

  /// "15 phút" · "1 giờ" · "1 giờ 30" (tiles, chip tooltips).
  String minutesLabel(int m) => m < 60
      ? l10n.sleepTimerMinutes(m)
      : m % 60 == 0
      ? l10n.sleepTimerHours(m ~/ 60)
      : l10n.sleepTimerHoursMinutesShort(m ~/ 60, m % 60);

  /// "15 ph" · "1 giờ" · "1 giờ 30" (chips).
  String chipLabel(int m) =>
      m < 60 ? l10n.sleepTimerChipMinutes(m) : minutesLabel(m);

  /// "15 phút" · "1 giờ" · "1 giờ 30 phút" (sentences).
  String durationWords(int m) => m < 60
      ? l10n.sleepTimerMinutes(m)
      : m % 60 == 0
      ? l10n.sleepTimerHours(m ~/ 60)
      : l10n.sleepTimerHoursMinutes(m ~/ 60, m % 60);

  /// Unit under the big number: "phút", or "phút · 1 giờ 30 phút" from one
  /// hour.
  String unitMinutes(int value) => value < 60
      ? l10n.sleepTimerUnitMinutes
      : l10n.sleepTimerUnitMinutesWords(durationWords(value));

  String unitTracks(int count) => l10n.sleepTimerUnitTracks(count);

  // ---- wall-clock texts ----

  String tileUntil(DateTime now, int minutes) =>
      l10n.sleepTimerTileUntil(clockAt(now.add(Duration(minutes: minutes))));

  /// Label of a start tile: "Bắt đầu 15 phút, dừng lúc 23:40".
  String tileStartLabel(DateTime now, int minutes) =>
      l10n.sleepTimerTileStartLabel(
        durationWords(minutes),
        clockAt(now.add(Duration(minutes: minutes))),
      );

  /// "Dừng lúc 23:40" for a timer of [minutes] started at [now].
  String stopsAt(DateTime now, int minutes) =>
      l10n.sleepTimerStopsAt(clockAt(now.add(Duration(minutes: minutes))));

  /// "Còn 35 phút" until [at], rounded up, 1 at least.
  String timeLeftUntil(DateTime now, DateTime at) => l10n.sleepTimerPillLeft(
    durationWords(math.max(1, _ceilMinutes(at.difference(now)))),
  );

  /// Why a clock time cannot be started, with the latest one that can.
  String tooFar(DateTime now) => l10n.sleepTimerAtTooFar(
    clockAt(now.add(const Duration(minutes: sleepTimerMaxMinutes))),
  );

  String stopsAtTime(DateTime at) => l10n.sleepTimerStopsAt(clockAt(at));

  String stopsAfterTracks(int count) => l10n.sleepTimerStopsAfterTracks(count);

  // ---- "còn …" of the end-of rows ----

  String leftTime(Duration d) =>
      l10n.sleepTimerLeftTime(formatClock(d, roundUp: true));

  /// "còn 4 bài", "còn 7 bài · 29 phút" (with [time]), "còn 100+ bài"
  /// ([capped]: the count is a floor, no time).
  String leftTracks(int count, {Duration? time, bool capped = false}) {
    if (capped) return l10n.sleepTimerLeftTracksCapped(count);
    if (time == null) return l10n.sleepTimerLeftTracks(count);
    return l10n.sleepTimerLeftTracksDuration(
      count,
      durationWords(_ceilMinutes(time)),
    );
  }

  /// The end-of-album line of a run: the track count, or under repeat one
  /// "Đang lặp một bài · dừng sau bài này".
  String albumRunLine(AlbumRun run, {Duration? time}) => run.repeatsOne
      ? l10n.sleepTimerRepeatOneStops
      : leftTracks(run.tracks, time: time, capped: run.capped);

  /// The end-of-queue line: the track count (and time), or under repeat one
  /// "Đang lặp một bài" without a count; on the last entry the timer does stop
  /// after this song, so it says "· dừng sau bài này" ([queueStopsAfterThis]).
  String queueRunLine(
    ({int tracks, Duration? time}) queue, {
    required bool repeatsOne,
  }) => !repeatsOne
      ? leftTracks(queue.tracks, time: queue.time)
      : queueStopsAfterThis(queue, repeatsOne: repeatsOne)
      ? l10n.sleepTimerRepeatOneStops
      : l10n.sleepTimerRepeatingOne;

  // ---- running state ----

  static int _ceilMinutes(Duration d) => (d.inSeconds + 59) ~/ 60;

  String endOfLabel(SleepTimerMode mode) => switch (mode) {
    SleepTimerMode.endOfTrack => l10n.sleepTimerEndOfTrack,
    SleepTimerMode.endOfAlbum => l10n.sleepTimerEndOfAlbum,
    _ => l10n.sleepTimerEndOfQueue,
  };

  /// The end of the queue without a count (unknown, or repeat one is on):
  /// "Cuối hàng".
  String get queueEndFallback => l10n.sleepTimerTileQueue;

  /// What the pill or chip shows: "23:41", "3 bài", "Bài" / "Album", and
  /// for the end of the queue the songs left ("7 bài", the "after N songs"
  /// text) or [queueEndFallback]. [queue] is [queueEndShortProvider].
  String pillLabel(SleepTimerState s, {QueueEndShort? queue}) =>
      switch (s.mode) {
        SleepTimerMode.minutes => formatClock(s.remaining, roundUp: true),
        SleepTimerMode.tracks => l10n.sleepTimerTracksCount(s.tracksLeft),
        SleepTimerMode.endOfTrack => l10n.sleepTimerPillTrack,
        SleepTimerMode.endOfAlbum => l10n.sleepTimerPillAlbum,
        SleepTimerMode.endOfQueue =>
          queue?.left == null
              ? queueEndFallback
              : l10n.sleepTimerTracksCount(queue!.left!),
        null => '',
      };

  /// Every text [pillLabel] can take while this timer run lasts, so what
  /// shows it reserves room for the widest and keeps its width as the value
  /// counts down ("0:00:00" for a timer of an hour or more). For the end of
  /// the queue: the count with as many digits as the whole queue
  /// ([queueTotal], so it does not shrink as songs pass; digits are tabular,
  /// so all 9s are as wide as any number of that length) and
  /// [queueEndFallback], which repeat one switched on mid-run brings in.
  ReservedTexts reserved(SleepTimerState s, {int? queueTotal}) {
    switch (s.mode) {
      case SleepTimerMode.minutes:
        final longest = s.setLength > s.remaining ? s.setLength : s.remaining;
        if (longest >= const Duration(hours: 10)) {
          return const ReservedTexts(['00:00:00']);
        }
        return ReservedTexts([
          longest >= const Duration(hours: 1) ? '0:00:00' : '00:00',
        ]);
      case SleepTimerMode.tracks:
        return ReservedTexts([
          l10n.sleepTimerTracksCount(math.max(s.tracksAtStart, s.tracksLeft)),
        ]);
      case SleepTimerMode.endOfQueue:
        final digits = math.max(queueTotal ?? 0, 1).toString().length;
        return ReservedTexts([
          l10n.sleepTimerTracksCount(int.parse('9' * math.min(digits, 9))),
          queueEndFallback,
        ]);
      default:
        return ReservedTexts([pillLabel(s)]);
    }
  }

  /// Status of a running timer: "Ngủ sau 23:41" (seconds), or with
  /// [minutePrecision] "Ngủ sau 24 phút" (the node the screen reader reads).
  String statusText(SleepTimerState s, {bool minutePrecision = false}) {
    final left = minutePrecision
        ? durationWords(_ceilMinutes(s.remaining))
        : formatClock(s.remaining, roundUp: true);
    return switch (s.mode) {
      SleepTimerMode.minutes =>
        s.countingPaused
            ? l10n.sleepTimerStatusHeld(left)
            : l10n.sleepTimerStatusMinutes(left),
      SleepTimerMode.tracks => l10n.sleepTimerStatusTracks(s.tracksLeft),
      SleepTimerMode.endOfTrack => l10n.sleepTimerStatusEndTrack,
      SleepTimerMode.endOfAlbum => l10n.sleepTimerStatusEndAlbum,
      SleepTimerMode.endOfQueue => l10n.sleepTimerStatusEndQueue,
      null => '',
    };
  }

  /// "hết hàng đợi, còn 7 bài": the kind stays named, the count is added when
  /// known.
  String _withQueueLeft(String kind, QueueEndShort? queue) =>
      queue?.left == null
      ? kind
      : l10n.sleepTimerKindLeft(kind, leftTracks(queue!.left!));

  String _entryPart(
    SleepTimerState s,
    bool minutePrecision,
    QueueEndShort? queue,
  ) => switch (s.mode) {
    SleepTimerMode.minutes => l10n.sleepTimerLeftTime(
      minutePrecision
          ? durationWords(_ceilMinutes(s.remaining))
          : formatClock(s.remaining, roundUp: true),
    ),
    SleepTimerMode.tracks => l10n.sleepTimerLeftTracks(s.tracksLeft),
    SleepTimerMode.endOfTrack => l10n.sleepTimerEntryEndTrack,
    SleepTimerMode.endOfAlbum => l10n.sleepTimerEntryEndAlbum,
    SleepTimerMode.endOfQueue => _withQueueLeft(
      l10n.sleepTimerEntryEndQueue,
      queue,
    ),
    null => '',
  };

  /// Tooltip / label of an entry button: "Hẹn giờ ngủ" while off, else
  /// "Hẹn giờ ngủ: còn 23:41" (with [minutePrecision] "còn 24 phút"), plus
  /// "(tạm dừng đếm)" while the count is held.
  String entryLabel(
    SleepTimerState s, {
    bool minutePrecision = false,
    QueueEndShort? queue,
  }) {
    if (!s.active) return l10n.playbackSleepTimer;
    final text = l10n.sleepTimerEntryRunning(
      _entryPart(s, minutePrecision, queue),
    );
    return s.countingPaused ? '$text ${l10n.sleepTimerHeldSuffix}' : text;
  }

  /// Desktop tooltip of a running timer: "Hẹn giờ ngủ: Ngủ sau 23:41".
  String entryStatusTooltip(SleepTimerState s, {QueueEndShort? queue}) =>
      s.active
      ? l10n.sleepTimerEntryRunning(_withQueueLeft(statusText(s), queue))
      : l10n.playbackSleepTimer;

  /// Label of the ⋮ item: "Hẹn giờ ngủ · còn 23:41".
  String menuLabel(
    SleepTimerState s, {
    bool minutePrecision = false,
    QueueEndShort? queue,
  }) => s.active
      ? l10n.sleepTimerMenuRunning(_entryPart(s, minutePrecision, queue))
      : l10n.playbackSleepTimer;
}

/// The texts a running timer's short value reserves room for. It has value
/// equality, so a `select` returning it rebuilds only when the texts change.
class ReservedTexts {
  const ReservedTexts(this.texts);

  final List<String> texts;

  @override
  bool operator ==(Object other) =>
      other is ReservedTexts && listEquals(other.texts, texts);

  @override
  int get hashCode => Object.hashAll(texts);
}
