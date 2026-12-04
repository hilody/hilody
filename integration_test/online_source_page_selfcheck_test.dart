import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support/online_source_page_live.dart';
import 'support/online_source_page_shots.dart';
import 'support/online_source_page_variants.dart';
import 'support/online_source_page_walk.dart';

/// Self-check of the source page (plan U1a): every state of the page on the
/// mobile 412 x 915 and desktop 1280 x 800 windows, light and dark, as
/// screenshots; the walk (tabs, a lazy section in flight, paging, play,
/// refresh, restart); the cost lines `MEASURE tap-to-play` and
/// `MEASURE tab-switch-wait`; and with `LIVE=1` (Linux only) the real Audius
/// page.
///
/// The source is scripted (`FakePluginRunner`, all JSON in
/// `support/online_source_page_data.dart`), so nothing depends on a network
/// or on files outside the app (the Android run reads no `test/` file).
/// Screenshots are for comparing with `mockups/screens/10-online.md` by eye
/// and never fail a check; the assertions are about state.
///
/// Environment (`--dart-define=NAME=value` on Android):
/// - `SHOT_DIR`: folder that gets `{mobile,desktop}/source-<name>-<light|dark>.png`.
///   Without it every PNG is printed as `KSHOT` lines.
/// - `LIVE=1`: also run the live check. Linux only. Needs the plugins clone
///   served at `http://localhost:8765/plugins.json`
///   (`python3 -m http.server 8765` in `kanaru-plugins/`) and network.
///
/// Run: `it-prepare.sh <ref> linux online_source_page_selfcheck_test.dart`
/// then `it-run.sh --timeout 900 <dir>` (see `parallel-worktrees.md`).
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  for (final shell in const [mobileShell, desktopShell]) {
    for (final b in const [Brightness.light, Brightness.dark]) {
      final tag = '${shell.name} ${modeName(b)}';
      testWidgets('walk, $tag', (tester) async {
        await walkSourcePage(tester, shell, b);
      });
      testWidgets('states, $tag', (tester) async {
        await sourcePageVariants(tester, shell, b);
      });
    }
  }

  testWidgets(
    'live: the Audius source page has no bar, shows rows and plays one',
    (tester) async {
      await liveSourcePage(tester);
    },
    skip: !liveEnabled || !_isLinux,
  );
}

bool get _isLinux => defaultTargetPlatform == TargetPlatform.linux;
