import 'dart:convert';
import 'dart:math' as math;

import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import 'fmp4_builder.dart';
import 'hls_fixtures.dart';
import 'hls_rig.dart';

/// What the expiry tests add to the rig: a second set of links, and a plugin
/// that moves its answer when it is asked to refresh.
extension HlsExpiryRig on HlsRig {
  /// Serves a set of links under [dir]: the same playlist, init and
  /// segments, as a refreshed answer would carry (`seg/<i>.m4s` resolves
  /// below [dir]).
  void serveGeneration(String dir, {int segments = 4}) {
    up.text('$dir/media.m3u8', mediaText(segments: segments));
    up.put('$dir/init.mp4', buildInit());
    for (var k = 0; k < segments; k++) {
      up.put('$dir/seg/$k.m4s', segmentBytes(k));
    }
  }

  /// The plugin answers the playlist at `/media.m3u8` until a run asks
  /// `fresh`; the n-th fresh run answers `dirs[n]` (the last one repeats) and
  /// every later run, fresh or not, answers it too, as the plugin's cache
  /// would. [expiresAtMs] is sent with every answer; [gate] holds a fresh run
  /// before it answers.
  void freshMoves(
    List<String> dirs, {
    int Function()? expiresAtMs,
    Future<void> Function()? gate,
  }) {
    var moved = -1;
    w.runner.on(w.installId, 'music.stream', (request, _) async {
      final input = request.input;
      if (input is Map && input['fresh'] == true) {
        moved = math.min(moved + 1, dirs.length - 1);
        await gate?.call();
      }
      final dir = moved < 0 ? '' : dirs[moved];
      return RunOk(
        jsonEncode({
          'url': 'https://stream.example.test$dir/media.m3u8',
          'mimeType': 'application/vnd.apple.mpegurl',
          'expiresAtMs': ?expiresAtMs?.call(),
        }),
      );
    });
  }

  /// How many runs of `stream.js` asked `fresh`.
  int get freshRuns => w.runner.calls
      .where((c) => c.input is Map && (c.input as Map)['fresh'] == true)
      .length;
}
