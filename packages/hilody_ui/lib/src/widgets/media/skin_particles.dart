import 'dart:math' as math;
import 'dart:typed_data';

import 'k_seek_frozen_time.dart';
import 'k_seek_skin.dart';

/// Longest step one frame may advance the particles, in seconds.
const double skinMaxStep = 0.05;

/// Floats per particle: x, y, vx, vy, age, life, rotation, spin.
const int skinParticleStride = 8;

/// The particles of one emitter: a fixed pool of [skinMaxParticles] in one
/// [Float32List], filled by [step], drawn by the overlay. No allocation per
/// frame; the random numbers come from a seeded xorshift so a test can replay
/// them. Positions are band-relative dp; a particle lives where it was
/// dropped and does not follow the position.
class SkinParticles {
  SkinParticles({int seed = 0x2545F491})
    : _initialSeed = seed == 0 ? 1 : seed,
      _state = seed == 0 ? 1 : seed;

  final Float32List data = Float32List(skinMaxParticles * skinParticleStride);
  final int _initialSeed;
  int _state;

  /// Live particles; the first [count] slots of [data].
  int count = 0;

  /// The clock time of the last [step] (the overlay derives dt from it).
  double lastTime = 0;

  // Cached frozen warm-up inputs so repeated paints at the same frozen time
  // keep the exact same particle state without stepping again.
  double? _warmedTime;
  double? _warmedX;
  double? _warmedY;
  KSkinEmitter? _warmedEmitter;
  double? _warmedRate;
  double? _warmedSpread;

  /// A number in [0, 1).
  double nextDouble() {
    var x = _state;
    x ^= (x << 13) & 0xFFFFFFFF;
    x ^= x >>> 17;
    x ^= (x << 5) & 0xFFFFFFFF;
    _state = x & 0xFFFFFFFF;
    return _state / 0x100000000;
  }

  double _in((double, double) range) =>
      range.$1 + nextDouble() * (range.$2 - range.$1);

  void clear() {
    count = 0;
    _clearWarmCache();
  }

  void _clearWarmCache() {
    _warmedTime = null;
    _warmedX = null;
    _warmedY = null;
    _warmedEmitter = null;
    _warmedRate = null;
    _warmedSpread = null;
  }

  /// Clears live particles and restores the PRNG seed and clock time to zero.
  void reset() {
    count = 0;
    _state = _initialSeed;
    lastTime = 0;
    _clearWarmCache();
  }

  /// Deterministically simulates particles from 0 to [targetTime] in
  /// [stepSize]-second steps (default [skinMaxStep] = 0.05 s) and sets
  /// [lastTime] to [targetTime].
  ///
  /// Throws [ArgumentError] if [targetTime] is non-finite, negative, or exceeds
  /// [kSeekMaxFrozenTime], or if [stepSize] is non-finite or `<= 0`. Caps the
  /// simulation to at most [kSeekMaxWarmUpSteps] steps.
  void warmUpTo(
    double targetTime,
    KSkinEmitter emitter, {
    required double x,
    required double y,
    double stepSize = skinMaxStep,
    double rateScale = 1,
    double spread = 0,
  }) {
    final end = validateSeekFrozenTime(targetTime);
    if (!stepSize.isFinite || stepSize <= 0) {
      throw ArgumentError.value(stepSize, 'stepSize', 'Must be finite and > 0');
    }
    reset();
    if (end > 0) {
      final dt = math.min(stepSize, skinMaxStep);
      final fullSteps = (end / dt).floor();
      if (fullSteps < kSeekMaxWarmUpSteps) {
        var elapsed = 0.0;
        for (var i = 0; i < fullSteps; i++) {
          step(
            dt,
            emitter,
            spawn: true,
            x: x,
            y: y,
            rateScale: rateScale,
            spread: spread,
          );
          elapsed += dt;
        }
        final remaining = end - elapsed;
        if (remaining > 1e-9) {
          step(
            remaining,
            emitter,
            spawn: true,
            x: x,
            y: y,
            rateScale: rateScale,
            spread: spread,
          );
        }
      } else {
        final cappedDt = end / kSeekMaxWarmUpSteps;
        for (var i = 0; i < kSeekMaxWarmUpSteps; i++) {
          step(
            cappedDt,
            emitter,
            spawn: true,
            x: x,
            y: y,
            rateScale: rateScale,
            spread: spread,
          );
        }
      }
    }
    lastTime = end;
    _warmedTime = end;
    _warmedX = x;
    _warmedY = y;
    _warmedEmitter = emitter;
    _warmedRate = rateScale;
    _warmedSpread = spread;
  }

  /// Runs [warmUpTo] unless already warmed up for the exact same frozen inputs.
  void warmUpIfNeeded(
    double targetTime,
    KSkinEmitter emitter, {
    required double x,
    required double y,
    double stepSize = skinMaxStep,
    double rateScale = 1,
    double spread = 0,
  }) {
    final end = validateSeekFrozenTime(targetTime);
    if (_warmedSpread == spread &&
        _warmedRate == rateScale &&
        _warmedTime == end &&
        _warmedX == x &&
        _warmedY == y &&
        identical(_warmedEmitter, emitter)) {
      return;
    }
    warmUpTo(
      end,
      emitter,
      x: x,
      y: y,
      stepSize: stepSize,
      rateScale: rateScale,
      spread: spread,
    );
  }

  /// Moves every particle by [dt] seconds (at most [skinMaxStep]), drops the
  /// dead, and, when [spawn], may drop one at ([x], [y]): with probability
  /// `dt * rate` per frame (the emitter's rate times [rateScale], capped at
  /// [skinMaxRate]). With a [spread] it appears anywhere from [x] to
  /// [x] + [spread].
  void step(
    double dt,
    KSkinEmitter emitter, {
    required bool spawn,
    required double x,
    required double y,
    double rateScale = 1,
    double spread = 0,
  }) {
    final step = dt.clamp(0.0, skinMaxStep);
    var i = 0;
    while (i < count) {
      final o = i * skinParticleStride;
      data[o + 4] += step;
      if (data[o + 4] >= data[o + 5]) {
        // Swap the last live one in; its turn comes next.
        count--;
        if (i != count) {
          final last = count * skinParticleStride;
          for (var k = 0; k < skinParticleStride; k++) {
            data[o + k] = data[last + k];
          }
        }
        continue;
      }
      data[o] += data[o + 2] * step;
      data[o + 1] += data[o + 3] * step;
      data[o + 6] += data[o + 7] * step;
      i++;
    }
    final rate = math.min(emitter.rate * rateScale, skinMaxRate);
    if (spawn &&
        count < skinMaxParticles &&
        step > 0 &&
        nextDouble() < step * rate) {
      final o = count * skinParticleStride;
      final life = _in(emitter.life).clamp(skinMinLife, skinMaxLife);
      // No number is drawn without a spread: the others stay as they were.
      data[o] = spread > 0 ? x + nextDouble() * spread : x;
      data[o + 1] = y;
      data[o + 2] = _in(emitter.velocityX)
          .clamp(-skinVelocityLimit, skinVelocityLimit);
      data[o + 3] = _in(emitter.velocityY)
          .clamp(-skinVelocityLimit, skinVelocityLimit);
      data[o + 4] = 0;
      data[o + 5] = life;
      data[o + 6] = 0;
      data[o + 7] = _in(emitter.spin).clamp(-skinSpinLimit, skinSpinLimit);
      count++;
    }
  }
}
