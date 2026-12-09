import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/screens/settings/settings_routes.dart';
import 'package:material_ui/material_ui.dart' show TextField;
import 'package:kanaru/src/library/domain/playlists/playlist_ids.dart';
import 'package:kanaru/src/library/ui/library_locations.dart';
import 'package:kanaru/src/media/domain/library_keys.dart';
import 'package:kanaru/src/online/ui/states/online_plugin_links.dart';
import 'package:kanaru/src/plugins/domain/plugin_page_location.dart';
import 'package:kanaru/src/shell/state/mobile_sidebar_state.dart';
import 'package:kanaru/src/shell/ui/mobile_sidebar.dart';

import '../library/ui/support/ui_harness.dart' show unmountApp;
import '../support/bottom_bar_finders.dart';
import '../support/icon_button_finders.dart';
import 'online_over_tabs_support.dart';

/// A Settings page opened with `push` from a tab sits inside that tab's
/// branch. Leaving the tab through the nav drops it, so coming back shows the
/// tab's own page; pages of the tab's own branch stay.
void main() {
  for (final wide in [true, false]) {
    final shell = wide ? 'desktop' : 'phone';

    // The sidebar on desktop; on the phone the bar is hidden over a Settings
    // page, so the sidebar drawer is opened and its row tapped.
    Future<void> tapTab(OverTabsRig rig, String label) async {
      if (wide) {
        await rig.tester.tap(sidebarRow(label));
      } else if (bottomBarButton(label).evaluate().isNotEmpty) {
        await rig.tester.tap(bottomBarButton(label));
      } else {
        rig.container.read(mobileSidebarOpenProvider.notifier).open();
        await rig.tester.pumpAndSettle();
        await rig.tester.tap(
          find.descendant(
            of: find.byType(MobileSidebar),
            matching: find.text(label),
          ),
        );
      }
      await rig.tester.pumpAndSettle();
    }

    Future<void> tapTabNoSettle(OverTabsRig rig, String label) async {
      if (wide) {
        await rig.tester.tap(sidebarRow(label));
      } else {
        rig.container.read(mobileSidebarOpenProvider.notifier).open();
        await rig.tester.pumpAndSettle();
        await rig.tester.tap(
          find.descendant(
            of: find.byType(MobileSidebar),
            matching: find.text(label),
          ),
        );
      }
      await rig.tester.pump();
    }

    testWidgets('$shell: store -> plugin page -> other tab -> Online', (
      tester,
    ) async {
      final rig = await pumpOverTabs(tester, wide: wide);
      await rig.go('/online');
      await rig.push(onlinePluginStoreLocation);
      await rig.push(pluginPageLocation(sourceId));
      await tapTab(rig, 'Playlists');
      await tapTab(rig, 'Online');
      expect(rig.onlineRoot, findsOneWidget);
      expect(rig.pushed, isEmpty);
      await unmountApp(tester);
    });

    testWidgets('$shell: plugin page straight from Online -> other tab -> '
        'Online', (tester) async {
      final rig = await pumpOverTabs(tester, wide: wide);
      await rig.go('/online');
      await rig.push(pluginPageLocation(sourceId));
      await tapTab(rig, 'Playlists');
      await tapTab(rig, 'Online');
      expect(rig.onlineRoot, findsOneWidget);
      expect(rig.pushed, isEmpty);
      await unmountApp(tester);
    });

    testWidgets('$shell: control, go() to the store instead of push', (
      tester,
    ) async {
      final rig = await pumpOverTabs(tester, wide: wide);
      await rig.go('/online');
      await rig.go(onlinePluginStoreLocation);
      await tapTab(rig, 'Playlists');
      await tapTab(rig, 'Online');
      expect(rig.onlineRoot, findsOneWidget);
      expect(rig.pushed, isEmpty);
      await unmountApp(tester);
    });

    testWidgets('$shell: plugin page pushed from Playlists, other tab, back '
        'to Playlists shows Playlists', (tester) async {
      final rig = await pumpOverTabs(tester, wide: wide);
      await rig.go(LibraryLocations.playlist(PlaylistUids.favorites));
      await rig.push(pluginPageLocation(sourceId));
      await tapTab(rig, 'Online');
      await tapTab(rig, 'Playlists');
      expect(rig.favoritesPage, findsOneWidget);
      expect(rig.pushed, isEmpty);
      await unmountApp(tester);
    });

    testWidgets('$shell: Back from the pushed plugin page returns to Online', (
      tester,
    ) async {
      final rig = await pumpOverTabs(tester, wide: wide);
      await rig.go('/online');
      await rig.push(pluginPageLocation(sourceId));
      await rig.back();
      expect(rig.onlineRoot, findsOneWidget);
      expect(rig.pushed, isEmpty);
      await unmountApp(tester);
    });

    testWidgets('$shell: a page pushed inside its own tab is kept', (
      tester,
    ) async {
      final rig = await pumpOverTabs(tester, wide: wide);
      await rig.go('/online');
      await rig.pushAlbum();
      expect(rig.albumPage, findsOneWidget);
      await tapTab(rig, 'Playlists');
      await tapTab(rig, 'Online');
      expect(rig.albumPage, findsOneWidget);
      await unmountApp(tester);
    });

    testWidgets('$shell: a library page pushed from Home is kept', (
      tester,
    ) async {
      final rig = await pumpOverTabs(tester, wide: wide);
      await rig.go('/');
      final album = LibraryLocations.album(AlbumKey('after hours', 'weeknd'));
      await rig.push(album);
      await tapTab(rig, 'Playlists');
      await tapTab(rig, 'Home');
      expect(rig.pushed, [Uri.parse(album).path]);
      await unmountApp(tester);
    });

    testWidgets('$shell: a Settings page under other pages goes too', (
      tester,
    ) async {
      final rig = await pumpOverTabs(tester, wide: wide);
      await rig.go('/online');
      await rig.push(pluginPageLocation(sourceId));
      await rig.pushAlbum();
      expect(rig.pushed.length, 2);
      await tapTab(rig, 'Playlists');
      await tapTab(rig, 'Online');
      expect(rig.pushed, isEmpty);
      expect(rig.onlineRoot, findsOneWidget);
      await unmountApp(tester);
    });

    // Desktop only: on the phone the bar is hidden over a Settings page.
    if (wide) {
      testWidgets('$shell: the last of two quick taps wins', (tester) async {
        final rig = await pumpOverTabs(tester, wide: wide);
        await rig.go('/online');
        await rig.push(pluginPageLocation(sourceId));
        // Two taps without a frame between: Playlists, then Online.
        await tester.tap(sidebarRow('Playlists'));
        await tester.tap(sidebarRow('Online'));
        await tester.pumpAndSettle();
        expect(rig.base, '/online');
        expect(rig.pushed, isEmpty);
        expect(rig.onlineRoot, findsOneWidget);
        await unmountApp(tester);
      });
    }

    // Exits through the nav that are not a tab switch: a child item of the
    // Library tab, Search, the top bar's Home. Desktop only here: the phone's
    // bar is hidden over a Settings page and its drawer rows are covered by
    // the tab tests above.
    if (wide) {
      Future<void> pluginPageInOnline(OverTabsRig rig) async {
        await rig.go('/online');
        await rig.push(pluginPageLocation(sourceId));
        expect(rig.pushed, isNotEmpty);
      }

      testWidgets('$shell: a child nav item drops the pushed page', (
        tester,
      ) async {
        final rig = await pumpOverTabs(tester, wide: wide);
        await pluginPageInOnline(rig);
        await tester.tap(sidebarRow('Songs'));
        await tester.pumpAndSettle();
        expect(rig.pushed, isEmpty);
        await tapTab(rig, 'Online');
        expect(rig.onlineRoot, findsOneWidget);
        expect(rig.pushed, isEmpty);
        await unmountApp(tester);
      });

      testWidgets('$shell: Search (Ctrl+F) drops the pushed page', (
        tester,
      ) async {
        final rig = await pumpOverTabs(tester, wide: wide);
        await pluginPageInOnline(rig);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
        expect(rig.pushed, isEmpty);
        await tapTab(rig, 'Online');
        expect(rig.onlineRoot, findsOneWidget);
        await unmountApp(tester);
      });

      testWidgets('$shell: the top bar Home drops the pushed page', (
        tester,
      ) async {
        final rig = await pumpOverTabs(tester, wide: wide);
        await pluginPageInOnline(rig);
        await tester.tap(byIconButton('Home'));
        await tester.pumpAndSettle();
        expect(rig.base, '/');
        expect(rig.pushed, isEmpty);
        await tapTab(rig, 'Online');
        expect(rig.onlineRoot, findsOneWidget);
        await unmountApp(tester);
      });
    }

    Future<void> openEditor(OverTabsRig rig, {required bool dirty}) async {
      await rig.go('/online');
      await rig.push(SettingsPaths.aiPromptNew);
      if (dirty) {
        await rig.tester.enterText(find.byType(TextField).first, 'Changed');
        await rig.tester.pump();
      }
      expect(rig.pushed, isNotEmpty);
    }

    testWidgets('$shell: a clean prompt editor is left without errors', (
      tester,
    ) async {
      final rig = await pumpOverTabs(tester, wide: wide);
      await openEditor(rig, dirty: false);
      await tapTab(rig, 'Playlists');
      expect(tester.takeException(), isNull);
      expect(rig.pushed, isEmpty);
      expect(rig.base, LibraryLocations.playlists);
      await unmountApp(tester);
    });

    testWidgets('$shell: an edited prompt editor asks, Discard leaves', (
      tester,
    ) async {
      final rig = await pumpOverTabs(tester, wide: wide);
      await openEditor(rig, dirty: true);
      await tapTabNoSettle(rig, 'Playlists');
      await tester.pumpAndSettle();
      expect(find.text('Discard changes?'), findsOneWidget);
      expect(rig.base, '/online');
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(rig.pushed, isEmpty);
      expect(rig.base, LibraryLocations.playlists);
      await unmountApp(tester);
    });

    testWidgets('$shell: an edited prompt editor, Keep editing stays', (
      tester,
    ) async {
      final rig = await pumpOverTabs(tester, wide: wide);
      await openEditor(rig, dirty: true);
      await tapTabNoSettle(rig, 'Playlists');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(rig.pushed, [Uri.parse(SettingsPaths.aiPromptNew).path]);
      expect(rig.base, '/online');
      await unmountApp(tester);
    });

    testWidgets('$shell: after Keep editing a normal tab tap switches', (
      tester,
    ) async {
      final rig = await pumpOverTabs(tester, wide: wide);
      await openEditor(rig, dirty: true);
      await tapTabNoSettle(rig, 'Playlists');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(rig.base, '/online');
      // Leave the editor by hand (Discard), then a plain tab tap.
      await tapTabNoSettle(rig, 'Playlists');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(rig.base, LibraryLocations.playlists);
      await tapTab(rig, 'Online');
      expect(rig.base, '/online');
      expect(rig.onlineRoot, findsOneWidget);
      await unmountApp(tester);
    });
  }
}
