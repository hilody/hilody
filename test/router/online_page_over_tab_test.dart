import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/domain/library_tabs.dart';
import 'package:kanaru/src/library/ui/history/history_locations.dart';
import 'package:kanaru/src/library/ui/library_locations.dart';
import 'package:kanaru/src/online/ui/search/online_locations.dart';

import '../library/ui/support/ui_harness.dart' show unmountApp;
import '../support/bottom_bar_finders.dart';
import 'online_over_tabs_support.dart';

/// An online page opened from another tab (a "Go to artist" row) is pushed:
/// Back returns to the page below, and the page does not move the user to
/// the Trực tuyến tab on the phone (the bar keeps the tab it came from), but
/// the sidebar names the page's own section.
void main() {
  final from = <(String, String, String)>[
    ('Library', LibraryLocations.list(LibraryTab.songs), 'Library'),
    ('History', HistoryLocations.history, 'Playlists'),
  ];

  for (final (name, location, barLabel) in from) {
    testWidgets('phone: a page pushed from $name; Back returns', (
      tester,
    ) async {
      final rig = await pumpOverTabs(tester, wide: false);
      await rig.go(location);
      expect(rig.pushed, isEmpty);

      await rig.pushArtist();
      expect(rig.artistPage, findsOneWidget);
      expect(rig.pushed, [OnlineLocations.artist(sourceId, 'art-1')]);
      expect(bottomBarSelectedLabel(tester), barLabel);

      await rig.back();
      expect(rig.artistPage, findsNothing);
      expect(rig.base, location);
      expect(rig.pushed, isEmpty);
      expect(bottomBarSelectedLabel(tester), barLabel);
      await unmountApp(tester);
    });

    testWidgets('desktop: a page pushed from $name; Back returns', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final rig = await pumpOverTabs(tester, wide: true);
      await rig.go(location);

      await rig.pushArtist();
      expect(rig.artistPage, findsOneWidget);
      expect(rig.pushed, [OnlineLocations.artist(sourceId, 'art-1')]);
      expectSidebarSelected(tester, 'Online', true);

      await rig.back();
      expect(rig.artistPage, findsNothing);
      expect(rig.base, location);
      expect(rig.pushed, isEmpty);
      expectSidebarSelected(tester, 'Online', false);
      semantics.dispose();
      await unmountApp(tester);
    });
  }

  testWidgets(
    'phone: from a page above the shell (Now Playing), once it has closed; Back returns',
    (tester) async {
      final rig = await pumpOverTabs(tester, wide: false);
      await rig.go(LibraryLocations.list(LibraryTab.songs));
      await rig.push(coverPagePath);
      expect(rig.pushed, [coverPagePath]);

      // The menu closes Now Playing, then opens the page.
      rig.router.pop();
      await tester.pumpAndSettle();
      await rig.pushArtist();
      expect(rig.artistPage, findsOneWidget);
      expect(bottomBarSelectedLabel(tester), 'Library');

      await rig.back();
      expect(rig.artistPage, findsNothing);
      expect(rig.base, LibraryLocations.list(LibraryTab.songs));
      expect(bottomBarSelectedLabel(tester), 'Library');
      await unmountApp(tester);
    },
  );
}
