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
}
