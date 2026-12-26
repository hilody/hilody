import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart' show Color, Offset, Size;

import '../../plugins/domain/package/seekbar_spec.dart' as spec;
import '../domain/seek_style_draw.dart';
import '../state/seek_skin_providers.dart';

// The plugin format knows `SeekbarSpec` and the decoded images; hilody_ui
// knows only `KSeekSkin`. This file is the one place that maps one to the
// other, so hilody_ui never learns the plugin format.

KSkinColor? _colourOf(spec.SkinColor? c) => switch (c) {
  null => null,
  spec.SkinRoleColor(:final role) => KSkinRoleColor(switch (role) {
    spec.SkinRole.primary => KSkinRole.primary,
    spec.SkinRole.secondary => KSkinRole.secondary,
    spec.SkinRole.tertiary => KSkinRole.tertiary,
    spec.SkinRole.onSurface => KSkinRole.onSurface,
    spec.SkinRole.onSurfaceVariant => KSkinRole.onSurfaceVariant,
  }),
  spec.SkinRgbColor(:final rgb) => KSkinFixedColor(Color(0xFF000000 | rgb)),
};

/// The skin of [seekbar] without images: its colours, baseline and glow. What
/// is drawn while the images decode (and when a plugin has none), so the
/// track never jumps when the thumb and particles arrive.
KSeekSkin skinBaseOf(spec.SeekbarSpec seekbar) => KSeekSkin(
  primary: _colourOf(seekbar.primary),
  secondary: _colourOf(seekbar.secondary),
  baseline: seekbar.baseline,
  glow: seekbar.glow,
  scenePending: seekbar.track is spec.SceneTrack,
);

/// The skin of [seekbar] with the images in [decoded]. A thumb or emitter
/// whose image is missing, refused or disposed is left out (the skin is drawn
/// without it). A Lottie thumb takes its size, anchor, recolor and paused
/// frame from [seekbar] and shares the parsed animation of [decoded].
KSeekSkin skinOf(spec.SeekbarSpec seekbar, DecodedSkin decoded) {
  final base = skinBaseOf(seekbar);
  if (decoded.isDisposed) return base;
  final thumb = seekbar.thumb;
  final thumbImage = decoded.thumb;
  final emitter = seekbar.emitter;
  final emitterImage = decoded.emitter;
  final track = seekbar.track;
  final rest = decoded.sceneRest;
  final played = decoded.scenePlayed;
  return KSeekSkin(
    primary: base.primary,
    secondary: base.secondary,
    baseline: base.baseline,
    glow: base.glow,
    // A picture that failed to decode leaves the flat line, not a gap.
    scene: track is spec.SceneTrack && rest != null && played != null
        ? KSeekScene(
            rest: rest,
            played: played,
            tileWidth: track.tileWidth,
            restTint: _colourOf(track.restTint),
          )
        : null,
    thumb: thumb is spec.SpriteThumb && thumbImage != null
        ? KSpriteThumb(
            image: thumbImage,
            size: Size(thumb.width, thumb.height),
            anchor: Offset(thumb.anchorX, thumb.anchorY),
            frames: thumb.frames,
            fps: thumb.fps.toDouble(),
            pausedFrame: thumb.paused,
            loop: thumb.loop,
            tint: _colourOf(thumb.tint),
            bob: thumb.bob,
            sway: thumb.sway,
            bounce: thumb.bounce,
            pulse: thumb.pulse,
            grow: thumb.grow,
          )
        : thumb is spec.LottieThumb && decoded.lottie != null
        ? decoded.lottie!.configured(
            size: Size(thumb.width, thumb.height),
            anchor: Offset(thumb.anchorX, thumb.anchorY),
            recolor: {
              for (final e in thumb.recolor.entries) e.key: _colourOf(e.value)!,
            },
            pausedFrame: thumb.pausedFrame,
            bob: thumb.bob,
            sway: thumb.sway,
            bounce: thumb.bounce,
            pulse: thumb.pulse,
            grow: thumb.grow,
          )
        : null,
    emitter: emitter != null && emitterImage != null
        ? KSkinEmitter(
            image: emitterImage,
            size: Size(emitter.width, emitter.height),
            tint: _colourOf(emitter.tint),
            rate: emitter.rate,
            life: (emitter.lifeMin, emitter.lifeMax),
            velocityX: (emitter.velocityXMin, emitter.velocityXMax),
            velocityY: (emitter.velocityYMin, emitter.velocityYMax),
            spin: (emitter.spinMin, emitter.spinMax),
            fade: emitter.fade,
            followMusic: emitter.followMusic,
            overBar: emitter.overBar,
          )
        : null,
  );
}

KSkinColourSource skinColourSourceOf(SeekColourSource source) =>
    switch (source) {
      SeekColourSource.plugin => KSkinColourSource.plugin,
      SeekColourSource.mine => KSkinColourSource.mine,
      SeekColourSource.page => KSkinColourSource.page,
    };
