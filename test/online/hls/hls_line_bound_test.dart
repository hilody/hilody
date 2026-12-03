import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/hls/hls_lines.dart';
import 'package:kanaru/src/online/domain/hls/hls_limits.dart';
import 'package:kanaru/src/online/domain/hls/hls_refusal.dart';

List<int> _gaps(int count) =>
    utf8.encode('#EXTM3U\n${List.filled(count, '#EXT-X-GAP').join('\n')}\n');

void main() {
  test('more than hlsMaxLines kept lines is tooLarge', () {
    expect(
      () => lexHlsPlaylist(_gaps(hlsMaxLines + 1)),
      throwsA(
        isA<HlsRefusal>().having(
          (e) => e.kind,
          'kind',
          HlsRefusalKind.tooLarge,
        ),
      ),
    );
  });

  test('exactly hlsMaxLines kept lines lexes', () {
    expect(lexHlsPlaylist(_gaps(hlsMaxLines)), hasLength(hlsMaxLines));
  });
}
