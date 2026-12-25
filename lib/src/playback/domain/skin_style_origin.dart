import '../../plugins/domain/package/seekbar_spec.dart' as spec;
import 'seek_bar_options.dart';
import 'seek_bar_style.dart';
import 'seek_style_choice.dart';
import 'seek_style_tuning.dart';
import 'skin_seek_style.dart';

/// Why a tuning row of a skin style cannot be changed.
enum LockReason {
  /// The skin draws its own effect (feedback of a wave base, effect of a
  /// flat base): always off with a skin style.
  skinEffects,

  /// The skin's thumb is an image.
  imageThumb,

  /// The skin's thumb is a Lottie animation.
  lottieThumb,
}

/// Whether the skin brings colours of its own: at least one fixed `#hex`.
/// A block with only theme roles (or an empty `colors`) follows the page
/// Màu, so it has no "Của skin | Màu của tôi" choice.
bool hasOwnColours(spec.SeekbarSpec seekbar) =>
    seekbar.primary is spec.SkinRgbColor ||
    seekbar.secondary is spec.SkinRgbColor;

/// The values a skin style starts from (its own `track` values over the app
/// defaults) and the rows the user cannot change.
class SkinStyleOrigin {
  const SkinStyleOrigin._({
    required this.base,
    required this.values,
    required this.locked,
    required this.reasons,
    this.wave,
    this.squiggle,
    this.strands,
    this.flat,
  });

  /// The built-in style the skin is drawn on.
  final SeekBarStyle base;

  /// Exactly one of these, by [base].
  final WaveSeekOptions? wave;
  final SquiggleSeekOptions? squiggle;
  final StrandsSeekOptions? strands;
  final FlatSeekOptions? flat;

  /// The origin as value names by option key (the shape `SeekStyleTuning`
  /// compares against), plus `colour: plugin` when the skin has own colours.
  final Map<String, String> values;

  /// Option keys the tuning never applies, whatever it holds.
  final Set<String> locked;
  final Map<String, LockReason> reasons;

  /// The tuning key of an installed skin (`skin:<installId>`).
  static String tuningId(String installId) => '$seekSkinPrefix$installId';

  /// Whether the skin has own colours (`colour` is one of its keys).
  bool get ownColours => values.containsKey('colour');

  /// Wave options of the skin: origin, the user's changes, locks applied.
  /// Defaults when the base is not a wave kind.
  WaveSeekOptions waveOptions(SeekStyleTuning tuning, String installId) =>
      tuning.waveOptions(
        tuningId(installId),
        origin: wave ?? WaveSeekOptions.defaults,
        locked: locked,
      );

  SquiggleSeekOptions squiggleOptions(
    SeekStyleTuning tuning,
    String installId,
  ) => tuning.squiggleOptions(
    tuningId(installId),
    origin: squiggle ?? SquiggleSeekOptions.defaults,
    locked: locked,
  );

  StrandsSeekOptions strandsOptions(SeekStyleTuning tuning, String installId) =>
      tuning.strandsOptions(
        tuningId(installId),
        origin: strands ?? StrandsSeekOptions.defaults,
        locked: locked,
      );

  FlatSeekOptions flatOptions(SeekStyleTuning tuning, String installId) =>
      tuning.flatOptions(
        tuningId(installId),
        origin: flat ?? FlatSeekOptions.defaults,
        locked: locked,
      );

  /// True when the user chose "Màu của tôi", the style has own colours and
  /// does not lock them.
  bool usesMyColour(SeekStyleTuning tuning, String installId) =>
      !locked.contains('colour') &&
      tuning.colourOf(tuningId(installId), ownColours: ownColours) == 'mine';

  /// [tuning] with [key] set for the skin (a locked key changes nothing).
  SeekStyleTuning withValue(
    SeekStyleTuning tuning,
    String installId,
    String key,
    String value,
  ) => tuning.withValue(
    tuningId(installId),
    key,
    value,
    origin: values,
    locked: locked,
  );

  /// [tuning] with [key] back at the origin.
  SeekStyleTuning withoutKey(
    SeekStyleTuning tuning,
    String installId,
    String key,
  ) => tuning.withoutKey(
    tuningId(installId),
    key,
    origin: values,
    locked: locked,
  );

  /// The keys the user changed, sorted.
  List<String> changedKeys(SeekStyleTuning tuning, String installId) =>
      tuning.changedKeys(tuningId(installId), values, locked: locked);
}

/// The origin of the skin style described by [seekbar]. An absent `track`
/// value is the app default of that key.
SkinStyleOrigin skinOrigin(spec.SeekbarSpec seekbar) {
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
        density: track.density,
        rest: track.rest,
        feedback: WaveFeedback.off,
      );
      return SkinStyleOrigin._(
        base: base,
        wave: options,
        values: {..._strings(options.toJson()), ...colour},
        locked: const {'feedback'},
        reasons: const {'feedback': LockReason.skinEffects},
      );
    case spec.SquigTrack():
      final options = SquiggleSeekOptions(
        amplitude: track.amplitude,
        wavelength: track.wavelength,
        motion: track.motion,
        thumb: thumbLock == null ? track.thumb : SeekThumb.none,
      );
      return SkinStyleOrigin._(
        base: base,
        squiggle: options,
        values: {..._strings(options.toJson()), ...colour},
        locked: {if (thumbLock != null) 'thumb'},
        reasons: {'thumb': ?thumbLock},
      );
    case spec.StrandsTrack():
      final options = StrandsSeekOptions(
        count: strandsCountOf(track.count),
        amplitude: track.amplitude,
        motion: track.motion,
        thumb: thumbLock == null ? track.thumb : SeekThumb.none,
      );
      return SkinStyleOrigin._(
        base: base,
        strands: options,
        values: {..._strings(options.toJson()), ...colour},
        locked: {if (thumbLock != null) 'thumb'},
        reasons: {'thumb': ?thumbLock},
      );
    // A scene is pictures on the flat bar; its line only shows on the arc.
    // Nothing the user could change would change the scene.
    case spec.SceneTrack():
      final options = FlatSeekOptions(
        thumb: thumbLock == null ? SeekThumb.bar : SeekThumb.none,
        effect: FlatEffect.off,
      );
      final values = <String, String>{..._strings(options.toJson()), ...colour};
      return SkinStyleOrigin._(
        base: base,
        flat: options,
        values: values,
        locked: {...options.toJson().keys, 'colour'},
        reasons: {'effect': LockReason.skinEffects, 'thumb': ?thumbLock},
      );
    case spec.FlatTrack():
      final line = track;
      final options = FlatSeekOptions(
        thickness: line.thickness,
        stroke: line.stroke,
        thumb: thumbLock == null ? line.thumb : SeekThumb.none,
        effect: FlatEffect.off,
      );
      return SkinStyleOrigin._(
        base: base,
        flat: options,
        values: {..._strings(options.toJson()), ...colour},
        locked: {'effect', if (thumbLock != null) 'thumb'},
        reasons: {'effect': LockReason.skinEffects, 'thumb': ?thumbLock},
      );
  }
}

Map<String, String> _strings(Map<String, Object?> json) => {
  for (final e in json.entries) e.key: e.value! as String,
};

StrandsCount strandsCountOf(int count) => switch (count) {
  2 => StrandsCount.two,
  3 => StrandsCount.three,
  _ => StrandsCount.four,
};
