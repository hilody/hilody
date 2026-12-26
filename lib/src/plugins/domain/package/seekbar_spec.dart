// The `seekbar` block of a skin's `skin.json`, as plain values.
// Read by `readSeekbarSpec` (strict at install, lenient at load).

enum WaveKind { bars, dots, line, mirror }

enum WaveDensity { loose, mid, dense }

enum WaveColor { solid, grad, height }

enum WaveRest {
  dim,
  outline,
  hidden;

  /// Wire name in `skin.json` (`hide` for [hidden]; app settings store `name`).
  String get skinWire => this == hidden ? 'hide' : name;
}

enum SquiggleAmplitude { low, mid, high }

enum SquiggleWavelength { short, mid, long }

enum SquiggleMotion { drift, music, still }

enum FlatThickness { thin, mid, thick }

enum FlatColor { solid, grad }

enum StrandsColor { solid, grad, perStrand }

/// How a flat track's line is drawn: one line, round dots or rounded dashes.
enum FlatStroke { solid, dots, dashes }

/// The marker at the head of a squiggle, strands or flat track.
enum SeekThumb { bar, dot, none }

/// Theme colour a skin may name; resolved against the app scheme at draw
/// time.
enum SkinRole { primary, secondary, tertiary, onSurface, onSurfaceVariant }

/// A colour of the block: a theme role or a fixed `#rrggbb`.
sealed class SkinColor {
  const SkinColor();
}

final class SkinRoleColor extends SkinColor {
  const SkinRoleColor(this.role);

  final SkinRole role;
}

final class SkinRgbColor extends SkinColor {
  const SkinRgbColor(this.rgb);

  /// `0xRRGGBB`, no alpha.
  final int rgb;
}

/// How the track is drawn. One subtype per family of `track.kind`.
sealed class SeekbarTrack {
  const SeekbarTrack();
}

/// `bars`, `dots`, `line` or `mirror`.
final class WaveTrack extends SeekbarTrack {
  const WaveTrack({
    required this.kind,
    this.density = WaveDensity.mid,
    this.color = WaveColor.solid,
    this.rest = WaveRest.dim,
  });

  final WaveKind kind;
  final WaveDensity density;
  final WaveColor color;
  final WaveRest rest;
}

/// `squig`.
final class SquigTrack extends SeekbarTrack {
  const SquigTrack({
    this.amplitude = SquiggleAmplitude.mid,
    this.wavelength = SquiggleWavelength.mid,
    this.motion = SquiggleMotion.drift,
    this.thumb = SeekThumb.bar,
  });

  final SquiggleAmplitude amplitude;
  final SquiggleWavelength wavelength;
  final SquiggleMotion motion;
  final SeekThumb thumb;
}

/// `strands`.
final class StrandsTrack extends SeekbarTrack {
  const StrandsTrack({
    this.count = 4,
    this.amplitude = SquiggleAmplitude.mid,
    this.motion = SquiggleMotion.music,
    this.thumb = SeekThumb.bar,
    this.pinch = false,
    this.color = StrandsColor.solid,
  });

  /// Number of interwoven strands: 2, 3, or 4.
  final int count;
  final SquiggleAmplitude amplitude;
  final SquiggleMotion motion;
  final SeekThumb thumb;
  final bool pinch;
  final StrandsColor color;
}

/// `flat`.
final class FlatTrack extends SeekbarTrack {
  const FlatTrack({
    this.thickness = FlatThickness.mid,
    this.thumb = SeekThumb.bar,
    this.color = FlatColor.solid,
    this.stroke = FlatStroke.solid,
  });

  final FlatThickness thickness;
  final SeekThumb thumb;
  final FlatColor color;
  final FlatStroke stroke;
}

/// `scene`: two pictures of one tile, repeated along the bar; [played] shows up
/// to the playing position, [rest] after it.
final class SceneTrack extends SeekbarTrack {
  const SceneTrack({
    required this.rest,
    required this.played,
    required this.tileWidth,
    this.restTint,
  });

  /// Package paths, `assets/<name>.png|webp`, both the same pixel size.
  final String rest;
  final String played;

  /// Width of one tile in dp, 24..144.
  final double tileWidth;

  /// Tint of [rest]; null is `onSurfaceVariant`.
  final SkinColor? restTint;
}

/// A repeating move of a thumb: [amount] each side (dp, or degrees for a sway),
/// one cycle every [seconds].
typedef SeekbarMotion = ({double amount, double seconds});

/// Image or Lottie drawn at the head of the track.
sealed class SeekbarThumb {
  const SeekbarThumb({
    required this.width,
    required this.height,
    required this.anchorX,
    required this.anchorY,
    this.bob,
    this.sway,
    this.bounce,
    this.pulse = 0,
    this.grow = (1, 1),
  });

  /// Up and down, tilting about the anchor, and hops whose height follows the
  /// loudness; null does not move.
  final SeekbarMotion? bob;
  final SeekbarMotion? sway;
  final SeekbarMotion? bounce;

  /// 0..0.4: the share of its size the thumb loses when quiet.
  final double pulse;

  /// 0.2..1: the share of its size at the start and at the end of the song.
  final (double, double) grow;

  /// Draw box in dp.
  final double width;
  final double height;

  /// Where the box sits on (head, baseline), 0..1 of the box.
  final double anchorX;
  final double anchorY;
}

/// A horizontal sprite strip: [frames] equal frames, frame = floor(t * fps)
/// mod frames, or inside [loop] only.
final class SpriteThumb extends SeekbarThumb {
  const SpriteThumb({
    required this.image,
    required super.width,
    required super.height,
    required super.anchorX,
    required super.anchorY,
    super.bob,
    super.sway,
    super.bounce,
    super.pulse,
    super.grow,
    this.frames = 1,
    this.fps = 12,
    this.tint,
    this.paused = 0,
    this.loop,
  });

  /// Package path, `assets/<name>.png|webp`.
  final String image;
  final int frames;
  final int fps;
  final SkinColor? tint;

  /// Frame shown while paused and with reduced motion, 0..frames-1.
  final int paused;

  /// First and last frame played, 0 <= first <= last <= frames-1; null plays
  /// every frame.
  final (int, int)? loop;
}

/// A Lottie thumb. Its file is held to `lottie_rules.dart` at install and at
/// load.
final class LottieThumb extends SeekbarThumb {
  const LottieThumb({
    required this.lottie,
    required super.width,
    required super.height,
    required super.anchorX,
    required super.anchorY,
    super.bob,
    super.sway,
    super.bounce,
    super.pulse,
    super.grow,
    this.recolor = const {},
    this.pausedFrame,
  });

  /// Package path, `assets/<name>.json`.
  final String lottie;

  /// Colour per named Lottie group.
  final Map<String, SkinColor> recolor;

  /// Frame shown while paused; null means `"freeze"` (keep the current one).
  final int? pausedFrame;
}

/// Particles spawned at the head while playing.
final class SeekbarEmitter {
  const SeekbarEmitter({
    required this.image,
    required this.width,
    required this.height,
    required this.rate,
    required this.lifeMin,
    required this.lifeMax,
    required this.velocityXMin,
    required this.velocityXMax,
    required this.velocityYMin,
    required this.velocityYMax,
    this.tint,
    this.spinMin = 0,
    this.spinMax = 0,
    this.fade = false,
    this.followMusic = false,
    this.overBar = false,
  });

  final String image;
  final double width;
  final double height;
  final SkinColor? tint;

  /// Particles per second.
  final double rate;
  final double lifeMin;
  final double lifeMax;

  /// px per second; y below 0 goes up.
  final double velocityXMin;
  final double velocityXMax;
  final double velocityYMin;
  final double velocityYMax;

  /// Degrees per second.
  final double spinMin;
  final double spinMax;

  /// Alpha follows 1 - age / life.
  final bool fade;

  /// `follow: "music"`: [rate] scales with the loudness.
  final bool followMusic;

  /// `area: "bar"`: particles appear anywhere along the bar.
  final bool overBar;
}

/// The whole block.
class SeekbarSpec {
  const SeekbarSpec({
    required this.track,
    this.primary,
    this.secondary,
    this.baseline = 0.5,
    this.glow = 0,
    this.thumb,
    this.emitter,
  });

  final SeekbarTrack track;

  /// Track colour A and B; null follows the theme.
  final SkinColor? primary;
  final SkinColor? secondary;

  /// Vertical position of the track in the band, 0.2..0.9.
  final double baseline;

  /// Glow blur, 0..16 (sigma = glow / 2).
  final double glow;
  final SeekbarThumb? thumb;
  final SeekbarEmitter? emitter;

  /// Whether the thumb hops or pulses, or the particles follow the loudness:
  /// the bar then needs the waveform whatever its track is.
  bool get followsMusic =>
      (thumb?.bounce?.amount ?? 0) > 0 ||
      (thumb?.pulse ?? 0) > 0 ||
      (emitter?.followMusic ?? false);
}
