import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../playback/domain/plugin_style_origin.dart';
import '../../../../playback/domain/seek_bar_options.dart';
import '../../../../playback/domain/seek_bar_style.dart';
import '../../../../playback/domain/seek_style_tuning.dart';
import '../../../../playback/state/seek_bar_style_provider.dart';

/// The parameter rows of one built-in style, each a [KSegmentedRow] over the
/// stored tuning. A row that differs from the style's origin gets its own
/// "back to default (value)" button; [write] and [reset] change one key.
///
/// [SeekStyleRows.plugin] builds the rows of a plugin style instead: its
/// origin is what the plugin declares, a row the plugin fixes is a locked
/// row with its reason, and the reset button says "Về gốc plugin".
class SeekStyleRows {
  SeekStyleRows({
    required this.l10n,
    required this.style,
    required this.tuning,
    required this.write,
    required this.reset,
  }) : plugin = null,
       installId = null,
       _origin = seekOriginOf(style.name) ?? const {},
       _changed = tuning
           .changedKeys(style.name, seekOriginOf(style.name) ?? const {})
           .toSet();

  SeekStyleRows.plugin({
    required this.l10n,
    required PluginStyleOrigin this.plugin,
    required String this.installId,
    required this.tuning,
    required this.write,
    required this.reset,
  }) : style = plugin.base,
       _origin = plugin.values,
       _changed = plugin.changedKeys(tuning, installId).toSet();

  final AppLocalizations l10n;

  /// The built-in style, or the base of the plugin.
  final SeekBarStyle style;
  final SeekStyleTuning tuning;
  final PluginStyleOrigin? plugin;
  final String? installId;
  final void Function(String key, Enum value) write;
  final void Function(String key) reset;

  final Map<String, String> _origin;
  final Set<String> _changed;

  /// Whether the style differs from its origin in any row.
  bool get isChanged => _changed.isNotEmpty;

  WaveSeekOptions get _waveOptions =>
      plugin?.waveOptions(tuning, installId!) ?? waveOptionsOf(tuning, style);
  SquiggleSeekOptions get _squiggleOptions =>
      plugin?.squiggleOptions(tuning, installId!) ??
      squiggleOptionsOf(tuning, style);
  FlatSeekOptions get _flatOptions =>
      plugin?.flatOptions(tuning, installId!) ?? flatOptionsOf(tuning, style);

  List<Widget> build() => switch (style) {
    SeekBarStyle.bars ||
    SeekBarStyle.dots ||
    SeekBarStyle.line ||
    SeekBarStyle.mirror => _wave(),
    SeekBarStyle.squiggle => _squiggle(),
    SeekBarStyle.flat => _flat(),
  };

  List<Widget> _wave() {
    final o = _waveOptions;
    return [
      _row('density', l10n.settingsSeekBarRowDensity, o.density, {
        WaveDensity.loose: l10n.settingsSeekBarOptLoose,
        WaveDensity.mid: l10n.settingsSeekBarOptMid,
        WaveDensity.dense: l10n.settingsSeekBarOptDense,
      }),
      _row('rest', l10n.settingsSeekBarRowRest, o.rest, {
        WaveRest.dim: l10n.settingsSeekBarOptDim,
        WaveRest.outline: l10n.settingsSeekBarOptOutline,
        WaveRest.hidden: l10n.settingsSeekBarOptHidden,
      }),
      _row('feedback', l10n.settingsSeekBarRowFeedback, o.feedback, {
        WaveFeedback.jelly: l10n.settingsSeekBarOptJelly,
        WaveFeedback.lens: l10n.settingsSeekBarOptLens,
        WaveFeedback.off: l10n.settingsSeekBarOptOff,
      }),
    ];
  }

  List<Widget> _squiggle() {
    final o = _squiggleOptions;
    return [
      _row('amplitude', l10n.settingsSeekBarRowAmplitude, o.amplitude, {
        SquiggleAmplitude.low: l10n.settingsSeekBarOptLow,
        SquiggleAmplitude.mid: l10n.settingsSeekBarOptMid,
        SquiggleAmplitude.high: l10n.settingsSeekBarOptHigh,
      }),
      _row('wavelength', l10n.settingsSeekBarRowWavelength, o.wavelength, {
        SquiggleWavelength.short: l10n.settingsSeekBarOptShort,
        SquiggleWavelength.mid: l10n.settingsSeekBarOptMid,
        SquiggleWavelength.long: l10n.settingsSeekBarOptLong,
      }),
      _row(
        'motion',
        l10n.settingsSeekBarRowMotion,
        o.motion,
        {
          SquiggleMotion.drift: l10n.settingsSeekBarOptDrift,
          SquiggleMotion.music: l10n.settingsSeekBarOptMusic,
          SquiggleMotion.still: l10n.settingsSeekBarOptStill,
        },
        // Following the music falls back to drift while a track has no
        // waveform.
        description: o.motion == SquiggleMotion.music
            ? l10n.settingsSeekBarDriftNote
            : null,
      ),
      _thumb(o.thumb),
    ];
  }

  List<Widget> _flat() {
    final o = _flatOptions;
    return [
      _row('thickness', l10n.settingsSeekBarRowThickness, o.thickness, {
        FlatThickness.thin: l10n.settingsSeekBarOptThin,
        FlatThickness.mid: l10n.settingsSeekBarOptMid,
        FlatThickness.thick: l10n.settingsSeekBarOptThick,
      }),
      _row('stroke', l10n.settingsSeekBarRowStroke, o.stroke, {
        FlatStroke.solid: l10n.settingsSeekBarOptSolid,
        FlatStroke.dots: l10n.settingsSeekBarOptDots,
        FlatStroke.dashes: l10n.settingsSeekBarOptDashes,
      }),
      _thumb(o.thumb),
      _row('effect', l10n.settingsSeekBarRowEffect, o.effect, {
        FlatEffect.off: l10n.settingsSeekBarOptOff,
        FlatEffect.shine: l10n.settingsSeekBarOptShine,
        FlatEffect.comet: l10n.settingsSeekBarOptComet,
        FlatEffect.sparks: l10n.settingsSeekBarOptSparks,
      }),
    ];
  }

  Widget _thumb(SeekThumb value) =>
      _row('thumb', l10n.settingsSeekBarRowThumb, value, {
        SeekThumb.bar: l10n.settingsSeekBarOptThumbBar,
        SeekThumb.dot: l10n.settingsSeekBarOptThumbDot,
        SeekThumb.none: l10n.settingsSeekBarOptThumbNone,
      });

  Widget _row<T extends Enum>(
    String key,
    String title,
    T value,
    Map<T, String> labels, {
    String? description,
  }) {
    final reason = plugin?.reasons[key];
    if (reason != null) {
      return KSegmentedRow<T>(
        title: title,
        value: value,
        onChanged: (_) {},
        segments: [
          for (final e in labels.entries)
            KSegment<T>(value: e.key, label: e.value),
        ],
        locked: KLockedValue(
          label: switch (reason) {
            LockReason.pluginEffects => l10n.settingsSeekBarLockedOff,
            LockReason.imageThumb => l10n.settingsSeekBarLockedImage,
            LockReason.lottieThumb => l10n.settingsSeekBarLockedLottie,
          },
          reason: switch (reason) {
            LockReason.pluginEffects =>
              key == 'feedback'
                  ? l10n.settingsSeekBarLockedWaveEffect
                  : l10n.settingsSeekBarLockedFlatEffect,
            LockReason.imageThumb => l10n.settingsSeekBarLockedImageReason,
            LockReason.lottieThumb => l10n.settingsSeekBarLockedLottieReason,
          },
        ),
      );
    }
    final changed = _changed.contains(key);
    // The label of the origin value; its raw name if it is not listed.
    final originLabel =
        labels.entries
            .where((e) => e.key.name == _origin[key])
            .map((e) => e.value)
            .firstOrNull ??
        _origin[key] ??
        '';
    return KSegmentedRow<T>(
      title: title,
      value: value,
      description: description,
      onChanged: (v) => write(key, v),
      resetLabel: !changed
          ? null
          : plugin == null
          ? l10n.settingsSeekBarRowReset(originLabel)
          : l10n.settingsSeekBarRowResetPlugin(originLabel),
      onReset: changed ? () => reset(key) : null,
      segments: [
        for (final e in labels.entries)
          KSegment<T>(value: e.key, label: e.value),
      ],
    );
  }
}
