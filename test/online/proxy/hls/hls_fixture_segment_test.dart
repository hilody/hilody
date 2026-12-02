import 'package:flutter_test/flutter_test.dart';

import '../../../../integration_test/support/online_hls_fixture.dart';
import 'support/fmp4_segment_builder.dart';

void main() {
  test('the patched segment is byte for byte the built one', () {
    for (final k in [0, 1, 59, 299, 370]) {
      expect(
        hlsSegment(k),
        buildSegment(
          tfdt: k * hlsSegmentTicks,
          frames: hlsFramesPerSegment,
          frameBytes: 1500,
        ),
        reason: 'segment $k',
      );
    }
  });
}
