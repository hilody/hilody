import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../ai/ui/ai_settings_link.dart';
import '../../lyrics/ui/lyrics_settings_link.dart';
import '../plugins/plugin_routes.dart';
import '../skins/skin_routes.dart';
import 'ui/about/about_settings_page.dart';
import 'state/ai_prompt_editor_guard.dart';
import 'ui/ai/ai_settings_page.dart';
import 'ui/ai/prompt_editor_page.dart';
import 'ui/appearance/appearance_settings_page.dart';
import 'ui/appearance/fonts/fonts_settings_page.dart';
import 'ui/appearance/seek_bar_skins_page.dart';
import 'ui/appearance/seek_bar_style_page.dart';
import 'ui/library/album_grouping_page.dart';
import 'ui/library/artist_split_page.dart';
import 'ui/library/genre_split_page.dart';
import 'ui/library/library_settings_page.dart';
import 'ui/library/removed_songs_page.dart';
import 'ui/lyrics/lyrics_settings_page.dart';
import '../../playback/ui/playback_settings_link.dart';
import 'ui/playback/playback_settings_page.dart';
import 'ui/root/settings_root_page.dart';

/// Locations of the Settings pages. A page's header back arrow leads to its
/// parent: [fonts] and [seekBar] to [appearance], every other page to [root]; [artistSplit] to [library].
/// The plugin store and its repositories live in `PluginPaths`.
abstract final class SettingsPaths {
  static const root = '/settings';
  static const appearance = '/settings/appearance';
  static const fonts = '/settings/appearance/fonts';
  static const seekBar = '/settings/appearance/seek-bar';
  static const seekBarSkins = '/settings/appearance/seek-bar-skins';
  static const library = '/settings/library';
  static const artistSplit = '/settings/library/artist-split';
  static const genreSplit = '/settings/library/genre-split';
  static const albumGrouping = '/settings/library/album-grouping';
  static const removed = '/settings/library/removed';
  static const playback = playbackSettingsLocation;
  static const lyrics = lyricsSettingsLocation;
  static const ai = aiSettingsLocation;
  static const aiPromptNew = '$aiSettingsLocation/prompt/new';

  /// The prompt editor of the template at [index] of the stored list.
  static String aiPrompt(int index) => '$aiSettingsLocation/prompt/$index';
  static const about = '/settings/about';
}

/// The `/settings` branch route with the pages this module owns.
GoRoute buildSettingsRoute() => GoRoute(
  path: SettingsPaths.root,
  builder: (_, _) => const SettingsRootPage(),
  routes: [
    GoRoute(
      path: 'appearance',
      pageBuilder: (_, s) => _page(s, const AppearanceSettingsPage()),
      routes: [
        GoRoute(
          path: 'fonts',
          pageBuilder: (_, s) => _page(s, const FontsSettingsPage()),
        ),
        GoRoute(
          path: 'seek-bar',
          pageBuilder: (_, s) => _page(s, const SeekBarStylePage()),
        ),
        GoRoute(
          path: 'seek-bar-skins',
          pageBuilder: (_, s) => _page(s, const SeekBarSkinsPage()),
        ),
      ],
    ),
    GoRoute(
      path: 'library',
      pageBuilder: (_, s) => _page(s, const LibrarySettingsPage()),
      routes: [
        GoRoute(
          path: 'artist-split',
          pageBuilder: (_, s) => _page(s, const ArtistSplitPage()),
        ),
        GoRoute(
          path: 'genre-split',
          pageBuilder: (_, s) => _page(s, const GenreSplitPage()),
        ),
        GoRoute(
          path: 'album-grouping',
          pageBuilder: (_, s) => _page(s, const AlbumGroupingPage()),
        ),
        GoRoute(
          path: 'removed',
          pageBuilder: (_, s) => _page(s, const RemovedSongsPage()),
        ),
      ],
    ),
    GoRoute(
      path: 'playback',
      pageBuilder: (_, s) => _page(s, const PlaybackSettingsPage()),
    ),
    GoRoute(
      path: 'lyrics',
      pageBuilder: (_, s) => _page(s, const LyricsSettingsPage()),
    ),
    GoRoute(
      path: 'ai',
      pageBuilder: (_, s) => _page(s, const AiSettingsPage()),
      routes: [
        GoRoute(
          path: 'prompt/new',
          pageBuilder: (_, s) => _page(s, const AiPromptEditorPage()),
          onExit: _askBeforeLeavingPrompt,
        ),
        GoRoute(
          path: 'prompt/:index',
          pageBuilder: (_, s) => _page(
            s,
            AiPromptEditorPage(
              key: ValueKey(s.pathParameters['index']),
              // A link that is no number opens no prompt (the page leaves).
              index: int.tryParse(s.pathParameters['index'] ?? '') ?? -1,
            ),
          ),
          onExit: _askBeforeLeavingPrompt,
        ),
      ],
    ),
    GoRoute(
      path: 'about',
      pageBuilder: (_, s) => _page(s, const AboutSettingsPage()),
    ),
    buildPluginsRoute(),
    buildSkinsRoute(),
  ],
);

/// Leaving the prompt editor by any route change (a sidebar item, the top bar,
/// a link) asks "Bỏ thay đổi?" when the editor holds unsaved edits; the open
/// editor page answers.
Future<bool> _askBeforeLeavingPrompt(BuildContext context, GoRouterState _) {
  final guard = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(promptEditorGuardProvider);
  return Future.value(guard.mayLeave());
}

/// Sub-pages share the transition of the library detail pages.
Page<void> _page(GoRouterState state, Widget child) =>
    KDetailPage(key: state.pageKey, child: child);
