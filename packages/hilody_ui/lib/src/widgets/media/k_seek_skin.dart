import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'seek_colors.dart';
import 'waveform_bars.dart' show seekBandHeight;

/// Theme roles a plugin skin may name for a tint, a track colour or a
/// recolour entry.
enum KSkinRole { primary, secondary, tertiary, onSurface, onSurfaceVariant }

/// A colour of a seek skin: a theme role or a fixed colour. The app resolves
/// it with [resolveSkinColours]; the skin data carries no [Color] for a role.
@immutable
sealed class KSkinColor {
  const KSkinColor();
}

/// A theme role.
final class KSkinRoleColor extends KSkinColor {
  const KSkinRoleColor(this.role);

  final KSkinRole role;

  @override
  bool operator ==(Object other) =>
      other is KSkinRoleColor && other.role == role;

  @override
  int get hashCode => role.hashCode;
}

/// A `#rrggbb` colour of the plugin.
final class KSkinFixedColor extends KSkinColor {
  const KSkinFixedColor(this.color);

  final Color color;

  @override
  bool operator ==(Object other) =>
      other is KSkinFixedColor && other.color == color;

  @override
  int get hashCode => color.hashCode;
}

/// Where the colours of a skin come from (the three rows of the colour rule).
enum KSkinColourSource {
  /// The plugin declares `#hex` colours and the user kept "Của plugin".
  plugin,

  /// The plugin declares colours and the user chose "Màu của tôi": `#hex`
  /// tints take the page's colour A too.
  mine,

  /// No own colours (none declared, or only roles): the page's colours;
  /// `#hex` tints stay fixed.
  page,
}

/// Limits of what a skin may draw, applied again at paint.
const double skinBaselineMin = 0.2;
const double skinBaselineMax = 0.9;
const double skinGlowMax = 16;
const double skinSizeMinWidth = 4;
const double skinSizeMaxWidth = 64;
const double skinSizeMin = 4;
const double skinThumbMaxSize = 32;
const int skinMaxParticles = 60;
const double skinMaxRate = 20;

/// What the rate of a following emitter is multiplied by in the quietest and
/// the loudest part.
const double skinFollowQuiet = 0.4;
const double skinFollowLoud = 2;
const double skinMaxLife = 3;
const double skinMinLife = 0.05;
const int skinMaxFrames = 64;
const double skinMaxFps = 30;
const double skinMaxBob = 6;
const double skinMaxSway = 15;
const double skinMinCycle = 1;
const double skinMaxCycle = 8;
const double skinMaxBounce = 6;
const double skinMinBounceCycle = 0.3;
const double skinMaxBounceCycle = 1;
const double skinMaxPulse = 0.4;
const double skinMinGrow = 0.2;

/// The share of its size a thumb with [grow] (start, end) has at [progress]:
/// never more than all of it, and all of it for a broken value.
double skinGrowAt((double, double) grow, double progress) {
  double held(double v) => v.isFinite ? v.clamp(skinMinGrow, 1) : 1;
  final from = held(grow.$1);
  return from + (held(grow.$2) - from) * progress.clamp(0.0, 1.0);
}

/// [size] of a particle held inside what a skin may draw: width 4..64,
/// height 4..band.
Size capSkinSize(Size size) => Size(
  size.width.clamp(skinSizeMinWidth, skinSizeMaxWidth),
  size.height.clamp(skinSizeMin, seekBandHeight),
);

/// [size] of a thumb held inside 4..32 per side. When either side exceeds
/// [skinThumbMaxSize], both sides are scaled down together to preserve the
/// aspect ratio, then floored at [skinSizeMin].
Size capSkinThumbSize(Size size) {
  var w = size.width;
  var h = size.height;
  if (w > skinThumbMaxSize || h > skinThumbMaxSize) {
    final longest = w > h ? w : h;
    final scale = skinThumbMaxSize / longest;
    w *= scale;
    h *= scale;
  }
  return Size(
    w.clamp(skinSizeMin, skinThumbMaxSize),
    h.clamp(skinSizeMin, skinThumbMaxSize),
  );
}

/// A repeating move of a thumb: [amount] each side (dp, or degrees for a sway),
/// one cycle every [seconds].
typedef KSkinMotion = ({double amount, double seconds});

/// [motion] held inside [maxAmount] and the cycle limits; null when nothing
/// moves.
KSkinMotion? capSkinMotion(
  KSkinMotion? motion,
  double maxAmount, {
  double minSeconds = skinMinCycle,
  double maxSeconds = skinMaxCycle,
}) {
  if (motion == null) return null;
  final (:amount, :seconds) = motion;
  if (!amount.isFinite || !seconds.isFinite || amount <= 0) return null;
  return (
    amount: math.min(amount, maxAmount),
    seconds: seconds.clamp(minSeconds, maxSeconds),
  );
}

/// The hop of a thumb held inside its limits; null when it does not hop.
KSkinMotion? capSkinBounce(KSkinMotion? bounce) => capSkinMotion(
  bounce,
  skinMaxBounce,
  minSeconds: skinMinBounceCycle,
  maxSeconds: skinMaxBounceCycle,
);

/// The marker of a skin at the playing position. The overlay places it:
/// [paint] draws into [dst] (already capped and anchored).
abstract interface class KSkinThumb {
  /// Drawn size in dp (capped at paint).
  Size get size;

  /// Share of [size] that sits left of / above the position.
  Offset get anchor;

  /// Whether the thumb moves with time while playing (needs a clock).
  bool get animated;

  /// Up and down, and tilting about [anchor], while playing; null is still.
  KSkinMotion? get bob;
  KSkinMotion? get sway;

  /// Hops at its own pace, as high as the music is loud; null is none.
  KSkinMotion? get bounce;

  /// 0..0.4: the share of its size the thumb loses when quiet.
  double get pulse;

  /// The share of [size] at the start and at the end; it follows the position,
  /// so it also holds while nothing moves.
  (double, double) get grow;

  /// Tint role / colour; null keeps the pixels.
  KSkinColor? get tint;

  /// Named parts to recolour (animated vector thumbs); empty for a sprite.
  Map<String, KSkinColor> get recolor;

  /// [time] is seconds of animation; [playing] and [motion] (false with
  /// reduced motion) decide between the running and the paused frame.
  /// [recolorColours] are the resolved colours of the [recolor] names
  /// ([KResolvedSkinColours.recolor]); a sprite ignores them.
  void paint(
    Canvas canvas,
    Rect dst, {
    required double time,
    required bool playing,
    required bool motion,
    Color? tint,
    Map<String, Color> recolorColours = const {},
  });
}

final Paint _scratch = Paint();

final Map<int, ColorFilter> _tintFilters = {};

/// The `srcIn` filter of [tint], kept so a frame allocates none (a skin has a
/// handful of tints).
ColorFilter? skinTintFilter(Color? tint) {
  if (tint == null) return null;
  if (_tintFilters.length > 16) _tintFilters.clear();
  return _tintFilters[tint.toARGB32()] ??= ColorFilter.mode(
    tint,
    BlendMode.srcIn,
  );
}

/// Particle velocity and spin limits, the same as the plugin loader's.
const double skinVelocityLimit = 200;
const double skinSpinLimit = 720;

/// A strip of [frames] equal frames in one image, looped at [fps] while
/// playing: all of them, or only [loop] (`first`, `last`, both included; a pair
/// outside the strip or reversed is ignored). [pausedFrame] shows otherwise.
/// The image belongs to the owner.
class KSpriteThumb implements KSkinThumb {
  KSpriteThumb({
    required this.image,
    required this.size,
    this.anchor = const Offset(0.5, 0.5),
    int frames = 1,
    double fps = 12,
    int pausedFrame = 0,
    (int, int)? loop,
    this.tint,
    this.bob,
    this.sway,
    this.bounce,
    this.pulse = 0,
    this.grow = (1, 1),
  }) : frames = frames.clamp(1, skinMaxFrames),
       fps = fps.clamp(1, skinMaxFps),
       pausedFrame = pausedFrame < 0 ? 0 : pausedFrame,
       loop =
           loop != null &&
               loop.$1 >= 0 &&
               loop.$1 <= loop.$2 &&
               loop.$2 < frames.clamp(1, skinMaxFrames)
           ? loop
           : null;

  final ui.Image image;
  @override
  final Size size;
  @override
  final Offset anchor;
  final int frames;
  final double fps;
  final int pausedFrame;
  final (int, int)? loop;
  @override
  final KSkinColor? tint;
  @override
  final KSkinMotion? bob;
  @override
  final KSkinMotion? sway;
  @override
  final KSkinMotion? bounce;
  @override
  final double pulse;
  @override
  final (double, double) grow;

  @override
  bool get animated => frames > 1;

  @override
  Map<String, KSkinColor> get recolor => const {};

  /// Index of the frame drawn at [time].
  int frameAt({required double time, required bool running}) {
    if (!running || frames == 1) return pausedFrame.clamp(0, frames - 1);
    final (first, last) = loop ?? (0, frames - 1);
    return first + (time * fps).floor() % (last - first + 1);
  }

  @override
  void paint(
    Canvas canvas,
    Rect dst, {
    required double time,
    required bool playing,
    required bool motion,
    Color? tint,
    Map<String, Color> recolorColours = const {},
  }) {
    final frame = frameAt(time: time, running: playing && motion);
    final width = image.width / frames;
    _scratch
      ..color = const Color(0xFFFFFFFF)
      ..colorFilter = skinTintFilter(tint)
      ..filterQuality = FilterQuality.medium;
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(frame * width, 0, width, image.height.toDouble()),
      dst,
      _scratch,
    );
    _scratch.colorFilter = null;
  }
}

/// Particles dropped at the position, or along the bar, while playing.
@immutable
class KSkinEmitter {
  const KSkinEmitter({
    required this.image,
    required this.size,
    this.tint,
    this.rate = 2,
    this.life = (1, 2),
    this.velocityX = (-20, 20),
    this.velocityY = (-20, -10),
    this.spin = (0, 0),
    this.fade = true,
    this.followMusic = false,
    this.overBar = false,
  });

  final ui.Image image;
  final Size size;
  final KSkinColor? tint;

  /// Particles per second, capped at [skinMaxRate].
  final double rate;

  /// Seconds, capped at [skinMaxLife].
  final (double, double) life;

  /// dp per second.
  final (double, double) velocityX;
  final (double, double) velocityY;

  /// Degrees per second.
  final (double, double) spin;
  final bool fade;

  /// [rate] scales with the loudness.
  final bool followMusic;

  /// Appear anywhere along a straight bar, at the edge of the band they fly in
  /// from, instead of at the position. A bent bar drops none of them.
  final bool overBar;
}

/// The two pictures of one tile of a scene skin, repeated over the bar: [rest]
/// everywhere, [played] up to the position. The images belong to the owner.
@immutable
class KSeekScene {
  const KSeekScene({
    required this.rest,
    required this.played,
    required this.tileWidth,
    this.restTint,
  });

  final ui.Image rest;
  final ui.Image played;

  /// Wanted width of one tile in dp; stretched so a whole number fits.
  final double tileWidth;

  /// Tint of [rest]; null is `onSurfaceVariant`.
  final KSkinColor? restTint;
}

/// Everything a seek skin adds to a built-in track. Colours are roles or
/// fixed colours; [resolveSkinColours] turns them into [Color]s.
@immutable
class KSeekSkin {
  const KSeekSkin({
    this.primary,
    this.secondary,
    this.baseline = 0.5,
    this.glow = 0,
    this.thumb,
    this.emitter,
    this.scene,
    this.scenePending = false,
  });

  /// `colors.primary` / `colors.secondary` of the plugin (role or `#hex`).
  final KSkinColor? primary;
  final KSkinColor? secondary;

  /// Where the track line sits as a share of the band (0.2..0.9).
  final double baseline;

  /// Glow size 0..16 around the drawn track, in the colour of A.
  final double glow;
  final KSkinThumb? thumb;
  final KSkinEmitter? emitter;

  /// Drawn in place of a straight track; a bent one keeps its line.
  final KSeekScene? scene;

  /// A scene whose pictures are not decoded yet: a straight bar draws no
  /// track, so it never jumps from a line to the scene.
  final bool scenePending;

  /// Whether any of it follows the loudness, so the bar needs a waveform.
  bool get followsMusic =>
      (thumb?.bounce?.amount ?? 0) > 0 ||
      (thumb?.pulse ?? 0) > 0 ||
      (emitter?.followMusic ?? false);

  double get safeBaseline => baseline.clamp(skinBaselineMin, skinBaselineMax);
  double get safeGlow => glow.clamp(0, skinGlowMax);

  /// Blur sigma of the glow pass; 0 draws none.
  double get glowSigma => safeGlow / 2;

  /// Vertical shift of the track and everything on it, in dp.
  double get baselineShift => (safeBaseline - 0.5) * seekBandHeight;
}

/// Colours of one skin, resolved against the app and the page.
class KResolvedSkinColours {
  const KResolvedSkinColours({
    required this.track,
    this.thumbTint,
    this.emitterTint,
    this.recolor = const {},
    this.sceneRest,
  });

  /// Colours the host track draws with; its `a` is also the glow colour.
  final KSeekColors track;
  final Color? thumbTint;
  final Color? emitterTint;
  final Map<String, Color> recolor;

  /// Tint of the scene's rest picture; null without a scene.
  final Color? sceneRest;
}

/// A skin with its resolved colours: what a seek host takes.
class KSeekSkinStyle {
  const KSeekSkinStyle({required this.skin, required this.colours});

  final KSeekSkin skin;
  final KResolvedSkinColours colours;
}

Color _appRole(KSkinRole role, ColorScheme app) => switch (role) {
  KSkinRole.primary => app.primary,
  KSkinRole.secondary => app.secondary,
  KSkinRole.tertiary => app.tertiary,
  KSkinRole.onSurface => app.onSurface,
  KSkinRole.onSurfaceVariant => app.onSurfaceVariant,
};

/// Resolves the colours of [skin] for [source].
///
/// [page] is the page's colours, already toned. With [KSkinColourSource.plugin]
/// (the plugin declares `#hex` colours and the user kept "Của plugin")  the track is
/// the plugin's (a role against [app], `#hex` fixed; B falls back to the app
/// `tertiary`), tint roles `primary` map to its primary and `secondary` /
/// `tertiary` to its secondary (else its primary). With [KSkinColourSource.mine]
/// or [KSkinColourSource.page] the track is [page]; roles map to `page.a` /
/// `page.b`, and `#hex` tints stay fixed under `page` and take `page.a` under
/// `mine`.
/// `onSurface` / `onSurfaceVariant` always come from [app].
KResolvedSkinColours resolveSkinColours(
  KSeekSkin skin,
  ColorScheme app,
  KSeekColors page, {
  required KSkinColourSource source,
}) {
  final own = source == KSkinColourSource.plugin;
  final mine = source == KSkinColourSource.mine;
  late final Color Function(KSkinColor) tint;
  late final KSeekColors track;
  if (own) {
    Color? plain(KSkinColor? c) => switch (c) {
      null => null,
      KSkinFixedColor(:final color) => color,
      KSkinRoleColor(:final role) => _appRole(role, app),
    };
    final a = plain(skin.primary);
    final b = plain(skin.secondary);
    track = KSeekColors(a: a ?? app.primary, b: b ?? app.tertiary);
    tint = (c) => switch (c) {
      KSkinFixedColor(:final color) => color,
      KSkinRoleColor(:final role) => switch (role) {
        KSkinRole.onSurface => app.onSurface,
        KSkinRole.onSurfaceVariant => app.onSurfaceVariant,
        KSkinRole.primary => a ?? _appRole(role, app),
        KSkinRole.secondary ||
        KSkinRole.tertiary => b ?? a ?? _appRole(role, app),
      },
    };
  } else {
    track = page;
    tint = (c) => switch (c) {
      KSkinFixedColor(:final color) => mine ? page.a : color,
      KSkinRoleColor(:final role) => switch (role) {
        KSkinRole.primary => page.a,
        KSkinRole.secondary || KSkinRole.tertiary => page.b,
        KSkinRole.onSurface => app.onSurface,
        KSkinRole.onSurfaceVariant => app.onSurfaceVariant,
      },
    };
  }
  final thumb = skin.thumb;
  final emitter = skin.emitter;
  final scene = skin.scene;
  return KResolvedSkinColours(
    track: track,
    thumbTint: thumb?.tint == null ? null : tint(thumb!.tint!),
    emitterTint: emitter?.tint == null ? null : tint(emitter!.tint!),
    recolor: {
      for (final e in (thumb?.recolor ?? const <String, KSkinColor>{}).entries)
        e.key: tint(e.value),
    },
    sceneRest: scene == null
        ? null
        : tint(
            scene.restTint ?? const KSkinRoleColor(KSkinRole.onSurfaceVariant),
          ),
  );
}
