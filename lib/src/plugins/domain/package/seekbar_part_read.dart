import 'skin_warning.dart';
import 'json_read.dart';
import 'package_problem.dart';
import 'seekbar_field_read.dart';
import 'seekbar_limits.dart';
import 'seekbar_spec.dart';

const _motionKeys = {'bob', 'sway', 'bounce', 'pulse', 'grow'};
const _spriteKeys = {
  'image',
  'frames',
  'fps',
  'size',
  'anchor',
  'tint',
  'paused',
  'loop',
  ..._motionKeys,
};
const _lottieKeys = {
  'lottie',
  'size',
  'anchor',
  'recolor',
  'paused',
  ..._motionKeys,
};
const _emitterKeys = {
  'image',
  'tint',
  'size',
  'rate',
  'life',
  'velocity',
  'spin',
  'fade',
  'follow',
  'area',
};

/// Reads `seekbar.thumb`. A Lottie thumb's file is checked against the
/// Lottie rules with the assets (`lottie_rules.dart`), not here. Lenient:
/// throws for a part that cannot be repaired; the caller drops it.
SeekbarThumb readSeekbarThumb(Object? value, SeekbarFields f) {
  const path = 'seekbar.thumb';
  final raw = asObject(value);
  if (raw == null) invalid(path);
  final lottie = raw.containsKey('lottie');
  if (lottie == raw.containsKey('image')) invalid(path);
  f.noUnknownKeys(raw, lottie ? _lottieKeys : _spriteKeys, path);
  final size = _thumbSize(raw, f, path);
  // Absent gives the default; a present `null` is a wrong value (strict
  // refuses it, lenient falls back to the default).
  final anchor = raw.containsKey('anchor')
      ? f.pair(
          raw['anchor'],
          '$path.anchor',
          lo: seekbarAnchorRange.min,
          hi: seekbarAnchorRange.max,
          fallback: seekbarDefaultAnchor,
        )
      : seekbarDefaultAnchor;
  final bob = f.motion(
    raw,
    'bob',
    path,
    amount: seekbarBobRange,
    seconds: seekbarBobSecondsRange,
  );
  final sway = f.motion(
    raw,
    'sway',
    path,
    amount: seekbarSwayRange,
    seconds: seekbarBobSecondsRange,
  );
  final bounce = f.motion(
    raw,
    'bounce',
    path,
    amount: seekbarBounceRange,
    seconds: seekbarBounceSecondsRange,
  );
  final pulse = f.number(
    raw,
    'pulse',
    path,
    lo: seekbarPulseRange.min,
    hi: seekbarPulseRange.max,
    fallback: seekbarPulseRange.min,
  );
  final shares = raw.containsKey('grow')
      ? f.pair(
          raw['grow'],
          '$path.grow',
          lo: seekbarGrowRange.min,
          hi: seekbarGrowRange.max,
          fallback: seekbarNoGrow,
        )
      : seekbarNoGrow;
  final grow = (shares[0], shares[1]);
  if (lottie) {
    return _lottie(raw, f, size, anchor, bob, sway, bounce, pulse, grow);
  }
  final image = _asset(raw['image'], seekbarImageAsset, '$path.image');
  final frames = f.integer(
    raw,
    'frames',
    path,
    lo: seekbarFramesRange.min,
    hi: seekbarFramesRange.max,
    fallback: 1,
  );
  return SpriteThumb(
    image: image,
    width: size[0],
    height: size[1],
    anchorX: anchor[0],
    anchorY: anchor[1],
    bob: bob,
    sway: sway,
    bounce: bounce,
    pulse: pulse,
    grow: grow,
    frames: frames,
    fps: f.integer(
      raw,
      'fps',
      path,
      lo: seekbarFpsRange.min,
      hi: seekbarFpsRange.max,
      fallback: seekbarDefaultFps,
    ),
    tint: f.optionalColour(raw, 'tint', path),
    paused: f.integer(raw, 'paused', path, lo: 0, hi: frames - 1, fallback: 0),
    loop: _loop(raw, f, frames),
  );
}

/// `loop: [first, last]` of a sprite of [frames] frames. Strict refuses a
/// wrong value; lenient drops it (every frame plays) with one warning.
(int, int)? _loop(JsonObject raw, SeekbarFields f, int frames) {
  if (!raw.containsKey('loop')) return null;
  const path = 'seekbar.thumb.loop';
  var problem = SkinWarningProblem.wrongType;
  if (raw['loop'] case [final int first, final int last]) {
    if (first >= 0 && first <= last && last < frames) return (first, last);
    problem = first > last
        ? SkinWarningProblem.reversedRange
        : SkinWarningProblem.outOfRange;
  }
  if (f.strict) invalid(path);
  final ranged = problem == SkinWarningProblem.outOfRange;
  f.warn(
    SkinWarning(
      path: path,
      problem: problem,
      expectedType: problem == SkinWarningProblem.wrongType
          ? SkinExpectedType.numberPair
          : null,
      min: ranged ? 0 : null,
      max: ranged ? frames - 1 : null,
      fallback: SkinWarningFallback.defaultValue,
    ),
  );
  return null;
}

SeekbarThumb _lottie(
  JsonObject raw,
  SeekbarFields f,
  List<double> size,
  List<double> anchor,
  SeekbarMotion? bob,
  SeekbarMotion? sway,
  SeekbarMotion? bounce,
  double pulse,
  (double, double) grow,
) {
  const path = 'seekbar.thumb';
  final file = _asset(raw['lottie'], seekbarLottieAsset, '$path.lottie');
  final recolor = <String, SkinColor>{};
  if (raw.containsKey('recolor')) {
    final map = asObject(raw['recolor']);
    if (map == null) invalid('$path.recolor');
    for (final e in map.entries) {
      final c = f.colour(
        e.value,
        '$path.recolor.${e.key}',
        warningPath: '$path.recolor',
      );
      if (c != null) recolor[e.key] = c;
    }
  }
  final paused = raw['paused'];
  int? pausedFrame = 0;
  if (paused == 'freeze') {
    pausedFrame = null;
  } else if (raw.containsKey('paused')) {
    pausedFrame = paused is int && paused >= 0
        ? paused
        : f.refuse(
            '$path.paused',
            0,
            warning: () => const SkinWarning(
              path: '$path.paused',
              problem: SkinWarningProblem.wrongType,
              expectedType: SkinExpectedType.pausedFrame,
              fallback: SkinWarningFallback.value,
              replacement: 0,
            ),
          );
  }
  return LottieThumb(
    lottie: file,
    width: size[0],
    height: size[1],
    anchorX: anchor[0],
    anchorY: anchor[1],
    bob: bob,
    sway: sway,
    bounce: bounce,
    pulse: pulse,
    grow: grow,
    recolor: Map.unmodifiable(recolor),
    pausedFrame: pausedFrame,
  );
}

/// Reads `seekbar.emitter`; same strict / lenient contract as the thumb.
SeekbarEmitter readSeekbarEmitter(Object? value, SeekbarFields f) {
  const path = 'seekbar.emitter';
  final raw = asObject(value);
  if (raw == null) invalid(path);
  f.noUnknownKeys(raw, _emitterKeys, path);
  final image = _asset(raw['image'], seekbarImageAsset, '$path.image');
  final size = _emitterSize(raw, f, path);
  for (final key in const ['rate', 'life', 'velocity']) {
    if (!raw.containsKey(key)) invalid('$path.$key');
  }
  final rawRate = raw['rate'];
  if (rawRate is! num || !rawRate.isFinite) invalid('$path.rate');
  if (f.strict && (rawRate <= 0 || rawRate > emitterRateRange.max)) {
    invalid('$path.rate');
  }
  final double rate;
  if (f.strict) {
    rate = rawRate.toDouble();
  } else {
    final rawDouble = rawRate.toDouble();
    final clamped = rawDouble
        .clamp(emitterRateRange.min, emitterRateRange.max)
        .toDouble();
    if (clamped != rawDouble) {
      f.warn(
        SkinWarning(
          path: '$path.rate',
          problem: SkinWarningProblem.outOfRange,
          min: emitterRateRange.min,
          max: emitterRateRange.max,
          fallback: SkinWarningFallback.value,
          replacement: clamped,
        ),
      );
    }
    rate = clamped;
  }
  final life = f.range(
    raw['life'],
    '$path.life',
    lo: f.strict ? 0 : emitterLifeRange.min,
    hi: emitterLifeRange.max,
  );
  if (life[0] <= 0) invalid('$path.life');
  final velocity = asObject(raw['velocity']);
  // Extra keys are refused in strict mode only; lenient ignores them.
  if (velocity == null ||
      (f.strict && velocity.length != 2) ||
      !velocity.containsKey('x') ||
      !velocity.containsKey('y')) {
    invalid('$path.velocity');
  }
  final vx = _velocity(velocity, 'x', f);
  final vy = _velocity(velocity, 'y', f);
  final spin = raw.containsKey('spin')
      ? f.range(
          raw['spin'],
          '$path.spin',
          lo: emitterSpinRange.min,
          hi: emitterSpinRange.max,
        )
      : const [0.0, 0.0];
  return SeekbarEmitter(
    image: image,
    width: size[0],
    height: size[1],
    tint: f.optionalColour(raw, 'tint', path),
    rate: rate,
    lifeMin: life[0],
    lifeMax: life[1],
    velocityXMin: vx[0],
    velocityXMax: vx[1],
    velocityYMin: vy[0],
    velocityYMax: vy[1],
    spinMin: spin[0],
    spinMax: spin[1],
    fade: f.flag(raw, 'fade', path),
    followMusic: _onlyWord(raw, 'follow', 'music', f),
    overBar: _onlyWord(raw, 'area', 'bar', f),
  );
}

/// Whether `seekbar.emitter.<key>` is [word], the one value it takes.
bool _onlyWord(JsonObject raw, String key, String word, SeekbarFields f) {
  final path = 'seekbar.emitter.$key';
  if (!raw.containsKey(key)) return false;
  final v = raw[key];
  if (v == word) return true;
  if (f.strict) invalid(path);
  f.warn(
    SkinWarning(
      path: path,
      problem: v is String
          ? SkinWarningProblem.unknownValue
          : SkinWarningProblem.wrongType,
      expectedType: v is String ? null : SkinExpectedType.string,
      fallback: SkinWarningFallback.defaultValue,
    ),
  );
  return false;
}

List<double> _velocity(JsonObject velocity, String axis, SeekbarFields f) =>
    f.range(
      velocity[axis],
      'seekbar.emitter.velocity.$axis',
      lo: emitterVelocityRange.min,
      hi: emitterVelocityRange.max,
    );

/// Thumb `size` is required: `[w, h]` in dp, 4..32 per side. Strict refuses a
/// value out of range; lenient scales down keeping aspect when over 32 and
/// floors at 4.
List<double> _thumbSize(JsonObject raw, SeekbarFields f, String path) {
  final v = raw['size'];
  const at = 'size';
  if (v is! List || v.length != 2 || v.any((x) => x is! num)) {
    invalid('$path.$at');
  }
  var w = (v[0] as num).toDouble();
  var h = (v[1] as num).toDouble();
  if (!w.isFinite || !h.isFinite) invalid('$path.$at');
  final min = seekbarThumbSizeRange.min;
  final max = seekbarThumbSizeRange.max;
  if (f.strict) {
    if (w < min || h < min) invalid('$path.$at');
    if (w > max || h > max) {
      throw PackageProblemError(
        ThumbTooLarge('$path.$at', width: w, height: h),
      );
    }
    return [w, h];
  }
  final origW = w;
  final origH = h;
  if (w > max || h > max) {
    final scale = max / (w > h ? w : h);
    w *= scale;
    h *= scale;
  }
  final cw = w.clamp(min, max).toDouble();
  final ch = h.clamp(min, max).toDouble();
  if (cw != origW || ch != origH) {
    f.warn(
      SkinWarning(
        path: '$path.$at',
        problem: SkinWarningProblem.outOfRange,
        min: min,
        max: max,
        fallback: SkinWarningFallback.value,
        replacement: List<double>.unmodifiable([cw, ch]),
      ),
    );
  }
  return [cw, ch];
}

/// Particle `size` is required: `[w, h]` in dp, each with its own range.
List<double> _emitterSize(JsonObject raw, SeekbarFields f, String path) {
  final v = raw['size'];
  const at = 'size';
  if (v is! List || v.length != 2 || v.any((x) => x is! num)) {
    invalid('$path.$at');
  }
  return [
    f.numberIn(
      v[0],
      '$path.$at',
      seekbarEmitterSizeWidthRange.min,
      seekbarEmitterSizeWidthRange.max,
      null,
    ),
    f.numberIn(
      v[1],
      '$path.$at',
      seekbarEmitterSizeHeightRange.min,
      seekbarEmitterSizeHeightRange.max,
      null,
    ),
  ];
}

String _asset(Object? v, RegExp pattern, String path) {
  if (v is! String || !pattern.hasMatch(v)) invalid(path);
  return v;
}
