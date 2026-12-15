import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support/online_hls_harness.dart' show liveRun;
import 'support/online_hls_hermetic.dart';
import 'support/online_hls_live.dart';

/// HLS playback through the flattening proxy on the real engine (libmpv).
///
/// `hermetic`: fake SoundCloud-shaped and Niconico-shaped streams from an https
/// fixture (hosts `*.example.test`): open and pins, a seek, far seeks on a
/// 371-segment mix, gapless, crafted segments, an expiring link, AES-128
/// encrypted streams (derived IV, explicit IV, wrong key), log hygiene. Linux
/// only until the fixture is tried on the phone: the https fixture and the
/// pinned client run in the app process, which is untested on Android.
///
/// `live`: the real SoundCloud plugin from the served plugins clone
/// (`python3 -m http.server 8765` in `kanaru-plugins`); needs `LIVE=1` (Linux)
/// or `--dart-define=LIVE=true` (phone, with `adb reverse tcp:8765 tcp:8765`).
///
/// Run: `it-prepare.sh <ref> linux online_hls_test.dart`, then `it-run.sh`.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('hermetic', skip: !Platform.isLinux || liveRun, () {
    testWidgets(
      'fake HLS streams play through the proxy',
      hlsHermetic,
      timeout: const Timeout(Duration(minutes: 20)),
    );
  });

  group('live', skip: !liveRun, () {
    testWidgets(
      'SoundCloud HLS plays through the proxy',
      hlsLive,
      timeout: const Timeout(Duration(minutes: 20)),
    );
  });
}
