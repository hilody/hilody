import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support/online_detail_live.dart';
import 'support/online_detail_steps.dart';
import 'support/online_detail_variants.dart';
import 'support/online_detail_walk.dart';

/// Self-check of the album and artist pages: the walk (card, play, ♥, row
/// and card menus, Thêm vào… and the immediate save with undo, artist chip,
/// shuffle, Radio, copy link, back), every whole-page state, the 500-row
/// album with its footer, the paged save dialog, and 200 % text, on the
/// mobile 412 x 915 and desktop 1280 x 800 windows, light and dark, as
/// screenshots; plus the cost lines `MEASURE card_to_page_ms` and
/// `MEASURE row_to_play_ms`; with `LIVE=1` (Linux only) the real Audius album
/// and artist pages.
///
/// The source is scripted (`FakePluginRunner`, all JSON in
/// `support/online_detail_data.dart`), so nothing depends on a network or on
/// files outside the app (the Android run reads no `test/` file). Screenshots
/// are for comparing with `mockups/screens/10-online.md` by eye and never
/// fail a check; the assertions are about state.
///
/// Environment (`--dart-define=NAME=value` on Android):
/// - `SHOT_DIR`: folder that gets `{mobile,desktop}/detail-<name>-<light|dark>.png`.
///   Without it every PNG is printed as `KSHOT` lines.
/// - `SHELLS=mobile`, `MODES=light`: run only those windows / themes.
/// - `ONLY=walk,states,paging,save,text`: run only those groups.
/// - `LIVE=1`: also run the live check. Linux only. Needs the plugins clone
///   served at `http://localhost:8765/plugins.json`
///   (`python3 -m http.server 8765` in `kanaru-plugins/`) and network.
///
/// Run: `it-prepare.sh <ref> linux online_detail_selfcheck_test.dart`
/// then `it-run.sh --timeout 900 <dir>` (see `parallel-worktrees.md`).
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  for (final shell in const [mobileShell, desktopShell]) {
    if (_onlyShells.isNotEmpty && !_onlyShells.contains(shell.name)) continue;
    for (final b in const [Brightness.light, Brightness.dark]) {
      if (_onlyModes.isNotEmpty && !_onlyModes.contains(modeName(b))) continue;
      final tag = '${shell.name} ${modeName(b)}';
      testWidgets('walk, $tag', skip: !_runs('walk'), (tester) async {
        await walkDetailPages(tester, shell, b);
      });
      testWidgets('states, $tag', skip: !_runs('states'), (tester) async {
        await detailStates(tester, shell, b);
      });
      testWidgets('paging, $tag', skip: !_runs('paging'), (tester) async {
        await detailPaging(tester, shell, b);
      });
      testWidgets('save dialog, $tag', skip: !_runs('save'), (tester) async {
        await detailSaveDialog(tester, shell, b);
      });
    }
  }

  testWidgets('200 % text, mobile', skip: !_runs('text'), (tester) async {
    for (final b in const [Brightness.light, Brightness.dark]) {
      await detailLargeText(tester, mobileShell, b);
    }
  });

  testWidgets(
    'live: the Audius album and artist pages show rows and play one',
    (tester) async {
      await liveDetailPages(tester);
    },
    skip: !liveEnabled || !_isLinux,
  );
}

/// `--dart-define=SHELLS=mobile` and `MODES=light` narrow an Android run
/// (the phone log carries every screenshot, so it takes a subset).
const _onlyShells = String.fromEnvironment('SHELLS');
const _onlyModes = String.fromEnvironment('MODES');

/// `ONLY=walk,states` (environment on Linux, `--dart-define` on Android) runs
/// only those groups: walk, states, paging, save, text.
const _onlyGroups = String.fromEnvironment('ONLY');

bool _runs(String group) {
  final only = _onlyGroups.isNotEmpty
      ? _onlyGroups
      : (Platform.environment['ONLY'] ?? '');
  return only.isEmpty || only.split(',').contains(group);
}

bool get _isLinux => defaultTargetPlatform == TargetPlatform.linux;
