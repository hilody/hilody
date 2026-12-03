import 'package:integration_test/integration_test.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/online_playback_live.dart' show liveRun;
import 'support/online_sources_live.dart';

/// Every streaming plugin of the served plugins clone (not SoundCloud, which
/// `online_hls_test.dart` covers; not NicoNico, Subsonic) through the shared
/// proxy and engine: install or reuse, search, open, seek to 50 %, hand-over
/// to the next entry, proxy log hygiene; plus a local file check (play, seek,
/// next). Needs the plugins clone served (`python3 -m http.server 8765`) and
/// `LIVE=1` (Linux) or `--dart-define=LIVE=true` (phone, `adb reverse
/// tcp:8765 tcp:8765`). Every `[online-sources-it]` line is for the report.
///
/// Run: `it-prepare.sh <ref> linux online_sources_test.dart`, then `it-run.sh`.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  group('live', skip: !liveRun, () {
    testWidgets(
      'every streaming source plays through the proxy and the engine',
      sourcesLive,
      timeout: const Timeout(Duration(minutes: 60)),
    );
  });
}
