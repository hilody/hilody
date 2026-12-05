import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support/online_cut_steps.dart';
import 'support/online_playback_live.dart' show liveRun;
import 'support/online_refresh_rig.dart';

/// What the controller does when an online track is cut in the middle, on the
/// real engine (libmpv) against the hermetic https fixture of
/// `online_proxy_refresh_test.dart`.
///
/// R6b: the network is gone while a track opens: pause on it, offline notice.
/// R6: the network goes away (every upstream dial fails): playback pauses on
/// the cut track at the cut with one notice, and Retry resumes near the cut.
/// R7: a track-level cut with a remote next, reached by playing on: `TrackFailed`,
/// the next entry plays, no end is reported; the wait follows the audio mpv
/// buffered, and H is opened once after mpv's advance or twice after a stall jump.
///
/// Run (Linux): `it-prepare.sh <ref> linux online_cut_rule_test.dart`, then
/// `it-run.sh <artifact>`.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('hermetic', skip: !Platform.isLinux || liveRun, () {
    testWidgets('a cut online track pauses or skips, never ends', (
      tester,
    ) async {
      final rig = await RefreshRig.start(tester);
      await r6bCutWhileOpening(rig);
      await r6NetworkCut(rig);
      await r7TrackCutWithRemoteNext(rig);
    }, timeout: const Timeout(Duration(minutes: 12)));
  });
}
