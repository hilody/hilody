import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/hilody.dart' show routerProvider;
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/library/domain/browse/browse_items.dart';
import 'package:hilody/src/library/domain/browse/menu_targets.dart';
import 'package:hilody/src/library/ui/menus/album_menu.dart';
import 'package:hilody/src/library/ui/menus/artist_menu.dart';
import 'package:hilody/src/library/ui/menus/ask_ai_entry.dart';
import 'package:hilody/src/library/ui/menus/menu_model.dart';
import 'package:hilody/src/library/ui/menus/menu_origin.dart';
import 'package:hilody/src/library/ui/menus/selection_menu.dart';
import 'package:hilody/src/library/ui/menus/song_menu.dart';
import 'package:hilody/src/library/ui/playlists/menu/playlist_menu_spec.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody/src/screens/settings/ui/root/settings_root_page.dart';
import 'package:hilody/src/screens/skills/skill_paths.dart';
import 'package:hilody/src/shell/state/right_panel.dart';
import 'package:hilody_ui/hilody_ui.dart' show KIcons;
import 'package:intl/date_symbol_data_local.dart';

import '../library/playlists/support/playlist_fixtures.dart';
import '../library/ui/menus/menu_fixtures.dart';
import '../support/app_harness.dart';
import '../support/memory_settings_store.dart';
import 'support/chat_core_absent.dart';

void main() {
  for (final MapEntry(key: shell, value: width) in shellWidths.entries) {
    testWidgets('$shell: the app has no "Ask AI" entry', (tester) async {
      final container = await pumpHilodyApp(
        tester,
        width: width,
        chatEngine: false,
        overrides: withoutChatEngine(),
      );
      expect(container.read(askAiEntryProvider), isNull);
    });
  }

  for (final MapEntry(key: shell, value: width) in shellWidths.entries) {
    testWidgets('$shell: no chat button', (tester) async {
      await pumpHilodyApp(
        tester,
        width: width,
        chatEngine: false,
        overrides: withoutChatEngine(),
      );
      expect(find.byIcon(KIcons.ai), findsNothing);
    });
  }

  testWidgets('Ctrl+J and Ctrl+Shift+O are left unhandled', (tester) async {
    final container = await pumpHilodyApp(
      tester,
      chatEngine: false,
      overrides: withoutChatEngine(),
    );

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    final j = await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    final o = await tester.sendKeyEvent(LogicalKeyboardKey.keyO);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();

    expect((j, o), (false, false));
    expect(container.read(rightPanelProvider), RightPanelKind.closed);
  });

  for (final MapEntry(key: shell, value: width) in shellWidths.entries) {
    testWidgets('$shell: a right panel saved on the chat shows closed and '
        'stays saved', (tester) async {
      final settings = MemorySettingsStore();
      await settings.write(rightPanelSetting.key, 'chat');
      final container = await pumpHilodyApp(
        tester,
        width: width,
        settings: settings,
        chatEngine: false,
        overrides: withoutChatEngine(),
      );
      expect(container.read(rightPanelProvider), RightPanelKind.closed);

      container.read(rightPanelProvider.notifier)
        ..show(RightPanelKind.chat)
        ..toggle(RightPanelKind.chat)
        ..close();
      await tester.pumpAndSettle();

      expect(container.read(rightPanelProvider), RightPanelKind.closed);
      expect(settings.read(rightPanelSetting.key), 'chat');
    });
  }

  for (final MapEntry(key: shell, value: width) in shellWidths.entries) {
    testWidgets('$shell: the chat and AI settings addresses lead away', (
      tester,
    ) async {
      final container = await pumpHilodyApp(
        tester,
        width: width,
        chatEngine: false,
        overrides: withoutChatEngine(),
      );
      final router = container.read(routerProvider);
      String shown() =>
          router.routerDelegate.currentConfiguration.last.matchedLocation;

      router.go('/chat');
      await tester.pumpAndSettle();
      expect(shown(), '/');

      for (final path in [
        SettingsPaths.ai,
        SettingsPaths.aiTools,
        SettingsPaths.aiPrompts,
        SettingsPaths.aiPromptNew,
        SettingsPaths.aiPrompt(0),
        SettingsPaths.aiSkills,
        SettingsPaths.aiSkillNew,
        SettingsPaths.aiSkill('1'),
        SkillPaths.home,
        SkillPaths.repositories,
        SkillPaths.page('skill-1'),
      ]) {
        router.go(path);
        await tester.pumpAndSettle();
        expect(shown(), SettingsPaths.root, reason: path);
      }
    });

    testWidgets('$shell: Settings has no AI row', (tester) async {
      final container = await pumpHilodyApp(
        tester,
        width: width,
        chatEngine: false,
        overrides: withoutChatEngine(),
      );
      container.read(routerProvider).go(SettingsPaths.root);
      await tester.pumpAndSettle();
      final l10n = AppLocalizations.of(
        tester.element(find.byType(SettingsRootPage)),
      );

      expect(find.text(l10n.settingsRootPlugins), findsWidgets);
      expect(find.text(l10n.settingsRootAi), findsNothing);
    });
  }

  test('no menu has an "Ask AI" row', () async {
    await initializeDateFormatting('en');
    final fixture = await PlaylistFixture.open();
    final uid = await fixture.repo.createPlaylist(
      name: 'Chill',
      tracks: await fixture.tracks(2),
    );
    final playlist = (await fixture.repo.loadPlaylist(uid))!;
    final container = ProviderContainer(overrides: withoutChatEngine());
    addTearDown(container.dispose);
    final menuEnv = MenuEnv(
      l10n: l10n,
      canReveal: true,
      pathOf: (_) => null,
      askAi: container.read(askAiEntryProvider),
    );
    final artist = ArtistKey(groupKey('Vu'));

    final song = buildSongMenu(
      SongMenuData(
        info: trackInfo(id: 7, title: 'So What'),
        links: trackLinks(),
        favorite: false,
        selected: false,
      ),
      const MenuOrigin.list(),
      menuEnv,
    );
    final album = buildAlbumMenu(
      AlbumMenuData(
        album: albumSummary('Blue', 'Miles'),
        key: albumKeyOf('Blue', 'Miles'),
        ids: trackIds(3),
        folders: [folderRef('Blue')],
      ),
      const MenuOrigin.list(),
      menuEnv,
    );
    final artistMenu = buildArtistMenu(
      ArtistMenuData(
        artist: ArtistSummary(
          key: artist.encode(),
          name: 'Vu',
          trackCount: 10,
          albumCount: 1,
          durationMs: 3600000,
          coverKey: null,
        ),
        key: artist,
        albums: ArtistAlbums(
          own: [albumSummary('Own', 'Vu')],
          appears: const [],
        ),
        ids: trackIds(10),
        folders: [folderRef('A')],
      ),
      const MenuOrigin.list(),
      menuEnv,
    );
    final selection = buildSelectionMenu(
      SelectionMenuData(
        ids: trackIds(2),
        durationMs: 360000,
        allFavorite: false,
      ),
      menuEnv,
    );
    final playlistMenu = buildPlaylistMenu(
      playlist,
      menuEnv,
      onOwnPage: false,
      desktop: false,
    );

    for (final (name, spec) in [
      ('song', song),
      ('album', album),
      ('artist', artistMenu),
      ('selection', selection),
    ]) {
      expect(hasRow(spec, MenuItemId.ai), isFalse, reason: name);
    }
    expect(hasRow(playlistMenu, MenuItemId.playlistAskAi), isFalse);
  });
}
