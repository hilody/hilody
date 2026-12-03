import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/data/proxy/hls/flat_layout.dart';
import 'package:kanaru/src/online/data/proxy/hls/fmp4_init_check.dart';
import 'package:kanaru/src/online/data/proxy/hls/fmp4_segment_check.dart';

import 'support/fmp4_builder.dart';

/// Writes the synthetic media to `$HLS_BUILDER_OUT` so ffprobe / ffmpeg can
/// decode it by hand (`reports/fmp4-builder-check`). Skipped without it.
void main() {
  final out = Platform.environment['HLS_BUILDER_OUT'];

  for (final frameBytes in [1500, 9]) {
    test('writes plain and flattened files, frames of $frameBytes bytes', () {
      const frames = 431; // 10.0078 s at 44.1 kHz
      final init = buildInit();
      final segs = [
        for (var k = 0; k < 3; k++)
          buildSegment(
            tfdt: k * frames * 1024,
            frames: frames,
            frameBytes: frameBytes,
          ),
      ];
      final dir = Directory('$out/f$frameBytes')..createSync(recursive: true);
      final plain = [
        for (final s in segs)
          buildSegment(
            tfdt: segs.indexOf(s) * frames * 1024,
            frames: frames,
            frameBytes: frameBytes,
            styp: false,
            sidx: false,
          ),
      ];
      File('${dir.path}/plain.mp4').writeAsBytesSync(cat([init, ...plain]));

      final facts = checkInit(init);
      final us = (frames * 1024 * 1000000 / 44100).round();
      final layout = FlatLayout.build(facts, [us, us, us]);
      final body = BytesBuilder()..add(layout.header);
      for (var k = 0; k < 3; k++) {
        final c = checkSegment(
          segs[k],
          maxBytes: layout.slotSizeOf(k) - 8,
          expectedTfdt: layout.expectedTfdt(k),
          timescale: facts.timescale,
          extinfUs: us,
          trackId: facts.trackId,
        );
        body
          ..add(c.bytes)
          ..add(layout.freeHeader(k, c.bytes.length))
          ..add(Uint8List(layout.slotSizeOf(k) - c.bytes.length - 8));
      }
      expect(body.length, layout.total);
      File('${dir.path}/flat.mp4').writeAsBytesSync(body.takeBytes());
    }, skip: out == null ? 'HLS_BUILDER_OUT not set' : false);
  }
}
