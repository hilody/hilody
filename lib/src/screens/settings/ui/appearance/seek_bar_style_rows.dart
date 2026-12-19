import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../playback/domain/seek_bar_options.dart';
import '../../../../playback/domain/seek_bar_style.dart';
import '../../../../playback/domain/seek_style_tuning.dart';
import '../../../../playback/domain/skin_style_origin.dart';
import '../../../../playback/state/seek_bar_style_provider.dart';

/// The parameter rows of one built-in style, each a [KSegmentedRow] over the
/// stored tuning; [write] changes one key. Resetting is the sheet header's one
/// ↺, never a row's.
///
/// [SeekStyleRows.skin] builds the rows of a skin style instead: its origin is
/// what the skin declares and a row the skin fixes is a locked row with its
/// reason.
class SeekStyleRows {
  SeekStyleRows({
    required this.l10n,
    required this.style,
    required this.tuning,
    required this.write,
  }) : skinOrigin = null,
       installId = null,
       _changed = tuning
           .changedKeys(style.name, seekOriginOf(style.name) ?? const {})
           .toSet();

  SeekStyleRows.skin({
    required this.l10n,
    required SkinStyleOrigin this.skinOrigin,
    required String this.installId,
    required this.tuning,
    required this.write,
  }) : style = skinOrigin.base,
       _changed = skinOrigin.changedKeys(tuning, installId).toSet();

  final AppLocalizations l10n;

  /// The built-in style, or the base of the skin.
  final SeekBarStyle style;
  final SeekStyleTuning tuning;
  final SkinStyleOrigin? skinOrigin;
  final String? installId;
  final void Function(String key, Enum value) write;

  final Set<String> _changed;

  /// Whether the style differs from its origin in any row.
  bool get isChanged => _changed.isNotEmpty;

  WaveSeekOptions get _waveOptions =>
      skinOrigin?.waveOptions(tuning, installId!) ??
      waveOptionsOf(tuning, style);
  SquiggleSeekOptions get _squiggleOptions =>
      skinOrigin?.squiggleOptions(tuning, installId!) ??
      squiggleOptionsOf(tuning, style);
  StrandsSeekOptions get _strandsOptions =>
      skinOrigin?.strandsOptions(tuning, installId!) ??
      strandsOptionsOf(tuning, style);
  FlatSeekOptions get _flatOptions =>
      skinOrigin?.flatOptions(tuning, installId!) ??
      flatOptionsOf(tuning, style);

  List<Widget> build() => switch (style) {
    SeekBarStyle.bars ||
    SeekBarStyle.dots ||
    SeekBarStyle.line ||
    SeekBarStyle.mirror => _wave(),
    SeekBarStyle.squiggle => _squiggle(),
    SeekBarStyle.strands => _strands(),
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

  List<Widget> _strands() {
    final o = _strandsOptions;
    return [
      _row('count', l10n.settingsSeekBarRowStrandCount, o.count, {
        StrandsCount.two: l10n.settingsSeekBarOptStrandsTwo,
        StrandsCount.three: l10n.settingsSeekBarOptStrandsThree,
        StrandsCount.four: l10n.settingsSeekBarOptStrandsFour,
      }),
      _row('amplitude', l10n.settingsSeekBarRowAmplitude, o.amplitude, {
        SquiggleAmplitude.low: l10n.settingsSeekBarOptLow,
        SquiggleAmplitude.mid: l10n.settingsSeekBarOptMid,
        SquiggleAmplitude.high: l10n.settingsSeekBarOptHigh,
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
    final reason = skinOrigin?.reasons[key];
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
            LockReason.skinEffects => l10n.settingsSeekBarLockedOff,
            LockReason.imageThumb => l10n.skinsSeekBarLockedImage,
            LockReason.lottieThumb => l10n.skinsSeekBarLockedLottie,
          },
          reason: switch (reason) {
            LockReason.skinEffects =>
              key == 'feedback'
                  ? l10n.skinsSeekBarLockedWaveEffect
                  : l10n.skinsSeekBarLockedFlatEffect,
            LockReason.imageThumb => l10n.skinsSeekBarLockedImageReason,
            LockReason.lottieThumb => l10n.skinsSeekBarLockedLottieReason,
          },
        ),
      );
    }
    return KSegmentedRow<T>(
      title: title,
      value: value,
      description: description,
      onChanged: (v) => write(key, v),
      segments: [
        for (final e in labels.entries)
          KSegment<T>(value: e.key, label: e.value),
      ],
    );
  }
}
