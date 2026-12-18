import '../../plugins/domain/package/seekbar_spec.dart' as spec;
import 'plugin_seek_style.dart';
import 'seek_bar_options.dart';
import 'seek_bar_style.dart';
import 'seek_style_choice.dart';
import 'seek_style_tuning.dart';

/// Why a tuning row of a plugin style cannot be changed.
enum LockReason {
  /// The plugin draws its own effect (feedback of a wave base, effect of a
  /// flat base): "always off with a plugin style".
  pluginEffects,

  /// The plugin's thumb is an image ("Ảnh của plugin").
  imageThumb,

  /// The plugin's thumb is a Lottie animation ("Lottie của plugin").
  lottieThumb,
}

/// Whether the plugin brings colours of its own: at least one fixed `#hex`.
/// A block with only theme roles (or an empty `colors`) follows the page
/// Màu, so it has no "Của plugin | Màu của tôi" choice.
bool hasOwnColours(spec.SeekbarSpec seekbar) =>
    seekbar.primary is spec.SkinRgbColor ||
    seekbar.secondary is spec.SkinRgbColor;

/// The values a plugin style starts from (its own `track` values over the app
/// defaults) and the rows the user cannot change.
class PluginStyleOrigin {
  const PluginStyleOrigin._({
    required this.base,
    required this.values,
    required this.locked,
    required this.reasons,
    this.wave,
    this.squiggle,
    this.strands,
    this.flat,
  });

  /// The built-in style the plugin is drawn on.
  final SeekBarStyle base;

  /// Exactly one of these, by [base].
  final WaveSeekOptions? wave;
  final SquiggleSeekOptions? squiggle;
  final StrandsSeekOptions? strands;
  final FlatSeekOptions? flat;

  /// The origin as value names by option key (the shape `SeekStyleTuning`
  /// compares against), plus `colour: plugin` when the plugin has own
  /// colours.
  final Map<String, String> values;

  /// Option keys the tuning never applies, whatever it holds.
  final Set<String> locked;
  final Map<String, LockReason> reasons;

  // The one way to read and write the tuning of a plugin style: the origin
  // and the locks always travel together, so no caller can forget them.

  /// The tuning key of a plugin (`plugin:<installId>`) or skin
  /// (`skin:<installId>`).
  static String tuningId(String installId, {bool skin = false}) =>
      '${skin ? seekSkinPrefix : seekPluginPrefix}$installId';

  /// The tuning key of a skin (`skin:<installId>`).
  static String skinTuningId(String installId) => '$seekSkinPrefix$installId';

  /// Whether the plugin has own colours (`colour` is one of its keys).
  bool get ownColours => values.containsKey('colour');

  /// Wave options of the plugin or skin: origin, the user's changes, locks
  /// applied. Defaults when the base is not a wave kind.
  WaveSeekOptions waveOptions(
    SeekStyleTuning tuning,
    String installId, {
    bool skin = false,
  }) => tuning.waveOptions(
    tuningId(installId, skin: skin),
    origin: wave ?? WaveSeekOptions.defaults,
    locked: locked,
  );

  SquiggleSeekOptions squiggleOptions(
    SeekStyleTuning tuning,
    String installId, {
    bool skin = false,
  }) => tuning.squiggleOptions(
    tuningId(installId, skin: skin),
    origin: squiggle ?? SquiggleSeekOptions.defaults,
    locked: locked,
  );

  StrandsSeekOptions strandsOptions(
    SeekStyleTuning tuning,
    String installId, {
    bool skin = false,
  }) => tuning.strandsOptions(
    tuningId(installId, skin: skin),
    origin: strands ?? StrandsSeekOptions.defaults,
    locked: locked,
  );

  FlatSeekOptions flatOptions(
    SeekStyleTuning tuning,
    String installId, {
    bool skin = false,
  }) => tuning.flatOptions(
    tuningId(installId, skin: skin),
    origin: flat ?? FlatSeekOptions.defaults,
    locked: locked,
  );

  /// True when the user chose "Màu của tôi" and the style has own colours.
  bool usesMyColour(
    SeekStyleTuning tuning,
    String installId, {
    bool skin = false,
  }) =>
      tuning.colourOf(
        tuningId(installId, skin: skin),
        ownColours: ownColours,
      ) ==
      'mine';

  /// [tuning] with [key] set for the plugin or skin (a locked key changes
  /// nothing).
  SeekStyleTuning withValue(
    SeekStyleTuning tuning,
    String installId,
    String key,
    String value, {
    bool skin = false,
  }) => tuning.withValue(
    tuningId(installId, skin: skin),
    key,
    value,
    origin: values,
    locked: locked,
  );

  /// [tuning] with [key] back at the origin.
  SeekStyleTuning withoutKey(
    SeekStyleTuning tuning,
    String installId,
    String key, {
    bool skin = false,
  }) => tuning.withoutKey(
    tuningId(installId, skin: skin),
    key,
    origin: values,
    locked: locked,
  );

  /// The keys the user changed, sorted.
  List<String> changedKeys(
    SeekStyleTuning tuning,
    String installId, {
    bool skin = false,
  }) => tuning.changedKeys(
    tuningId(installId, skin: skin),
    values,
    locked: locked,
  );
}

/// The origin of the plugin style described by [seekbar]. An absent `track`
/// value is the app default of that key.
PluginStyleOrigin pluginOrigin(spec.SeekbarSpec seekbar) {
  final track = seekbar.track;
  final thumb = seekbar.thumb;
  final thumbLock = switch (thumb) {
    spec.SpriteThumb() => LockReason.imageThumb,
    spec.LottieThumb() => LockReason.lottieThumb,
    null => null,
  };
  final base = seekBaseOf(seekbar);
  final colour = hasOwnColours(seekbar) ? {'colour': 'plugin'} : const {};
  switch (track) {
    case spec.WaveTrack():
      final options = WaveSeekOptions(
        density: waveDensityOf(track.density),
        rest: waveRestOf(track.rest),
        feedback: WaveFeedback.off,
      );
      return PluginStyleOrigin._(
        base: base,
        wave: options,
        values: {..._strings(options.toJson()), ...colour},
        locked: const {'feedback'},
        reasons: const {'feedback': LockReason.pluginEffects},
      );
    case spec.SquigTrack():
      final options = SquiggleSeekOptions(
        amplitude: squiggleAmplitudeOf(track.amplitude),
        wavelength: squiggleWavelengthOf(track.wavelength),
        motion: squiggleMotionOf(track.motion),
        thumb: thumbLock == null ? seekThumbOf(track.thumb) : SeekThumb.none,
      );
      return PluginStyleOrigin._(
        base: base,
        squiggle: options,
        values: {..._strings(options.toJson()), ...colour},
        locked: {if (thumbLock != null) 'thumb'},
        reasons: {'thumb': ?thumbLock},
      );
    case spec.StrandsTrack():
      final options = StrandsSeekOptions(
        count: strandsCountOf(track.count),
        amplitude: squiggleAmplitudeOf(track.amplitude),
        motion: squiggleMotionOf(track.motion),
        thumb: thumbLock == null ? seekThumbOf(track.thumb) : SeekThumb.none,
      );
      return PluginStyleOrigin._(
        base: base,
        strands: options,
        values: {..._strings(options.toJson()), ...colour},
        locked: {if (thumbLock != null) 'thumb'},
        reasons: {'thumb': ?thumbLock},
      );
    case spec.FlatTrack():
      final options = FlatSeekOptions(
        thickness: flatThicknessOf(track.thickness),
        stroke: flatStrokeOf(track.stroke),
        thumb: thumbLock == null ? seekThumbOf(track.thumb) : SeekThumb.none,
        effect: FlatEffect.off,
      );
      return PluginStyleOrigin._(
        base: base,
        flat: options,
        values: {..._strings(options.toJson()), ...colour},
        locked: {'effect', if (thumbLock != null) 'thumb'},
        reasons: {'effect': LockReason.pluginEffects, 'thumb': ?thumbLock},
      );
  }
}

Map<String, String> _strings(Map<String, Object?> json) => {
  for (final e in json.entries) e.key: e.value! as String,
};

// The plugin format and the app options name the same values differently in a
// few places (`hide`/`hidden`); every mapping is spelled out so a new member
// on either side fails to compile here.

WaveDensity waveDensityOf(spec.WaveDensity v) => switch (v) {
  spec.WaveDensity.loose => WaveDensity.loose,
  spec.WaveDensity.mid => WaveDensity.mid,
  spec.WaveDensity.dense => WaveDensity.dense,
};

StrandsCount strandsCountOf(int count) => switch (count) {
  2 => StrandsCount.two,
  3 => StrandsCount.three,
  _ => StrandsCount.four,
};

WaveRest waveRestOf(spec.WaveRest v) => switch (v) {
  spec.WaveRest.dim => WaveRest.dim,
  spec.WaveRest.outline => WaveRest.outline,
  spec.WaveRest.hide => WaveRest.hidden,
};

SquiggleAmplitude squiggleAmplitudeOf(spec.SquigAmplitude v) => switch (v) {
  spec.SquigAmplitude.low => SquiggleAmplitude.low,
  spec.SquigAmplitude.mid => SquiggleAmplitude.mid,
  spec.SquigAmplitude.high => SquiggleAmplitude.high,
};

SquiggleWavelength squiggleWavelengthOf(spec.SquigWavelength v) => switch (v) {
  spec.SquigWavelength.short => SquiggleWavelength.short,
  spec.SquigWavelength.mid => SquiggleWavelength.mid,
  spec.SquigWavelength.long => SquiggleWavelength.long,
};

SquiggleMotion squiggleMotionOf(spec.SquigMotion v) => switch (v) {
  spec.SquigMotion.drift => SquiggleMotion.drift,
  spec.SquigMotion.music => SquiggleMotion.music,
  spec.SquigMotion.still => SquiggleMotion.still,
};

SeekThumb seekThumbOf(spec.TrackThumb v) => switch (v) {
  spec.TrackThumb.bar => SeekThumb.bar,
  spec.TrackThumb.dot => SeekThumb.dot,
  spec.TrackThumb.none => SeekThumb.none,
};

FlatThickness flatThicknessOf(spec.FlatThickness v) => switch (v) {
  spec.FlatThickness.thin => FlatThickness.thin,
  spec.FlatThickness.mid => FlatThickness.mid,
  spec.FlatThickness.thick => FlatThickness.thick,
};

FlatStroke flatStrokeOf(spec.TrackStroke v) => switch (v) {
  spec.TrackStroke.solid => FlatStroke.solid,
  spec.TrackStroke.dots => FlatStroke.dots,
  spec.TrackStroke.dashes => FlatStroke.dashes,
};
