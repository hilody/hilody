import '../../platform/domain/setting.dart';
import '../../plugins/domain/package/seekbar_spec.dart'
    show
        FlatStroke,
        FlatThickness,
        SeekThumb,
        SquiggleAmplitude,
        SquiggleMotion,
        SquiggleWavelength,
        WaveDensity,
        WaveRest;

export '../../plugins/domain/package/seekbar_spec.dart'
    show
        FlatStroke,
        FlatThickness,
        SeekThumb,
        SquiggleAmplitude,
        SquiggleMotion,
        SquiggleWavelength,
        WaveDensity,
        WaveRest;

enum WaveFeedback { jelly, lens, off }

enum StrandsCount {
  two(2),
  three(3),
  four(4);

  const StrandsCount(this.value);

  final int value;
}

enum FlatEffect { off, shine, comet, sparks }

/// One field of an options map: the value of [map] under [key] when it names
/// a member of [values], else [fallback]. A bad field never affects the
/// others.
T enumFieldOr<T extends Enum>(
  List<T> values,
  Map<String, Object?> map,
  String key,
  T fallback,
) {
  try {
    return enumByName(values, map[key]);
  } on FormatException {
    return fallback;
  }
}

Map<String, Object?> _asMap(Object? json) {
  if (json is Map) {
    return {for (final e in json.entries) e.key.toString(): e.value};
  }
  throw FormatException('not an options map: $json');
}

/// Options of the four wave kinds (bars, dots, line, mirror).
class WaveSeekOptions {
  const WaveSeekOptions({
    this.density = WaveDensity.mid,
    this.rest = WaveRest.dim,
    this.feedback = WaveFeedback.off,
  });

  static const defaults = WaveSeekOptions();

  final WaveDensity density;
  final WaveRest rest;
  final WaveFeedback feedback;

  bool get isDefault => this == defaults;

  WaveSeekOptions copyWith({
    WaveDensity? density,
    WaveRest? rest,
    WaveFeedback? feedback,
  }) => WaveSeekOptions(
    density: density ?? this.density,
    rest: rest ?? this.rest,
    feedback: feedback ?? this.feedback,
  );

  factory WaveSeekOptions.fromJson(Object? json) {
    final m = _asMap(json);
    return WaveSeekOptions(
      density: enumFieldOr(WaveDensity.values, m, 'density', defaults.density),
      rest: enumFieldOr(WaveRest.values, m, 'rest', defaults.rest),
      feedback: enumFieldOr(
        WaveFeedback.values,
        m,
        'feedback',
        defaults.feedback,
      ),
    );
  }

  Map<String, Object?> toJson() => {
    'density': density.name,
    'rest': rest.name,
    'feedback': feedback.name,
  };

  @override
  bool operator ==(Object other) =>
      other is WaveSeekOptions &&
      other.density == density &&
      other.rest == rest &&
      other.feedback == feedback;

  @override
  int get hashCode => Object.hash(density, rest, feedback);
}

/// Options of the squiggle kind.
class SquiggleSeekOptions {
  const SquiggleSeekOptions({
    this.amplitude = SquiggleAmplitude.mid,
    this.wavelength = SquiggleWavelength.mid,
    this.motion = SquiggleMotion.drift,
    this.thumb = SeekThumb.bar,
  });

  static const defaults = SquiggleSeekOptions();

  final SquiggleAmplitude amplitude;
  final SquiggleWavelength wavelength;
  final SquiggleMotion motion;
  final SeekThumb thumb;

  bool get isDefault => this == defaults;

  SquiggleSeekOptions copyWith({
    SquiggleAmplitude? amplitude,
    SquiggleWavelength? wavelength,
    SquiggleMotion? motion,
    SeekThumb? thumb,
  }) => SquiggleSeekOptions(
    amplitude: amplitude ?? this.amplitude,
    wavelength: wavelength ?? this.wavelength,
    motion: motion ?? this.motion,
    thumb: thumb ?? this.thumb,
  );

  factory SquiggleSeekOptions.fromJson(Object? json) {
    final m = _asMap(json);
    return SquiggleSeekOptions(
      amplitude: enumFieldOr(
        SquiggleAmplitude.values,
        m,
        'amplitude',
        defaults.amplitude,
      ),
      wavelength: enumFieldOr(
        SquiggleWavelength.values,
        m,
        'wavelength',
        defaults.wavelength,
      ),
      motion: enumFieldOr(SquiggleMotion.values, m, 'motion', defaults.motion),
      thumb: enumFieldOr(SeekThumb.values, m, 'thumb', defaults.thumb),
    );
  }

  Map<String, Object?> toJson() => {
    'amplitude': amplitude.name,
    'wavelength': wavelength.name,
    'motion': motion.name,
    'thumb': thumb.name,
  };

  @override
  bool operator ==(Object other) =>
      other is SquiggleSeekOptions &&
      other.amplitude == amplitude &&
      other.wavelength == wavelength &&
      other.motion == motion &&
      other.thumb == thumb;

  @override
  int get hashCode => Object.hash(amplitude, wavelength, motion, thumb);
}

/// Options of the flat bar kind.
class FlatSeekOptions {
  const FlatSeekOptions({
    this.thickness = FlatThickness.mid,
    this.stroke = FlatStroke.solid,
    this.thumb = SeekThumb.bar,
    this.effect = FlatEffect.off,
  });

  static const defaults = FlatSeekOptions();

  final FlatThickness thickness;
  final FlatStroke stroke;
  final SeekThumb thumb;
  final FlatEffect effect;

  bool get isDefault => this == defaults;

  FlatSeekOptions copyWith({
    FlatThickness? thickness,
    FlatStroke? stroke,
    SeekThumb? thumb,
    FlatEffect? effect,
  }) => FlatSeekOptions(
    thickness: thickness ?? this.thickness,
    stroke: stroke ?? this.stroke,
    thumb: thumb ?? this.thumb,
    effect: effect ?? this.effect,
  );

  factory FlatSeekOptions.fromJson(Object? json) {
    final m = _asMap(json);
    return FlatSeekOptions(
      thickness: enumFieldOr(
        FlatThickness.values,
        m,
        'thickness',
        defaults.thickness,
      ),
      stroke: enumFieldOr(FlatStroke.values, m, 'stroke', defaults.stroke),
      thumb: enumFieldOr(SeekThumb.values, m, 'thumb', defaults.thumb),
      effect: enumFieldOr(FlatEffect.values, m, 'effect', defaults.effect),
    );
  }

  Map<String, Object?> toJson() => {
    'thickness': thickness.name,
    'stroke': stroke.name,
    'thumb': thumb.name,
    'effect': effect.name,
  };

  @override
  bool operator ==(Object other) =>
      other is FlatSeekOptions &&
      other.thickness == thickness &&
      other.stroke == stroke &&
      other.thumb == thumb &&
      other.effect == effect;

  @override
  int get hashCode => Object.hash(thickness, stroke, thumb, effect);
}

/// Options of the multi-strand sine wave kind.
class StrandsSeekOptions {
  const StrandsSeekOptions({
    this.count = StrandsCount.four,
    this.amplitude = SquiggleAmplitude.mid,
    this.motion = SquiggleMotion.music,
    this.thumb = SeekThumb.bar,
  });

  static const defaults = StrandsSeekOptions();

  final StrandsCount count;
  final SquiggleAmplitude amplitude;
  final SquiggleMotion motion;
  final SeekThumb thumb;

  bool get isDefault => this == defaults;

  StrandsSeekOptions copyWith({
    StrandsCount? count,
    SquiggleAmplitude? amplitude,
    SquiggleMotion? motion,
    SeekThumb? thumb,
  }) => StrandsSeekOptions(
    count: count ?? this.count,
    amplitude: amplitude ?? this.amplitude,
    motion: motion ?? this.motion,
    thumb: thumb ?? this.thumb,
  );

  factory StrandsSeekOptions.fromJson(Object? json) {
    final m = _asMap(json);
    return StrandsSeekOptions(
      count: enumFieldOr(StrandsCount.values, m, 'count', defaults.count),
      amplitude: enumFieldOr(
        SquiggleAmplitude.values,
        m,
        'amplitude',
        defaults.amplitude,
      ),
      motion: enumFieldOr(SquiggleMotion.values, m, 'motion', defaults.motion),
      thumb: enumFieldOr(SeekThumb.values, m, 'thumb', defaults.thumb),
    );
  }

  Map<String, Object?> toJson() => {
    'count': count.name,
    'amplitude': amplitude.name,
    'motion': motion.name,
    'thumb': thumb.name,
  };

  @override
  bool operator ==(Object other) =>
      other is StrandsSeekOptions &&
      other.count == count &&
      other.amplitude == amplitude &&
      other.motion == motion &&
      other.thumb == thumb;

  @override
  int get hashCode => Object.hash(count, amplitude, motion, thumb);
}
