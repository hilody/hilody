import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support/online_playlist_genre_genres.dart';
import 'support/online_playlist_genre_live.dart';
import 'support/online_playlist_genre_seeall.dart';
import 'support/online_playlist_genre_shots.dart';
import 'support/online_playlist_genre_walk.dart';

/// Self-check of the playlist page, Xem tất cả and Thể loại pages: Khám phá
/// with its `›` sections, the shelf of track cards (tap plays the shelf, long
/// press opens the song menu), the playlist page from a card (owner line,
/// "N+ bài", paging footer, no "Hết danh sách"), the playlist card menu with
/// save and undo, Xem tất cả of a tab, a lazy and an artist section and of a
/// card-only section, Thể loại (loading, loaded, invalid and offline bands,
/// 200 % text), the icon in the bar and in the header, and one genre as a flat
/// list, as sections, empty, offline and invalid. Mobile 412 x 915 and desktop
/// 1280 x 800, light and dark, as screenshots
/// `<shell>-<light|dark>-<item>-<state>.png`; with `LIVE=1` (Linux only) the
/// real Audius, YouTube and ZingMP3 plugins.
///
/// The source is scripted (`FakePluginRunner`, all JSON in
/// `support/online_playlist_genre_data.dart`), so a fixture step needs no
/// network. Screenshots are for comparing with the mockups by eye and never
/// fail a check; the assertions are about state. Each step says in its group
/// name whether it is fixture-only; `LIVE=1` steps print
/// `STEP <plugin> <step> live ok|MISSING`.
///
/// Environment (`--dart-define=NAME=value` on Android):
/// - `SHOT_DIR`: folder that gets the PNGs. Without it every PNG is printed
///   as `KSHOT` lines.
/// - `SHELLS=mobile`, `MODES=light`: run only those windows / themes.
/// - `ONLY=walk,seeall,genres,states,text`: run only those groups.
/// - `LIVE=1`: also run the live check. Linux only. Needs the plugins clone
///   served at `http://localhost:8765/plugins.json`
///   (`python3 -m http.server 8765` in `kanaru-plugins/`) and network.
///
/// Run: `it-prepare.sh <ref> linux online_playlist_genre_selfcheck_test.dart`
/// then `it-run.sh --timeout 900 <dir>` (see `parallel-worktrees.md`).
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  for (final shell in const [mobileShell, desktopShell]) {
    if (_onlyShells.isNotEmpty && !_onlyShells.contains(shell.name)) continue;
    for (final b in const [Brightness.light, Brightness.dark]) {
      if (_onlyModes.isNotEmpty && !_onlyModes.contains(modeName(b))) continue;
      final tag = '${shell.name} ${modeName(b)}';
      testWidgets('walk khám phá and playlist, $tag', skip: !_runs('walk'), (
        tester,
      ) async {
        await walkKhamPhaAndPlaylist(tester, shell, b);
      });
      testWidgets('walk xem tất cả, $tag', skip: !_runs('seeall'), (
        tester,
      ) async {
        await walkSeeAll(tester, shell, b);
      });
      testWidgets('walk thể loại, $tag', skip: !_runs('genres'), (
        tester,
      ) async {
        await walkGenres(tester, shell, b);
      });
      testWidgets('genre states, $tag', skip: !_runs('states'), (tester) async {
        await genreStates(tester, shell, b);
      });
    }
  }

  testWidgets('200 % text, mobile', skip: !_runs('text'), (tester) async {
    for (final b in const [Brightness.light, Brightness.dark]) {
      await genresLargeText(tester, mobileShell, b);
    }
  });

  testWidgets(
    'live: playlist cards, shelf track, ›, Thể loại of Audius, YouTube, '
    'ZingMP3',
    (tester) async {
      await livePlaylistGenre(tester);
    },
    skip: !liveEnabled || !_isLinux,
  );
}

/// `--dart-define=SHELLS=mobile` and `MODES=light` narrow an Android run.
const _onlyShells = String.fromEnvironment('SHELLS');
const _onlyModes = String.fromEnvironment('MODES');

/// `ONLY=walk,genres` (environment on Linux, `--dart-define` on Android).
const _onlyGroups = String.fromEnvironment('ONLY');

bool _runs(String group) {
  final only = _onlyGroups.isNotEmpty
      ? _onlyGroups
      : (Platform.environment['ONLY'] ?? '');
  return only.isEmpty || only.split(',').contains(group);
}

bool get _isLinux => defaultTargetPlatform == TargetPlatform.linux;
