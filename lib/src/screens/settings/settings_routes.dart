import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../ai/state/chat_core_provider.dart';
import '../../ai/state/skill_ops.dart';
import '../../ai/ui/ai_settings_link.dart';
import '../../backup/state/backup_import_provider.dart';
import '../../lyrics/ui/lyrics_settings_link.dart';
import '../plugins/plugin_routes.dart';
import '../skills/skill_routes.dart';
import '../skins/skin_routes.dart';
import 'ui/about/about_settings_page.dart';
import 'state/ai_prompt_editor_guard.dart';
import 'ui/ai/ai_prompts_page.dart';
import 'ui/ai/ai_settings_page.dart';
import 'ui/ai/ai_skills_page.dart';
import 'ui/ai/ai_tools_page.dart';
import 'ui/ai/prompt_editor_page.dart';
import 'ui/ai/skill_editor_page.dart';
import 'ui/appearance/appearance_settings_page.dart';
import 'ui/appearance/fonts/fonts_settings_page.dart';
import 'ui/appearance/now_playing_settings_page.dart';
import 'ui/appearance/seek_bar_skins_page.dart';
import 'ui/appearance/small_player_page.dart';
import 'ui/data/data_settings_page.dart';
import 'ui/data/unreadable_files_page.dart';
import 'ui/data/export/backup_export_page.dart';
import 'ui/data/import/backup_import_page.dart';
import 'ui/library/album_grouping_page.dart';
import 'ui/library/artist_split_page.dart';
import 'ui/library/genre_split_page.dart';
import 'ui/library/library_settings_page.dart';
import 'ui/library/removed_songs_page.dart';
import 'ui/lyrics/lyrics_settings_page.dart';
import 'ui/lyrics/lyrics_style_page.dart';
import 'ui/lyrics/reading_settings_page.dart';
import '../../playback/ui/playback_settings_link.dart';
import 'ui/playback/playback_settings_page.dart';
import 'ui/root/settings_root_page.dart';

/// Locations of the Settings pages. A page's header back arrow leads to its
/// parent: [fonts] and [seekBar] to [appearance], [reading] to [lyrics], for
/// example.
/// The plugin store and its repositories live in `PluginPaths`.
abstract final class SettingsPaths {
  static const root = '/settings';
  static const appearance = '/settings/appearance';
  static const fonts = '/settings/appearance/fonts';
  static const seekBar = '/settings/appearance/seek-bar';
  static const seekBarAll = '$seekBar/all';
  static const smallPlayer = '$appearance/small-player';
  static const lyricsStyle = '$appearance/lyrics-style';
  static const lyricsStyleAll = '$lyricsStyle/all';
  static const nowPlaying = '$appearance/now-playing';

  /// [nowPlaying] scrolled to the lyrics row.
  static const nowPlayingLyrics = '$nowPlaying?section=lyrics';
  static const library = '/settings/library';
  static const artistSplit = '/settings/library/artist-split';
  static const genreSplit = '/settings/library/genre-split';
  static const albumGrouping = '/settings/library/album-grouping';
  static const removed = '/settings/library/removed';
  static const playback = playbackSettingsLocation;
  static const lyrics = lyricsSettingsLocation;
  static const reading = lyricsReadingSettingsLocation;
  static const ai = aiSettingsLocation;
  static const aiTools = aiSettingsToolsLocation;
  static const aiPrompts = '$aiSettingsLocation/prompts';
  static const aiPromptNew = '$aiPrompts/new';

  /// The prompt editor of the template at [index] of the stored list.
  static String aiPrompt(int index) => '$aiPrompts/$index';
  static const aiSkills = aiSettingsSkillsLocation;
  static const aiSkillNew = '$aiSkills/new';

  static String aiSkill(String id) => '$aiSkills/${Uri.encodeComponent(id)}';

  /// A new skill filled from the skill [id].
  static String aiSkillCopy(String id) =>
      '$aiSkillNew?copy=${Uri.encodeQueryComponent(id)}';
  static const data = '/settings/data';
  static const unreadable = '$data/unreadable';
  static const dataExport = '$data/export';
  static const dataImport = '$data/import';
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
          path: 'now-playing',
          pageBuilder: (_, s) => _page(
            s,
            NowPlayingSettingsPage(
              atLyrics: s.uri.queryParameters['section'] == 'lyrics',
            ),
          ),
        ),
        GoRoute(
          path: 'small-player',
          pageBuilder: (_, s) => _page(s, const SmallPlayerPage()),
        ),
        GoRoute(
          path: 'now-playing-cover',
          redirect: (_, _) => SettingsPaths.nowPlaying,
        ),
        GoRoute(
          path: 'lyrics-style',
          pageBuilder: (_, s) => _page(s, const LyricsStylePage()),
          routes: [
            GoRoute(
              path: 'all',
              pageBuilder: (_, s) => _page(s, const LyricsStylePage(all: true)),
            ),
          ],
        ),
        GoRoute(
          path: 'seek-bar',
          pageBuilder: (_, s) => _page(s, const SeekBarSkinsPage()),
          routes: [
            GoRoute(
              path: 'all',
              pageBuilder: (_, s) =>
                  _page(s, const SeekBarSkinsPage(all: true)),
            ),
          ],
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
      routes: [
        GoRoute(
          path: 'reading',
          pageBuilder: (_, s) => _page(s, const ReadingSettingsPage()),
        ),
        // Old places of pages that moved under Appearance.
        GoRoute(path: 'style', redirect: (_, _) => SettingsPaths.lyricsStyle),
        GoRoute(
          path: 'now-playing',
          redirect: (_, _) => SettingsPaths.nowPlayingLyrics,
        ),
      ],
    ),
    GoRoute(
      path: 'ai',
      // Holds for every page below too: none without a chat engine.
      redirect: (context, _) =>
          ProviderScope.containerOf(
                context,
                listen: false,
              ).read(chatCoreProvider) ==
              null
          ? SettingsPaths.root
          : null,
      pageBuilder: (_, s) => _page(s, const AiSettingsPage()),
      routes: [
        GoRoute(
          path: 'tools',
          pageBuilder: (_, s) => _page(s, const AiToolsPage()),
        ),
        GoRoute(
          path: 'skills',
          pageBuilder: (_, s) => _page(s, const AiSkillsPage()),
          routes: [
            buildSkillStoreRoute(),
            GoRoute(
              path: 'new',
              pageBuilder: (_, s) => _page(
                s,
                AiSkillEditorPage(
                  key: ValueKey(s.uri.query),
                  id: s.uri.queryParameters['copy'],
                  copy: s.uri.queryParameters.containsKey('copy'),
                  shown: switch (s.extra) {
                    final SkillDraft draft => draft,
                    _ => null,
                  },
                ),
              ),
              onExit: _askBeforeLeavingEditor,
            ),
            GoRoute(
              path: ':id',
              pageBuilder: (_, s) => _page(
                s,
                AiSkillEditorPage(
                  key: ValueKey(s.pathParameters['id']),
                  id: s.pathParameters['id'],
                ),
              ),
              onExit: _askBeforeLeavingEditor,
            ),
          ],
        ),
        GoRoute(
          path: 'prompts',
          pageBuilder: (_, s) => _page(s, const AiPromptsPage()),
          routes: [
            GoRoute(
              path: 'new',
              pageBuilder: (_, s) => _page(s, const AiPromptEditorPage()),
              onExit: _askBeforeLeavingEditor,
            ),
            GoRoute(
              path: ':index',
              pageBuilder: (_, s) => _page(
                s,
                AiPromptEditorPage(
                  key: ValueKey(s.pathParameters['index']),
                  // A link that is no number opens no prompt (the page leaves).
                  index: int.tryParse(s.pathParameters['index'] ?? '') ?? -1,
                ),
              ),
              onExit: _askBeforeLeavingEditor,
            ),
          ],
        ),
      ],
    ),
    GoRoute(
      path: 'data',
      pageBuilder: (_, s) => _page(s, const DataSettingsPage()),
      routes: [
        GoRoute(
          path: 'unreadable',
          pageBuilder: (_, s) => _page(s, const UnreadableFilesPage()),
        ),
        GoRoute(
          path: 'export',
          pageBuilder: (_, s) => _page(s, const BackupExportPage()),
        ),
        GoRoute(
          path: 'import',
          // Reached through the file dialog; nothing to show without a file.
          redirect: (context, _) =>
              ProviderScope.containerOf(
                context,
                listen: false,
              ).read(backupImportProvider) is BackupImportIdle
              ? SettingsPaths.data
              : null,
          pageBuilder: (_, s) => _page(s, const BackupImportPage()),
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

/// Leaving the prompt or skill editor by any route change (a sidebar item, the
/// top bar, a link) asks "Bỏ thay đổi?" when the editor holds unsaved edits;
/// the open editor page answers.
Future<bool> _askBeforeLeavingEditor(BuildContext context, GoRouterState _) {
  final guard = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(promptEditorGuardProvider);
  return Future.value(guard.mayLeave());
}

/// Sub-pages share the transition of the library detail pages.
Page<void> _page(GoRouterState state, Widget child) =>
    KDetailPage(key: state.pageKey, child: child);
