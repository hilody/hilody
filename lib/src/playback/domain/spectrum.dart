import 'dart:typed_data';

/// Bands per frame: thirds of an octave, three around each band of a 10-band
/// equalizer (31.25 Hz up to 16 kHz).
const spectrumBandCount = 30;

/// Frames per second; frame `n` stands for the time `n / 30` s.
const spectrumFrameRate = 30;

/// Silence, in dBFS.
const spectrumFloorDb = -96.0;

/// The band levels of one track over time.
class Spectrum {
  const Spectrum(this.bands, this.durationMs);

  /// [spectrumBandCount] bytes per frame, 0..255 standing for
  /// [spectrumFloorDb]..0 dBFS.
  final Uint8List bands;

  final int durationMs;

  /// The level of each band in dBFS at [position], between the two frames
  /// around it. Silence before the track and from its end on.
  Float32List levelsAt(Duration position) {
    final out = Float32List(spectrumBandCount);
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
