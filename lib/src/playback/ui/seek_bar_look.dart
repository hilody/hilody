import 'package:material_ui/material_ui.dart' show Color, ColorScheme;
import 'package:hilody_ui/hilody_ui.dart';

import '../domain/seek_bar_options.dart';
import '../domain/seek_bar_style.dart';
import '../domain/seek_paint.dart';

/// The shape the waveform bar draws for [style]; null for the styles that
/// have a bar of their own (squiggle, flat).
KSeekKind? seekKindOf(SeekBarStyle style) => switch (style) {
  SeekBarStyle.bars => KSeekKind.bars,
  SeekBarStyle.dots => KSeekKind.dots,
  SeekBarStyle.line => KSeekKind.line,
  SeekBarStyle.mirror => KSeekKind.mirror,
  SeekBarStyle.squiggle || SeekBarStyle.strands || SeekBarStyle.flat => null,
};

/// The colours of the looks, or null when every box in use follows the app
/// (painters then read the scheme themselves, so the default output is
/// unchanged).
///
/// The app colour of a box depends on the mode: Màu and Đầu are `primary`,
/// Cuối is `tertiary`; in height mode Thấp (box A) is `tertiary` and Cao
/// (box B) is `primary`. A picked colour is toned for the scheme's
/// brightness. The result is in painter slots: [KSeekColors.a] is the
/// painters' `primary` slot, [KSeekColors.b] the `tertiary` slot, and the
/// height painter blends `b` (low bars) to `a` (tall bars), so height swaps
/// the boxes.
KSeekColors? seekColoursOf(SeekPaint paint, ColorScheme scheme) {
  final solid = paint.mode == SeekPaintMode.solid;
  if (paint.a is SeekBoxApp && (solid || paint.b is SeekBoxApp)) return null;
  final height = paint.mode == SeekPaintMode.height;
  final boxA = seekBoxColourOf(paint, boxB: false, scheme: scheme);
  if (solid) return KSeekColors(a: boxA, b: boxA);
  final boxB = seekBoxColourOf(paint, boxB: true, scheme: scheme);
  return height ? KSeekColors(a: boxB, b: boxA) : KSeekColors(a: boxA, b: boxB);
}

/// The app colour of one box of [mode]: the colour the box shows while it
/// follows the app. Box A is `primary` (Màu, Đầu) except in height mode where
/// it is `tertiary` (Thấp); box B is the other one.
Color seekAppColourOf(
  SeekPaintMode mode, {
  required bool boxB,
  required ColorScheme scheme,
}) {
  final aIsPrimary = mode != SeekPaintMode.height;
  return aIsPrimary != boxB ? scheme.primary : scheme.tertiary;
}

/// The colour box A or B of [paint] is drawn with: its app colour, or the
/// picked colour toned for the brightness of [scheme].
Color seekBoxColourOf(
  SeekPaint paint, {
  required bool boxB,
  required ColorScheme scheme,
}) => switch (boxB ? paint.b : paint.a) {
  SeekBoxApp() => seekAppColourOf(paint.mode, boxB: boxB, scheme: scheme),
  SeekBoxCustom(:final argb) => seekToneOf(Color(argb), scheme.brightness),
};

/// The look of the wave kinds from their stored options and colours.
KWaveLook waveLookOf(
  WaveSeekOptions options,
  SeekPaint paint,
  KSeekColors? colors, {
  double glowSigma = 0,
}) => KWaveLook(
  density: switch (options.density) {
    WaveDensity.loose => KWaveDensity.loose,
    WaveDensity.mid => KWaveDensity.mid,
    WaveDensity.dense => KWaveDensity.dense,
  },
  played: switch (paint.mode) {
    SeekPaintMode.solid => KWavePlayed.single,
    SeekPaintMode.gradient => KWavePlayed.gradient,
    SeekPaintMode.height => KWavePlayed.height,
  },
  rest: switch (options.rest) {
    WaveRest.dim => KWaveRest.dim,
    WaveRest.outline => KWaveRest.outline,
    WaveRest.hidden => KWaveRest.hidden,
  },
  feedback: switch (options.feedback) {
    WaveFeedback.jelly => KSeekFeedback.jelly,
    WaveFeedback.lens => KSeekFeedback.lens,
    WaveFeedback.off => KSeekFeedback.off,
  },
  colors: colors,
  glowSigma: glowSigma,
);

/// The look of the squiggle from its stored options. As the ★ fallback (no
/// waveform to follow) `music` motion drifts: [asFallback].
KSquiggleLook squiggleLookOf(
  SquiggleSeekOptions options,
  SeekPaint paint,
  KSeekColors? colors, {
  bool asFallback = false,
  double glowSigma = 0,
}) => KSquiggleLook(
  amplitude: switch (options.amplitude) {
    SquiggleAmplitude.low => KSquiggleAmplitude.low,
    SquiggleAmplitude.mid => KSquiggleAmplitude.mid,
    SquiggleAmplitude.high => KSquiggleAmplitude.high,
  },
  wavelength: switch (options.wavelength) {
    SquiggleWavelength.short => KSquiggleWavelength.short,
    SquiggleWavelength.mid => KSquiggleWavelength.mid,
    SquiggleWavelength.long => KSquiggleWavelength.long,
  },
  motion: switch (options.motion) {
    SquiggleMotion.drift => KSquiggleMotion.drift,
    SquiggleMotion.music =>
      asFallback ? KSquiggleMotion.drift : KSquiggleMotion.music,
    SquiggleMotion.still => KSquiggleMotion.still,
  },
  thumb: _thumbOf(options.thumb),
  colors: colors,
  glowSigma: glowSigma,
  // The squiggle has no height to follow: height draws as a gradient.
  gradient: paint.mode != SeekPaintMode.solid,
);

/// The look of the multi-strand sine wave bar from its stored options. As the
/// ★ fallback (no waveform to follow) `music` motion drifts: [asFallback].
/// [SeekPaintMode.height] blends across strands ([KStrandsFill.perStrand]).
KStrandsLook strandsLookOf(
  StrandsSeekOptions options,
  SeekPaint paint,
  KSeekColors? colors, {
  bool asFallback = false,
  bool pinch = false,
  double glowSigma = 0,
}) => KStrandsLook(
  count: switch (options.count) {
    StrandsCount.two => KStrandsCount.two,
    StrandsCount.three => KStrandsCount.three,
    StrandsCount.four => KStrandsCount.four,
  },
  amplitude: switch (options.amplitude) {
    SquiggleAmplitude.low => KStrandsAmplitude.low,
    SquiggleAmplitude.mid => KStrandsAmplitude.mid,
    SquiggleAmplitude.high => KStrandsAmplitude.high,
  },
  motion: switch (options.motion) {
    SquiggleMotion.drift => KSquiggleMotion.drift,
    SquiggleMotion.music =>
      asFallback ? KSquiggleMotion.drift : KSquiggleMotion.music,
    SquiggleMotion.still => KSquiggleMotion.still,
  },
  thumb: _thumbOf(options.thumb),
  pinch: pinch,
  fill: switch (paint.mode) {
    SeekPaintMode.solid => KStrandsFill.solid,
    SeekPaintMode.gradient => KStrandsFill.gradient,
    SeekPaintMode.height => KStrandsFill.perStrand,
  },
  colors: colors,
  glowSigma: glowSigma,
);

/// The look of the flat bar from its stored options and colours.
KFlatLook flatLookOf(
  FlatSeekOptions options,
  SeekPaint paint,
  KSeekColors? colors, {
  double glowSigma = 0,
}) => KFlatLook(
  thickness: switch (options.thickness) {
    FlatThickness.thin => KFlatThickness.thin,
    FlatThickness.mid => KFlatThickness.mid,
    FlatThickness.thick => KFlatThickness.thick,
  },
  stroke: switch (options.stroke) {
    FlatStroke.solid => KFlatStroke.solid,
    FlatStroke.dots => KFlatStroke.dots,
    FlatStroke.dashes => KFlatStroke.dashes,
  },
  thumb: _thumbOf(options.thumb),
  // The flat bar has no height to follow either.
  played: paint.mode == SeekPaintMode.solid
      ? KFlatPlayed.single
      : KFlatPlayed.gradient,
  effect: switch (options.effect) {
    FlatEffect.off => KFlatEffect.off,
    FlatEffect.shine => KFlatEffect.shine,
    FlatEffect.comet => KFlatEffect.comet,
    FlatEffect.sparks => KFlatEffect.sparks,
  },
  colors: colors,
  glowSigma: glowSigma,
);

KSeekThumb _thumbOf(SeekThumb thumb) => switch (thumb) {
  SeekThumb.bar => KSeekThumb.bar,
  SeekThumb.dot => KSeekThumb.dot,
  SeekThumb.none => KSeekThumb.none,
};
