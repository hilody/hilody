import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/sleep_estimates.dart';
import '../../state/sleep_timer_provider.dart';
import 'sleep_timer_clock_builder.dart';
import 'sleep_timer_draft.dart';
import 'sleep_timer_focus.dart';
import 'sleep_timer_number_field.dart';
import 'sleep_timer_parts.dart';
import 'sleep_timer_preset_chips.dart';
import 'sleep_timer_texts.dart';

/// Second screen: minutes, a clock time or a number of tracks, set by the
/// buttons, the number, the ruler or a chip, then started with "Bắt đầu" (or
/// Enter).
class SleepTimerCustomView extends ConsumerWidget {
  const SleepTimerCustomView({
    super.key,
    required this.draft,
    required this.focus,
    required this.onDraft,
    required this.onBack,
    required this.onRunning,
    required this.onStart,
    required this.onCancel,
  });

  final SleepTimerDraft draft;
  final SleepTimerFocus focus;
  final ValueChanged<SleepTimerDraft> onDraft;
  final VoidCallback onBack;
  final VoidCallback onRunning;
  final VoidCallback onStart;
  final VoidCallback onCancel;

  bool get _tracks => draft.kind == SleepTimerKind.tracks;
  bool get _at => draft.kind == SleepTimerKind.at;

  /// One step; a button that turns off by it hands focus to its pair.
  void _step(int direction, DateTime now) {
    final next = _at
        ? draft.steppedClock(now, direction)
        : draft.stepped(direction);
    onDraft(next);
    final down = _at ? next.canStepClock(now, -1) : next.canStepDown;
    final up = _at ? next.canStepClock(now, 1) : next.canStepUp;
    if (!down && focus.customMinus.hasFocus) {
      focus.customPlus.requestFocus();
    } else if (!up && focus.customPlus.hasFocus) {
      focus.customMinus.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final texts = SleepTimerTexts.of(context);
    final l10n = texts.l10n;
    final running = ref.watch(sleepTimerProvider.select((s) => s.active));
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.only(top: desktop ? KSpace.x2 : 0),
          child: KSheetBackHeader(
            title: l10n.sleepTimerCustomTitle,
            onBack: onBack,
            hasDraft: true,
            backTooltip: l10n.tooltipBack,
            actions: [
              if (running) Flexible(child: _RunningChip(onTap: onRunning)),
            ],
          ),
        ),
        SleepTimerClockBuilder(
          clock: ref.watch(sleepTimerWallClockProvider),
          builder: _body,
        ),
      ],
    );
  }

  Widget _body(BuildContext context, DateTime now) {
    final texts = SleepTimerTexts.of(context);
    final l10n = texts.l10n;
    final range = draft.range;
    final minute = _at ? draft.clockMinute(now) : 0;
    final tooFar = _at && draft.tooFar(now);
    final clockRange = draft.clockRulerRange(now);
    final clockPresets = draft.clockPresets(now);
    final canDown = _at ? draft.canStepClock(now, -1) : draft.canStepDown;
    final canUp = _at ? draft.canStepClock(now, 1) : draft.canStepUp;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        KSpace.x4,
        KSpace.x2,
        KSpace.x4,
        KSpace.x2,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KSegmented<SleepTimerKind>(
            semanticLabel: l10n.sleepTimerKindLabel,
            value: draft.kind,
            segments: [
              KSegment(
                value: SleepTimerKind.minutes,
                label: l10n.sleepTimerKindMinutes,
              ),
              KSegment(value: SleepTimerKind.at, label: l10n.sleepTimerKindAt),
              KSegment(
                value: SleepTimerKind.tracks,
                label: l10n.sleepTimerKindTracks,
              ),
            ],
            onChanged: (kind) => onDraft(draft.withKind(kind, now)),
          ),
          const SizedBox(height: KSpace.x3),
          Row(
            children: [
              KStepButton(
                icon: KIcons.remove,
                focusNode: focus.customMinus,
                semanticLabel: _tracks
                    ? l10n.sleepTimerRemoveTrack
                    : l10n.sleepTimerRemoveMinutes(sleepMinutesRange.step),
                onPressed: canDown ? () => _step(-1, now) : null,
              ),
              Expanded(
                child: _at
                    ? SleepTimerNumberField.clock(
                        value: minute,
                        focusNode: focus.number,
                        semanticsLabel: l10n.sleepTimerFieldAt,
                        unfinished: draft.unfinished,
                        onChanged: (v) => onDraft(draft.withClock(v)),
                        onUnfinished: (v) =>
                            onDraft(draft.withClock(v, unfinished: true)),
                        onSubmit: onStart,
                      )
                    : SleepTimerNumberField(
                        value: draft.value,
                        range: range,
                        focusNode: focus.number,
                        semanticsLabel: _tracks
                            ? l10n.sleepTimerKindTracks
                            : l10n.sleepTimerFieldMinutes,
                        onChanged: (v) => onDraft(draft.withValue(v)),
                        onSubmit: onStart,
                      ),
              ),
              KStepButton(
                icon: KIcons.add,
                focusNode: focus.customPlus,
                semanticLabel: _tracks
                    ? l10n.sleepTimerAddTrack
                    : l10n.sleepTimerAddMinutes(sleepMinutesRange.step),
                onPressed: canUp ? () => _step(1, now) : null,
              ),
            ],
          ),
          // Touch shells: room for the caret of the number above, so it never
          // reaches the unit.
          if (FormFactor.of(context) != FormFactor.desktop)
            const SizedBox(height: KSpace.x1),
          Text(
            _at
                ? (draft.moment(now).day == now.day
                      ? l10n.sleepTimerToday
                      : l10n.sleepTimerTomorrow)
                : _tracks
                ? texts.unitTracks(draft.value)
                : texts.unitMinutes(draft.value),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: KSpace.x2),
          KRuler(
            min: _at ? clockRange.min : range.min,
            max: _at ? clockRange.max : range.rulerMax,
            value: _at ? draft.clockRulerValue(now) : draft.rulerValue,
            majorEvery: _at ? 5 : range.rulerMajorEvery,
            labelEvery: _at ? 15 : range.rulerLabelEvery,
            semanticLabel: _at
                ? l10n.sleepTimerFieldAt
                : _tracks
                ? l10n.sleepTimerKindTracks
                : l10n.sleepTimerFieldMinutes,
            valueLabel: (v) => _at
                ? formatClockMinute(v % 1440)
                : _tracks
                ? l10n.sleepTimerTracksCount(v)
                : texts.durationWords(v),
            tickLabel: _at
                ? (v) => formatClockMinute(v % 1440)
                : _tracks
                ? null
                : (v) => _rulerTick(texts, v),
            onChanged: (v) =>
                onDraft(_at ? draft.withClock(v) : draft.withValue(v)),
            onSubmit: onStart,
          ),
          const SizedBox(height: KSpace.x2),
          Center(
            child: _at
                ? KPill(
                    icon: KIcons.sleepAt,
                    error: tooFar,
                    label: tooFar
                        ? texts.tooFar(now)
                        : texts.timeLeftUntil(now, draft.moment(now)),
                  )
                : _tracks
                ? KPill(
                    icon: KIcons.songs,
                    label: texts.stopsAfterTracks(draft.tracks),
                  )
                : KPill(
                    icon: KIcons.sleepAt,
                    label: texts.stopsAt(now, draft.minutes),
                  ),
          ),
          const SizedBox(height: KSpace.x3),
          SleepTimerPresetChips(
            // A new row per kind: it opens scrolled to its chosen chip.
            key: ValueKey(draft.kind),
            presets: _at ? clockPresets : range.presets,
            selected: _at
                ? (clockPresets.contains(minute) ? minute : null)
                : draft.matchingPreset,
            label: (p) => _at
                ? formatClockMinute(p)
                : _tracks
                ? '$p'
                : texts.chipLabel(p),
            tooltip: (p) => _at
                ? formatClockMinute(p)
                : _tracks
                ? l10n.sleepTimerTracksCount(p)
                : texts.durationWords(p),
            onSelected: (p) =>
                onDraft(_at ? draft.withClock(p) : draft.withValue(p)),
          ),
          SleepTimerFooter(
            children: [
              KModalButton(
                label: l10n.sleepTimerCancel,
                emphasis: KModalEmphasis.text,
                onPressed: onCancel,
              ),
              KModalButton(
                label: l10n.sleepTimerStart,
                onPressed: tooFar || draft.unfinished ? null : onStart,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Ruler number of a minute: "45", "1 giờ", "1:15".
String _rulerTick(SleepTimerTexts texts, int minutes) {
  if (minutes < 60) return '$minutes';
  if (minutes % 60 == 0) return texts.l10n.sleepTimerHours(minutes ~/ 60);
  // reuse-ok: clock-text: ruler tick label (hours:minutes), not a duration clock
  return '${minutes ~/ 60}:${(minutes % 60).toString().padLeft(2, '0')}';
}

/// "Đang chạy · 23:41": back to the running screen. Its own consumer, so only
/// the chip follows the seconds.
class _RunningChip extends ConsumerWidget {
  const _RunningChip({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final texts = SleepTimerTexts.of(context);
    final state = ref.watch(sleepTimerProvider);
    final queue = ref.watch(queueEndShortProvider);
    return KChip(
      icon: const Icon(KIcons.sleepTimerActive),
      label: Text(
        texts.l10n.sleepTimerRunningWith(texts.pillLabel(state, queue: queue)),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: onTap,
    );
  }
}
