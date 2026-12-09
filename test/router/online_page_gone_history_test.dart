import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/domain/playlists/playlist_ids.dart';
import 'package:kanaru/src/library/ui/library_locations.dart';
import 'package:kanaru/src/shell/ui/desktop_top_bar.dart';

import '../library/ui/support/ui_harness.dart' show unmountApp;
import '../support/icon_button_finders.dart';
import 'online_over_tabs_support.dart';

/// Desktop Back after an online page left by itself (its plugin was removed
/// while another tab was shown): every press reaches an older place.
final _favorites = LibraryLocations.playlist(PlaylistUids.favorites);

String _place(OverTabsRig r) => '${r.base} ${r.pushed}';

bool _canGoBack(WidgetTester t) =>
    t.widget<DesktopTopBar>(find.byType(DesktopTopBar)).history.canGoBack;

/// Presses Back until the top bar button is off. Returns the places seen,
/// the first being the one before the first press.
Future<List<String>> _backToStart(
  WidgetTester tester,
  OverTabsRig rig, {
  bool esc = false,
}) async {
  final seen = [_place(rig)];
  var useEsc = esc;
  for (var i = 0; i < 20 && _canGoBack(tester); i++) {
    if (useEsc) {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      useEsc = false; // once; the rest use the top bar button
    } else {
      await rig.back();
    }
    seen.add(_place(rig));
  }
  return seen;
}

void _expectOlderEachTime(List<String> seen, String start) {
  for (var i = 1; i < seen.length; i++) {
    expect(seen[i], isNot(seen[i - 1]), reason: 'press $i: $seen');
  }
  expect(seen.last, start, reason: '$seen');
}

void main() {
  for (final esc in [false, true]) {
    final how = esc ? 'Esc then the button' : 'the top bar button';

    testWidgets('one page left by itself: Back reaches the start ($how)', (
      tester,
    ) async {
      final rig = await pumpOverTabs(tester, wide: true);
      final start = _place(rig);
      await rig.go(_favorites);
      await rig.pushArtist();
      await rig.go('/settings');
      await rig.setInstalled(false);
      await rig.returnToPlaylists();
      expect(rig.pushed, isEmpty);
      expect(rig.base, _favorites);

      _expectOlderEachTime(await _backToStart(tester, rig, esc: esc), start);
      await unmountApp(tester);
    });

    testWidgets('two stacked pages left by themselves ($how)', (tester) async {
      final rig = await pumpOverTabs(tester, wide: true);
      final start = _place(rig);
      await rig.go(_favorites);
      await rig.pushArtist();
      await rig.pushAlbum();
      await rig.go('/settings');
      await rig.setInstalled(false);
      await rig.returnToPlaylists();
      expect(rig.pushed, isEmpty);

      _expectOlderEachTime(await _backToStart(tester, rig, esc: esc), start);
      await unmountApp(tester);
    });
  }

  testWidgets('a page closed by the user over another tab: Back and Forward', (
    tester,
  ) async {
    final rig = await pumpOverTabs(tester, wide: true);
    final start = _place(rig);
    await rig.go(_favorites);
    final fav = _place(rig);
    await rig.pushArtist();
    final withArtist = _place(rig);
    await rig.go('/settings');
    final settings = _place(rig);
    await rig.returnToPlaylists();
    expect(_place(rig), withArtist);
    rig.router.pop(); // the page's own arrow
    await tester.pumpAndSettle();
    expect(_place(rig), fav);

    await rig.back();
    expect(_place(rig), settings);
    await rig.back();
    expect(_place(rig), withArtist);
    await rig.back();
    expect(_place(rig), fav);
    await rig.back();
    expect(_place(rig), start);
    await tester.tap(byIconButton('Forward').first);
    await tester.pumpAndSettle();
    expect(_place(rig), fav);
    await unmountApp(tester);
  });
}
