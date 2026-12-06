import 'dart:io' show Platform;

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart' show Brightness;

import 'support/online_playlist_genre_shots.dart';
import 'support/online_section_more_states.dart';
import 'support/online_section_more_walk.dart';

/// Self-check of the online section more work: `›` on every titled shelf and
/// on a list with a plugin `more` script (never ‹ ›), the paged "Trang có
/// more" page (rows with N+ → N bài and "Hết danh sách", a grid page, the
/// next-page failure band, first-load busy / offline, empty, refresh), Xem
/// tất cả of a shelf without `more`, the artist page (Top Songs, Albums) and
/// the search shelves (a chip shelf picks its chip, a plain shelf opens its
/// loaded cards). Mobile 412 x 915 and desktop 1280 x 800, light and dark, as
/// `<shell>-<light|dark>-<item>-<state>.png`.
///
/// The source is scripted (`SmScript`, `support/online_section_more_data.dart`),
/// so every step is fixture-only; screenshots never fail a check, the
/// assertions are about state. Sample songs are popular English ones.
///
/// Environment:
/// - `SHOT_DIR`: folder that gets the PNGs (without it they print as `KSHOT`).
/// - `ONLY=tab,artist,search,states`: run only those groups.
///
/// Run: `it-prepare.sh <ref> linux online_section_more_selfcheck_test.dart`
/// then `SHOT_DIR=<dir> it-run.sh --timeout 900 <artifact dir>`.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  for (final shell in const [mobileShell, desktopShell]) {
    for (final b in const [Brightness.light, Brightness.dark]) {
      final tag = '${shell.name} ${modeName(b)}';
      testWidgets('tab and more pages, $tag', skip: !_runs('tab'), (t) async {
        await walkTabMore(t, shell, b);
      });
      testWidgets('artist page, $tag', skip: !_runs('artist'), (t) async {
        await walkArtistMore(t, shell, b);
      });
      testWidgets('search shelves, $tag', skip: !_runs('search'), (t) async {
        await walkSearchMore(t, shell, b);
      });
      testWidgets('more page states, $tag', skip: !_runs('states'), (t) async {
        await walkMoreStates(t, shell, b);
      });
    }
  }
}

bool _runs(String group) {
  const define = String.fromEnvironment('ONLY');
  final only = define.isNotEmpty
      ? define
      : (Platform.environment['ONLY'] ?? '');
  return only.isEmpty || only.split(',').contains(group);
}
