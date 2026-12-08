import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart' show Brightness;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support/online_rows_column.dart';
import 'support/online_rows_home.dart';
import 'support/online_rows_loading.dart';
import 'support/online_rows_pages.dart';
import 'support/online_rows_ranked.dart';
import 'support/online_rows_rig.dart';
import 'support/online_rows_search.dart';
import 'support/online_rows_shots.dart';

/// Self-check of the online rows and cards after the row-lines and number
/// style change, on the scripted source (no network, no plugin files; all
/// JSON is in `support/online_rows_data.dart`). Each state is asserted
/// (`KMediaCard` and `KGridCard` params, line texts, number marks, the
/// playing and paused marks, the semantics of the playing row) and captured:
///
/// - `home`: source home with its shelves of albums, songs, playlists and
///   artists and a mixed shelf; a song card playing, playing with a ♥,
///   paused and with a ♥ alone; the ranked list (top 3 emphasised, an album
///   with no number that keeps its cover, a playing and a paused row); the
///   flat ranked tab.
/// - `search`: one-kind results as rows and as a grid (a playlist with only a
///   subtitle, with neither, a song with only `artists`, a song with none);
///   the top result of a song, an album, a playlist and an artist.
/// - `pages`: album page (numbers, a track with lyrics and no "Lời" label,
///   a playing and a paused row), playlist page, artist page (Bài nổi bật
///   without numbers).
/// - `loading`: album, playlist and artist pages held on the skeleton, then
///   loaded, in both number styles; the first row's text must start in the
///   same place.
/// - `column`: the number column style (a `KRowNumberStyleScope` set by the
///   rig, whatever the stored setting) on the ranked list, the flat tab, the
///   album, playlist and artist pages, with bars and the paused glyph.
/// - `text`: album page and mixed shelf at 200 % text, no overflow.
///
/// Everything runs in light and dark. Linux runs the mobile 412 x 915 and the
/// desktop 1280 x 800 window; the phone its own window (the mobile shell).
/// Playback is faked: tapping a row publishes it as the current track, so
/// nothing ends by itself.
///
/// Screenshots, from the root layer after the page has settled, named
/// `rowsonline-<linux|android>-<light|dark>-<mobile|desktop>-<state>.png`
/// (the column style puts `column-` before the state, the large text ends the
/// state with `-200`). A capture that fails fails the test.
/// - Linux: in `$SHOT_DIR` (without it `/tmp/kanaru-it-shots`).
/// - Android has no runtime environment: in the app's external files dir,
///   `rowsonline-shots/` (`/sdcard/Android/data/<app id>/files/rowsonline-shots/`,
///   pull it with `adb pull`).
///
/// Environment (`--dart-define=NAME=value` on Android):
/// - `ONLY=home,search,pages,loading,column,text`: run only those groups.
/// - `MODES=light` or `dark`: run only those themes.
///
/// Run (build lock for the compile only, device lock for the run):
/// ```
/// .claude/scripts/it-prepare.sh <ref> <linux|android> online_rows_selfcheck_test.dart
/// SHOT_DIR=<dir> .claude/scripts/it-run.sh --timeout 1500 <artifact dir>
/// ```
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  for (final view in rowsViews) {
    for (final b in const [Brightness.light, Brightness.dark]) {
      if (_onlyModes.isNotEmpty && !_onlyModes.contains(rowsThemeName(b))) {
        continue;
      }
      final tag = '${view.name} ${rowsThemeName(b)}';

      void rigTest(
        String name,
        String group,
        Future<void> Function(WidgetTester, RowsRig, RowsShots) body,
      ) => testWidgets(
        '$name, $tag',
        skip: !_runs(group),
        timeout: const Timeout(Duration(minutes: 10)),
        (tester) => withRowsRig(
          tester,
          view,
          b,
          (rig) => body(tester, rig, RowsShots(tester, view, b)),
        ),
      );

      rigTest('home shelves', 'home', shelvesStates);
      rigTest('home song card', 'home', shelfSongStates);
      rigTest('home ranked list', 'home', rankedMixedStates);
      rigTest('home flat ranked tab', 'home', flatRankedStates);
      rigTest('album page', 'pages', albumPageStates);
      rigTest('playlist page', 'pages', playlistPageStates);
      rigTest('artist page', 'pages', artistPageStates);
      rigTest('pages loading', 'loading', loadingStates);
      rigTest('column style', 'column', columnStates);
      rigTest('200 % text', 'text', largeTextStates);

      testWidgets(
        'search list, $tag',
        skip: !_runs('search'),
        timeout: const Timeout(Duration(minutes: 5)),
        (tester) =>
            searchListStates(tester, view, b, RowsShots(tester, view, b)),
      );
      testWidgets(
        'search grid, $tag',
        skip: !_runs('search'),
        timeout: const Timeout(Duration(minutes: 5)),
        (tester) =>
            searchGridStates(tester, view, b, RowsShots(tester, view, b)),
      );
      testWidgets(
        'top results, $tag',
        skip: !_runs('search'),
        timeout: const Timeout(Duration(minutes: 5)),
        (tester) =>
            topResultStates(tester, view, b, RowsShots(tester, view, b)),
      );
    }
  }
}

/// `--dart-define=MODES=light` narrows an Android run.
const _onlyModes = String.fromEnvironment('MODES');

/// `ONLY=home,pages` (environment on Linux, `--dart-define` on Android).
const _onlyGroups = String.fromEnvironment('ONLY');

bool _runs(String group) {
  final only = _onlyGroups.isNotEmpty
      ? _onlyGroups
      : (Platform.environment['ONLY'] ?? '');
  return only.isEmpty || only.split(',').contains(group);
}
