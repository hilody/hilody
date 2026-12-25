import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart' show ColorScheme;

import '../../plugins/domain/package/seekbar_spec.dart' as spec;
import '../domain/seek_paint.dart';
import '../domain/seek_style_draw.dart';
import '../state/seek_skin_providers.dart';
import 'seek_bar_look.dart';
import 'seek_skin_mapping.dart';

/// How a plugin with own colours fills its track: its own `track.color`
/// (wave kinds `solid | grad | height`, flat `solid | grad`; the squiggle has
/// none and is solid).
SeekPaintMode ownFillModeOf(spec.SeekbarSpec seekbar) =>
    switch (seekbar.track) {
      spec.WaveTrack(:final color) => switch (color) {
        spec.WaveColor.solid => SeekPaintMode.solid,
        spec.WaveColor.grad => SeekPaintMode.gradient,
        spec.WaveColor.height => SeekPaintMode.height,
      },
      spec.FlatTrack(:final color) => switch (color) {
        spec.FlatColor.solid => SeekPaintMode.solid,
        spec.FlatColor.grad => SeekPaintMode.gradient,
      },
      spec.SquigTrack() || spec.SceneTrack() => SeekPaintMode.solid,
      spec.StrandsTrack(:final color) => switch (color) {
        spec.StrandsColor.solid => SeekPaintMode.solid,
        spec.StrandsColor.grad => SeekPaintMode.gradient,
        spec.StrandsColor.perStrand => SeekPaintMode.height,
      },
    };

/// A [SeekStyleDraw] turned into hilody_ui looks and, for a plugin, a skin:
/// the colours (own / mine / page), the fill and the glow.
///
/// Without own colours (a built-in style, "Màu của tôi", or a plugin whose
/// colours are roles only) the fill is the page's Kiểu tô, never the plugin's
/// `track.color`.
class SeekStyleRender {
  SeekStyleRender._(this._paint, this.colours, this.skin);

  final SeekPaint _paint;

  /// The colours of the track looks; null follows the theme (built-in style
  /// with every box on the app colour).
  final KSeekColors? colours;

  /// The plugin's skin with its resolved colours; null for a built-in style.
  final KSeekSkinStyle? skin;

  double get _glow => skin?.skin.glowSigma ?? 0;

  KWaveLook wave(SeekStyleDraw draw) =>
      waveLookOf(draw.wave, _paint, colours, glowSigma: _glow);

  KSquiggleLook squiggle(SeekStyleDraw draw, {bool asFallback = false}) =>
      squiggleLookOf(
        draw.squiggle,
        _paint,
        colours,
        asFallback: asFallback,
        glowSigma: _glow,
      );

  KStrandsLook strands(SeekStyleDraw draw, {bool asFallback = false}) {
    final specSeekbar = draw.skin?.spec;
    final track = specSeekbar?.track;
    final pinch =
        (track is spec.StrandsTrack && track.pinch) ||
        (specSeekbar?.thumb != null);
    return strandsLookOf(
      draw.strands,
      _paint,
      colours,
      asFallback: asFallback,
      pinch: pinch,
      glowSigma: _glow,
    );
  }

  KFlatLook flat(SeekStyleDraw draw) =>
      flatLookOf(draw.flat, _paint, colours, glowSigma: _glow);
}

/// Renders [draw] with the page colours [paint] against [scheme]. [decoded]
/// is the plugin's skin provider value: its images are used only while it
/// holds a settled value, otherwise the skin has none ([skinBaseOf]). When a
/// caller already owns a [DecodedSkin] directly (e.g. off-screen preview
/// capture), it may pass [decodedSkin] instead of wrapping in [AsyncValue].
SeekStyleRender renderSeekStyle(
  SeekStyleDraw draw, {
  required SeekPaint paint,
  required ColorScheme scheme,
  AsyncValue<DecodedSkin>? decoded,
  DecodedSkin? decodedSkin,
}) {
  final page = seekColoursOf(paint, scheme);
  final seekbar = draw.skin?.spec;
  if (seekbar == null) {
    return SeekStyleRender._(paint, page, null);
  }
  // A decode that threw counts as settled with no images: a scene then draws
  // the flat line instead of waiting for ever.
  final settled = decoded == null || decoded.isLoading ? null : decoded;
  final images =
      decodedSkin ??
      (settled == null
          ? null
          : settled.hasError
          ? DecodedSkin()
          : settled.value);
  final skin = images == null ? skinBaseOf(seekbar) : skinOf(seekbar, images);
  final resolved = resolveSkinColours(
    skin,
    scheme,
    page ?? KSeekColors(a: scheme.primary, b: scheme.tertiary),
    source: skinColourSourceOf(draw.source),
  );
  final own = draw.source == SeekColourSource.plugin;
  return SeekStyleRender._(
    own ? paint.copyWith(mode: ownFillModeOf(seekbar)) : paint,
    resolved.track,
    KSeekSkinStyle(skin: skin, colours: resolved),
  );
}
