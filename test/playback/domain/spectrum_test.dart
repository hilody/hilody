import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/spectrum.dart';

/// Two frames: every band 0 then 255; band 1 stays at 255.
Spectrum _twoFrames() {
  final bands = Uint8List(2 * spectrumBandCount)
    ..fillRange(spectrumBandCount, 2 * spectrumBandCount, 255)
    ..[1] = 255;
  return Spectrum(bands, 100);
}

void main() {
  test('a byte maps the floor to 0 dBFS', () {
    final s = _twoFrames();
    final first = s.levelsAt(Duration.zero);
    expect(first, hasLength(spectrumBandCount));
    expect(first[0], -96);
    expect(first[1], 0);
  });

  test('between two frames the level is interpolated', () {
    // Frame 1 is at 1/30 s; half way there is half way in dB.
    final levels = _twoFrames().levelsAt(const Duration(microseconds: 16667));
    expect(levels[0], closeTo(-48, 0.1));
    expect(levels[1], 0);
  });

  test('after the last frame the track keeps it until its end', () {
    expect(_twoFrames().levelsAt(const Duration(milliseconds: 99))[0], 0);
  });

  test('outside the track is silence', () {
    final s = _twoFrames();
    for (final position in const [
      Duration(microseconds: -1),
      Duration(milliseconds: 100),
      Duration(minutes: 1),
    ]) {
      expect(s.levelsAt(position), everyElement(-96), reason: '$position');
    }
  });

  test('levelsAt writes into the buffer it is given', () {
    final into = Float32List(spectrumBandCount);
    expect(_twoFrames().levelsAt(Duration.zero, into), same(into));
    expect(into[0], -96);
  });

  test('a bar adds the level, the equalizer and the tilt, inside the plot', () {
    final base = spectrumBarHeight(-18, 0, 0);
    expect(base, closeTo(0.5, 1e-9));
    expect(spectrumBarHeight(-12, 0, 0), closeTo(base + 6 / 48, 1e-9));
    expect(spectrumBarHeight(-18, 6, 0), closeTo(base + 6 / 48, 1e-9));
    // Three bands are an octave: 3 dB.
    expect(spectrumBarHeight(-18, 0, 3), closeTo(base + 3 / 48, 1e-9));
    expect(spectrumBarHeight(-96, 0, 29), 0);
    expect(spectrumBarHeight(0, 12, 29), 1);
  });

  test('a bar rises at once and falls the same at 60 and 120 Hz', () {
    expect(spectrumBarFall(0.1, 0.9, 1 / 60), 0.9);
    expect(spectrumBarFall(1, 0, 1 / 60), closeTo(0.82, 1e-9));
    var fast = 1.0, slow = 1.0;
    for (var i = 0; i < 12; i++) {
      fast = spectrumBarFall(fast, 0.2, 1 / 120);
    }
    for (var i = 0; i < 6; i++) {
      slow = spectrumBarFall(slow, 0.2, 1 / 60);
    }
    expect(fast, closeTo(slow, 1e-9));
  });

  test('the band centres sit three around each equalizer band', () {
    expect(spectrumBandHz(1), 31.25);
    expect(spectrumBandHz(4), 62.5);
    expect(spectrumBandHz(28), 16000);
  });
}
