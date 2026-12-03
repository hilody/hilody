import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../playback/domain/seek_bar_options.dart';
import '../../../../playback/domain/seek_bar_style.dart';
import '../../../../playback/state/seek_bar_style_provider.dart';
import 'seek_bar_preview_card.dart';
import 'seek_bar_preview_clock.dart';
import 'seek_bar_style_labels.dart' show seekBarStyleTitle;

/// Opens the customise sheet of [style] (bottom sheet on the mobile shell,
/// side sheet on desktop), moved by the page's [clock].
Future<void> showSeekBarCustomiseSheet(
  BuildContext context, {
  required SeekBarStyle style,
  required SeekPreviewClock clock,
  FocusNode? returnFocus,
}) => showKAdaptiveSheet<void>(
  context,
  returnFocus: returnFocus,
  builder: (_) => SeekBarCustomiseSheet(style: style, clock: clock),
);

/// Options of one style group in a [KCustomiseSheetFrame]: its own preview
/// bar, one segmented row per option and a reset of that group only. A change
/// is written at once; the preview follows the stored value.
class SeekBarCustomiseSheet extends ConsumerWidget {
  const SeekBarCustomiseSheet({
    super.key,
    required this.style,
    required this.clock,
  });

  final SeekBarStyle style;
  final SeekPreviewClock clock;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final group = switch (style) {
      SeekBarStyle.squiggle => _squiggle(ref, l10n),
      SeekBarStyle.flat => _flat(ref, l10n),
      SeekBarStyle.bars ||
      SeekBarStyle.dots ||
      SeekBarStyle.line ||
      SeekBarStyle.mirror => _wave(ref, l10n),
    };
    return KCustomiseSheetFrame(
      title: l10n.settingsSeekBarCustomiseTitle(seekBarStyleTitle(l10n, style)),
      closeTooltip: l10n.settingsSeekBarCustomiseClose,
      onClose: () => Navigator.of(context).maybePop(),
      preview: SeekDemoBar(clock: clock, style: style),
      caption: group.caption,
      resetLabel: l10n.settingsSeekBarReset,
      resetEnabled: !group.isDefault,
      onReset: group.reset,
      children: group.rows,
    );
  }

  _Group _wave(WidgetRef ref, AppLocalizations l10n) {
    final o = ref.watch(
      seekStyleTuningProvider.select((t) => waveOptionsOf(t, style)),
    );
    final write = _writer(ref);
    return _Group(
      isDefault: o.isDefault,
      reset: _reset(ref),
      rows: [
        _row(l10n.settingsSeekBarRowDensity, o.density, {
          WaveDensity.loose: l10n.settingsSeekBarOptLoose,
          WaveDensity.mid: l10n.settingsSeekBarOptMid,
          WaveDensity.dense: l10n.settingsSeekBarOptDense,
        }, (v) => write('density', v)),
        _row(l10n.settingsSeekBarRowRest, o.rest, {
          WaveRest.dim: l10n.settingsSeekBarOptDim,
          WaveRest.outline: l10n.settingsSeekBarOptOutline,
          WaveRest.hidden: l10n.settingsSeekBarOptHidden,
        }, (v) => write('rest', v)),
        _row(l10n.settingsSeekBarRowFeedback, o.feedback, {
          WaveFeedback.jelly: l10n.settingsSeekBarOptJelly,
          WaveFeedback.lens: l10n.settingsSeekBarOptLens,
          WaveFeedback.off: l10n.settingsSeekBarOptOff,
        }, (v) => write('feedback', v)),
      ],
    );
  }

  _Group _squiggle(WidgetRef ref, AppLocalizations l10n) {
    final o = ref.watch(
      seekStyleTuningProvider.select((t) => squiggleOptionsOf(t, style)),
    );
    final write = _writer(ref);
    return _Group(
      isDefault: o.isDefault,
      reset: _reset(ref),
      // The music motion falls back to drift while a track has no waveform.
      caption: o.motion == SquiggleMotion.music
          ? l10n.settingsSeekBarDriftNote
          : null,
      rows: [
        _row(l10n.settingsSeekBarRowAmplitude, o.amplitude, {
          SquiggleAmplitude.low: l10n.settingsSeekBarOptLow,
          SquiggleAmplitude.mid: l10n.settingsSeekBarOptMid,
          SquiggleAmplitude.high: l10n.settingsSeekBarOptHigh,
        }, (v) => write('amplitude', v)),
        _row(l10n.settingsSeekBarRowWavelength, o.wavelength, {
          SquiggleWavelength.short: l10n.settingsSeekBarOptShort,
          SquiggleWavelength.mid: l10n.settingsSeekBarOptMid,
          SquiggleWavelength.long: l10n.settingsSeekBarOptLong,
        }, (v) => write('wavelength', v)),
        _row(l10n.settingsSeekBarRowMotion, o.motion, {
          SquiggleMotion.drift: l10n.settingsSeekBarOptDrift,
          SquiggleMotion.music: l10n.settingsSeekBarOptMusic,
          SquiggleMotion.still: l10n.settingsSeekBarOptStill,
        }, (v) => write('motion', v)),
        _thumbRow(l10n, o.thumb, (v) => write('thumb', v)),
      ],
    );
  }

  _Group _flat(WidgetRef ref, AppLocalizations l10n) {
    final o = ref.watch(
      seekStyleTuningProvider.select((t) => flatOptionsOf(t, style)),
    );
    final write = _writer(ref);
    return _Group(
      isDefault: o.isDefault,
      reset: _reset(ref),
      rows: [
        _row(l10n.settingsSeekBarRowThickness, o.thickness, {
          FlatThickness.thin: l10n.settingsSeekBarOptThin,
          FlatThickness.mid: l10n.settingsSeekBarOptMid,
          FlatThickness.thick: l10n.settingsSeekBarOptThick,
        }, (v) => write('thickness', v)),
        _thumbRow(l10n, o.thumb, (v) => write('thumb', v)),
        _row(l10n.settingsSeekBarRowEffect, o.effect, {
          FlatEffect.off: l10n.settingsSeekBarOptOff,
          FlatEffect.shine: l10n.settingsSeekBarOptShine,
          FlatEffect.comet: l10n.settingsSeekBarOptComet,
          FlatEffect.sparks: l10n.settingsSeekBarOptSparks,
        }, (v) => write('effect', v)),
      ],
    );
  }

  /// Writes one option of this style through `update`, so the state is read
  /// when the write happens.
  void Function(String key, Enum value) _writer(WidgetRef ref) =>
      (key, value) => ref
          .read(seekStyleTuningProvider.notifier)
          .update((t) => t.withValue(style.name, key, value.name));

  VoidCallback _reset(WidgetRef ref) =>
      () => ref
          .read(seekStyleTuningProvider.notifier)
          .update((t) => t.withoutStyle(style.name));

  Widget _thumbRow(
    AppLocalizations l10n,
    SeekThumb value,
    ValueChanged<SeekThumb> onChanged,
  ) => _row(l10n.settingsSeekBarRowThumb, value, {
    SeekThumb.bar: l10n.settingsSeekBarOptThumbBar,
    SeekThumb.dot: l10n.settingsSeekBarOptThumbDot,
    SeekThumb.none: l10n.settingsSeekBarOptThumbNone,
  }, onChanged);

  Widget _row<T>(
    String title,
    T value,
    Map<T, String> labels,
    ValueChanged<T> onChanged,
  ) => KSegmentedRow<T>(
    title: title,
    value: value,
    onChanged: onChanged,
    segments: [
      for (final e in labels.entries) KSegment<T>(value: e.key, label: e.value),
    ],
  );
}

/// The rows of one style group with what the frame needs around them.
class _Group {
  const _Group({
    required this.rows,
    required this.isDefault,
    required this.reset,
    this.caption,
  });

  final List<Widget> rows;
  final bool isDefault;
  final VoidCallback reset;
  final String? caption;
}
