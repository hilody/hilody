import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support/online_playback_live.dart' show liveRun;
import 'support/online_refresh_rig.dart';
import 'support/online_refresh_steps.dart';

/// Mid-track failures of the loopback proxy on the real engine (libmpv),
/// against the hermetic https fixture (hosts `*.example.test`, a fake plugin
/// runner whose `stream` answers a `sig` that a fresh run bumps).
///
/// Steps (each prints `[online-it] R<n>: ...` for the report):
/// R1 a body reset in the middle reconnects at the byte offset; R2 a dead
/// link costs exactly one fresh run; R3 a link close to its expiry is
/// refreshed early (throttled fixture); R5 a refused fresh link cuts the
/// track with a held `http-403` record: it is skipped with a `TrackFailed` and
/// the next entry plays, never a natural end; every GET after the cut is
/// logged. `online_cut_rule_test.dart` covers the network cut.
/// A long pause is covered by the unit tests: mpv's own cache reads the whole
/// fixture at once, so the body is never paused here.
///
/// Run (Linux): `it-prepare.sh <ref> linux online_proxy_refresh_test.dart`,
/// then `it-run.sh <artifact>`.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('hermetic', skip: !Platform.isLinux || liveRun, () {
    testWidgets('the proxy recovers a cut or expired stream', (tester) async {
      final rig = await RefreshRig.start(tester);
      await r1Reconnect(rig);
      await r2Forbidden(rig);
      await r3EarlyExpiry(rig);
      await r5Dead(rig);
      checkLogHygiene(rig);
    }, timeout: const Timeout(Duration(minutes: 8)));
  });
}
