import 'dart:math' as math;
import 'dart:typed_data';

/// Bands per frame: thirds of an octave, three around each band of a 10-band
/// equalizer (31.25 Hz up to 16 kHz).
const spectrumBandCount = 30;

/// Frames per second; frame `n` stands for the time `n / 30` s.
const spectrumFrameRate = 30;

/// Silence, in dBFS.
const spectrumFloorDb = -96.0;

/// Centre frequency of [band], Hz.
double spectrumBandHz(int band) =>
    31.25 * math.pow(2, (band - 1) / 3).toDouble();

/// What the bars behind the equalizer curve span, dB. Measured on broadband
/// material at -18..-11 LUFS, this fills about half of the graph.
const _barFloorDb = -42.0;
const _barCeilDb = 6.0;

/// Music thins out towards the top: 3 dB per octave is added for the eye.
const _barTiltDbPerBand = 1.0;

/// How tall the bar of [band] is, 0..1 of the plot: the track's level plus
/// what the equalizer adds there ([eqDb]).
double spectrumBarHeight(double levelDb, double eqDb, int band) =>
    ((levelDb + eqDb + band * _barTiltDbPerBand - _barFloorDb) /
            (_barCeilDb - _barFloorDb))
        .clamp(0.0, 1.0);

/// How many dB one unit of [spectrumBarHeight] stands for.
const spectrumBarRangeDb = _barCeilDb - _barFloorDb;

/// The next height of a bar at [shown] heading for [target] after [seconds]:
/// up at once, down by 18 % of the way per 1/60 s, at any frame rate.
double spectrumBarFall(double shown, double target, double seconds) =>
    target >= shown
    ? target
    : target + (shown - target) * math.pow(0.82, seconds * 60).toDouble();

/// The band levels of one track over time.
class Spectrum {
  const Spectrum(this.bands, this.durationMs);

  /// [spectrumBandCount] bytes per frame, 0..255 standing for
  /// [spectrumFloorDb]..0 dBFS.
  final Uint8List bands;

  final int durationMs;

  /// The level of each band in dBFS at [position], between the two frames
  /// around it. Silence before the track and from its end on.
  ///
  /// Written into [into] when given, so a caller drawing every frame does not
  /// allocate.
  Float32List levelsAt(Duration position, [Float32List? into]) {
    final out = into ?? Float32List(spectrumBandCount);
    final frames = bands.length ~/ spectrumBandCount;
    final us = position.inMicroseconds;
    if (us < 0 || us >= durationMs * 1000 || frames == 0) {
      return out..fillRange(0, out.length, spectrumFloorDb);
    }
    final at = us * spectrumFrameRate / Duration.microsecondsPerSecond;
    final first = at.floor().clamp(0, frames - 1);
    final second = (first + 1).clamp(0, frames - 1);
    final share = (at - first).clamp(0.0, 1.0);
    for (var i = 0; i < spectrumBandCount; i++) {
      final a = bands[first * spectrumBandCount + i];
      final b = bands[second * spectrumBandCount + i];
      out[i] = spectrumFloorDb - (a + (b - a) * share) * spectrumFloorDb / 255;
    }
    return out;
  }
}

/// A spectrum job running in the native library.
typedef SpectrumRun = ({Future<Spectrum> result, void Function() cancel});

/// Starts a native spectrum job for the file at a path. The result throws the
/// library's error on failure.
typedef SpectrumStarter = SpectrumRun Function(String path);
