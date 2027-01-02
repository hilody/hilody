/// Public API of the app package (`package:hilody`), used by
/// `hilody_extensions` and extension packages.
library;

import 'dart:async' show unawaited;
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart' show Scaffold;
import 'package:media_kit/media_kit.dart';

import 'hilody_bootstrap.dart';
import 'hilody_error_app.dart';
import 'hilody_ios_start.dart';
import 'hilody_refused_db_app.dart';
import 'src/ai/ai_extension.dart';
import 'src/ai/state/chat_core_provider.dart';
import 'src/ai/ui/chat_host.dart';
import 'src/backup/data/backup_copy.dart';
import 'src/backup/state/backup_pending_provider.dart';
import 'src/database/app_database.dart';
import 'src/database/old_database_file.dart';
import 'src/database/state/database_providers.dart';
import 'src/extension/domain/local_copies.dart' show localCopiesDirName;
import 'src/extension/hilody_extension.dart';
import 'src/extension/state/extension_providers.dart';
import 'src/fonts/data/bundled_font_licenses.dart';
import 'src/fonts/data/font_downloader.dart';
import 'src/fonts/data/font_registrar.dart';
import 'src/fonts/data/font_storage.dart';
import 'src/fonts/data/startup_font.dart';
import 'src/fonts/state/font_providers.dart';
import 'src/foundation/app_logger.dart';
import 'src/library/data/cloud/native_cloud_media.dart';
import 'src/library/data/cloud/playback/cloud_track_bytes.dart';
import 'src/library/data/scan/ios_music_folder.dart';
import 'src/library/library_extension.dart';
import 'src/library/state/cloud/cloud_account_states_impl.dart';
import 'src/library/state/cloud/cloud_login_vault_provider.dart';
import 'src/library/state/cloud/cloud_play_touch.dart';
import 'src/library/state/edit/track_edits_providers.dart';
import 'src/library/ui/edit/tag_editor.dart' show tagSplitPageProvider;
import 'src/library/state/menus/other_source_entry.dart';
import 'src/library/ui/menus/ask_ai_entry.dart';
import 'src/library/state/menus/online_song_entry.dart';
import 'src/library/state/track_search_provider.dart';
import 'src/library/ui/menus/song_lyrics_entry.dart';
import 'src/lyrics/data/native_local_lyrics_reader.dart';
import 'src/lyrics/lyrics_extension.dart';
import 'src/lyrics/state/lyrics_reader_provider.dart';
import 'src/lyrics/state/track_lyrics_providers.dart';
import 'src/lyrics/state/translation/translation_engine_providers.dart';
import 'src/lyrics/ui/song_lyrics_entry_impl.dart';
import 'src/media/state/remote_covers_provider.dart';
import 'src/media/state/remote_cover_colors_provider.dart';
import 'src/online/online_extension.dart';
import 'src/online/state/online_data_providers.dart';
import 'src/online/state/online_cover_providers.dart';
import 'src/online/state/online_playback_providers.dart';
import 'src/online/ui/cloud/cloud_routes.dart';
import 'src/online/ui/match/open_other_source.dart';
import 'src/online/ui/menus/online_song_entry_impl.dart';
import 'src/online/ui/sheet/source_hold.dart';
import 'src/platform/data/app_paths_factory.dart';
import 'src/platform/data/edge_to_edge.dart';
import 'src/platform/data/file_device_id.dart';
import 'src/platform/data/ios_documents.dart';
import 'src/platform/data/ios_storage_volumes.dart';
import 'src/platform/data/json_settings_store.dart';
import 'src/platform/data/local_files/documents_audio_catalog.dart';
import 'src/platform/domain/network_cost.dart';
import 'src/platform/state/network_cost_provider.dart';
import 'src/platform/state/storage_volumes_provider.dart';
import 'src/platform/data/media_store/media_store_channel_client.dart';
import 'src/platform/data/native_library.dart';
import 'src/platform/domain/app_paths.dart';
import 'src/platform/domain/setting.dart';
import 'src/platform/domain/settings_store.dart';
import 'src/platform/domain/system_accent.dart';
import 'src/platform/state/device_id_provider.dart';
import 'src/platform/state/edge_to_edge_provider.dart';
import 'src/platform/state/platform_providers.dart';
import 'src/platform/state/settings_providers.dart';
import 'src/platform/state/system_accent_provider.dart';
import 'src/playback/data/autoeq_source.dart';
import 'src/playback/data/routed_remote_playback.dart';
import 'src/playback/domain/skin_seek_style.dart';
import 'src/playback/state/cloud_account_resolver.dart';
import 'src/playback/state/installed_skin_seek_styles_provider.dart';
import 'src/playback/state/playback_data_providers.dart';
import 'src/playback/state/seek_skin_random_provider.dart';
import 'src/plugins/data/install/sweep_and_restore.dart';
import 'src/plugins/data/logs/plugin_run_log.dart';
import 'src/plugins/data/skins/skin_files.dart';
import 'src/plugins/data/skins/skin_sweeper.dart';
import 'src/plugins/data/store/plugin_files.dart';
import 'src/plugins/domain/skins/skin_store_models.dart';
import 'src/plugins/state/chat_plugins_usable_provider.dart';
import 'src/plugins/state/skins/installed_skin_seek_source.dart';
import 'src/plugins/state/source_lyrics_port_provider.dart';
import 'src/router/state/router_provider.dart';
import 'src/router/ui/hilody_app.dart';
import 'src/screens/plugins/web/web_page_host.dart';
import 'src/screens/screens_extension.dart';
import 'src/screens/settings/state/appearance_settings.dart';
import 'src/screens/settings/ui/library/artist_split_page.dart';
import 'src/screens/settings/ui/library/genre_split_page.dart';
import 'src/shell/ui/ask_ai_entry_shell.dart';
import 'src/shell/ui/chat_host_shell.dart';
import 'src/shell/ui/playback_notice_listener.dart' as notice_listener;

export 'src/database/database.dart';
export 'src/extension/domain/license.dart';
export 'src/extension/hilody_extension.dart';
export 'src/extension/state/extension_providers.dart'
    show proFeatureStatusProvider;
export 'src/extension/state/extension_registry.dart';
export 'src/extension/state/registry_entries.dart';
export 'src/platform/domain/app_paths.dart' show AppPaths;
export 'src/platform/domain/background_task.dart';
export 'src/platform/state/background_task_provider.dart'
    show backgroundTasksProvider;
// The frame of a page that an extension adds to Settings.
export 'src/screens/settings/ui/settings_scaffold.dart' show SettingsScaffold;
// Local copies of remote tracks: what an extension gives the app and what the
// app gives it. test/extension/local_copies_exports_test.dart pins this group.
export 'src/extension/domain/local_copies.dart';
export 'src/foundation/async/cancel_token.dart';
export 'src/library/data/cloud/playback/cloud_track_bytes.dart'
    show acceptTrackBody;
export 'src/library/ui/info/song_info_formats.dart' show formatBytes;
export 'src/platform/domain/network_cost.dart';
export 'src/platform/state/network_cost_provider.dart' show networkCostProvider;
export 'src/playback/domain/track_bytes.dart';
export 'src/playback/state/playback_data_providers.dart'
    show baseTrackBytesProvider, trackBytesProvider;

// Searching plugin sources and making the rows of their songs, for an
// extension. test/extension/local_copies_exports_test.dart pins what it gets.
export 'src/online/data/run/streaming_run_client.dart' show StreamingRunClient;
export 'src/online/data/tracks/online_track_writer.dart'
    show OnlineTrackWriter, OnlineWriteRefused;
export 'src/online/domain/contract/online_card.dart';
export 'src/online/domain/contract/online_page.dart';
export 'src/online/domain/contract/stream_answer.dart';
export 'src/online/domain/failure/online_failure.dart';
export 'src/online/state/online_data_providers.dart'
    show onlineTrackWriterProvider, streamingRunClientProvider;

// What the Offline tab, the Home shelf and the Settings block of an extension
// are built from. Filter field, shelf, cards and notices come from hilody_ui.
export 'src/foundation/text/text_fold.dart' show foldDiacritics;
export 'src/library/domain/browse/browse_items.dart' show AlbumSummary;
export 'src/library/domain/library_tabs.dart' show LibraryTab;
export 'src/library/domain/playlists/playlist_models.dart' show PlaylistSummary;
export 'src/library/state/history/local_day_provider.dart'
    show localDayProvider;
export 'src/library/state/home/home_store_provider.dart' show homeStoreProvider;
export 'src/library/state/playlists/playlist_providers.dart'
    show playlistsProvider;
export 'src/library/ui/browse/day_header_bar.dart' show DayHeaderBar;
export 'src/library/ui/browse/library_list_scaffold.dart'
    show libraryBarGutter, libraryGutter, libraryRowGutter;
export 'src/library/ui/browse/page_layer_scope.dart' show PageLayerScope;
export 'src/library/ui/browse/play_actions.dart' show playAll, shuffleAll;
export 'src/library/ui/browse/play_shuffle_buttons.dart'
    show PlayShuffleButtons;
export 'src/library/ui/collections/album_tile.dart' show AlbumCard, AlbumTile;
export 'src/library/ui/history/history_labels.dart' show historyDayLabel;
export 'src/library/ui/history/history_line_metrics.dart'
    show HistoryLineMetrics;
export 'src/library/ui/library_locations.dart' show LibraryLocations;
export 'src/library/ui/library_settings_links.dart'
    show librarySettingsOfflineLocation;
export 'src/library/ui/menus/menu_actions.dart' show MenuAction;
export 'src/library/ui/menus/menu_items.dart' show addToPlaylistRow;
export 'src/library/ui/menus/menu_model.dart'
    show MenuHeader, MenuImage, MenuItemId, MenuItemSpec, MenuSpec;
export 'src/library/ui/menus/open_menu.dart' show openMenu;
export 'src/library/ui/playlist_common/playlist_cover.dart' show PlaylistCover;
export 'src/library/ui/playlists/list/playlist_tile.dart' show PlaylistTile;
export 'src/library/ui/selection/selection_inset.dart'
    show SelectionInsetSliver;
export 'src/library/ui/songs/song_grid_card.dart' show SongGridCard;
export 'src/library/ui/songs/song_tile.dart' show SongTile;
export 'src/media/domain/play_context.dart';
export 'src/media/domain/track_art.dart' show TrackArt;
export 'src/media/domain/track_id.dart' show TrackId;
export 'src/media/domain/track_info.dart' show TrackInfo;
export 'src/screens/home/ui/home_shelf.dart' show HomeCardKind, HomeShelf;

// What an extension that drives the app from outside its UI needs.
// test/extension/outside_control_exports_test.dart pins this group.
export 'src/library/state/play/play_requests.dart'
    show playIds, playRequestsProvider;
export 'src/playback/domain/repeat_mode.dart' show RepeatMode;
export 'src/playback/domain/undo_token.dart';
export 'src/playback/state/player_controller.dart' show PlayerController;
export 'src/playback/state/player_ready.dart' show playerReadyProvider;
export 'src/playback/state/sleep_timer_provider.dart' show sleepTimerProvider;
export 'src/playback/state/playback_providers.dart'
    show
        nowPlayingProvider,
        openedPlayingProvider,
        playbackLoadingProvider,
        playerControllerProvider,
        transportViewProvider;
export 'src/playback/state/volume_controls.dart'
    show VolumeControls, VolumeView, volumeControlsProvider, volumeViewProvider;
export 'src/playback/domain/now_playing.dart';
export 'src/playback/state/now_playing_panel.dart' show nowPlayingPanelProvider;
export 'src/playback/domain/playback_loading.dart';
export 'src/playback/domain/playback_notice.dart';
export 'src/playback/domain/playback_views.dart';
export 'src/playback/domain/queue_state.dart' show QueueItem;
export 'src/playback/state/playback_position_provider.dart'
    show playbackPositionProvider;
export 'src/playback/state/queue_totals_provider.dart'
    show queueRemainingProvider;
export 'src/playback/state/queue_view_provider.dart' show queueViewProvider;
export 'src/media/domain/library_keys.dart' show AlbumKey, ArtistKey, groupKey;
export 'src/media/domain/remote_track_info.dart';
export 'src/media/domain/track_id.dart';
export 'src/media/domain/track_info.dart';
export 'src/playback/domain/playable.dart';
export 'src/playback/domain/remote_origin.dart';
export 'src/playback/domain/remote_playback.dart'
    show RemoteOpenOptions, RemotePlayback;
export 'src/playback/state/playback_data_providers.dart'
    show playableResolverProvider, remotePlaybackProvider;
export 'src/library/data/browse/song_sections_query.dart' show SongListData;
export 'src/library/domain/browse/browse_items.dart'
    show AlbumSummary, ArtistRole, ArtistSummary;
export 'src/library/domain/browse/list_sort.dart' show BrowseList;
export 'src/library/domain/browse/song_scope.dart';
export 'src/library/domain/browse/sort_order.dart' show SortOrder;
export 'src/library/domain/playlists/playlist_models.dart'
    show PlaylistDetail, PlaylistEntryView, PlaylistSummary;
export 'src/library/state/browse/collection_providers.dart'
    show CollectionViewKey, albumListProvider, artistListProvider;
export 'src/library/state/browse/detail_providers.dart'
    show
        albumArtistNameProvider,
        albumDetailProvider,
        artistDetailProvider,
        composerDetailProvider;
export 'src/library/state/browse/list_prefs_providers.dart'
    show
        DetailPageKey,
        artistTabRoleProvider,
        detailSortProvider,
        libraryListViewsProvider;
export 'src/library/state/browse/song_list_providers.dart'
    show SongListKey, songListDataProvider, trackRowLoaderProvider;
export 'src/library/state/playlists/playlist_providers.dart'
    show
        favoritesSummaryProvider,
        playlistDetailProvider,
        sortedPlaylistsProvider;
export 'src/library/domain/playlists/playlist_sort.dart' show filterPlaylists;
export 'src/library/domain/search/library_search.dart' show LibraryKeyMatches;
export 'src/library/state/library_search_provider.dart'
    show
        librarySearchAlbumCardsProvider,
        librarySearchAlbumsProvider,
        librarySearchArtistCardsProvider,
        librarySearchArtistsProvider,
        librarySearchSongsProvider;
export 'src/library/domain/custom_cover_controller.dart' show CustomCoverKind;
export 'src/library/state/custom_cover_providers.dart' show CustomCoverItem;
export 'src/library/state/shown_cover_provider.dart'
    show
        ShownAutomaticCover,
        ShownCover,
        ShownCoverLoading,
        ShownCoverQuery,
        ShownCustomCover,
        shownCoverProvider;
export 'src/media/domain/cover_files.dart' show CoverSize, coverRelativePath;
export 'src/media/domain/remote_covers.dart'
    show
        RemoteCoverFiles,
        RemoteCoverLoad,
        RemoteCoverNone,
        RemoteCoverRef,
        RemoteCoverResult,
        RemoteCovers,
        remoteCoverOfTrack;
export 'src/media/state/remote_covers_provider.dart' show remoteCoversProvider;
export 'src/playback/state/cover_providers.dart' show coverColorsProvider;
export 'src/lyrics/domain/lyrics.dart' show LyricLine, Lyrics;
export 'src/lyrics/domain/lyrics_status.dart';
export 'src/lyrics/state/stored_track_lyrics_provider.dart'
    show storedTrackLyricsProvider;
export 'src/lyrics/state/translation/translation_view.dart'
    show TranslationView;
export 'src/lyrics/ui/translation/shown_translation.dart'
    show shownTranslationProvider;
export 'src/playback/data/waveform_repository.dart'
    show WaveformLoad, WaveformRepository;
export 'src/playback/domain/waveform.dart'
    show NoWaveform, Ready, RetryLater, WaveformResult;
export 'src/playback/state/waveform_providers.dart'
    show waveformRepositoryProvider;
export 'src/playback/domain/now_playing_cover.dart';
export 'src/playback/domain/seek_bar_options.dart';
export 'src/playback/domain/seek_bar_style.dart' show SeekBarStyle;
export 'src/playback/domain/seek_paint.dart';
export 'src/playback/domain/seek_style_draw.dart'
    show SeekColourSource, SeekStyleDraw;
export 'src/playback/domain/seek_style_resolver.dart'
    show DrawnBuiltin, DrawnSeekStyle, DrawnSkin;
export 'src/playback/domain/skin_seek_style.dart'
    show InstalledSkinSeekStyle, SkinAssetReader;
export 'src/playback/state/seek_bar_style_provider.dart' show seekPaintProvider;
export 'src/playback/state/seek_skin_random_provider.dart'
    show seekArcDrawProvider, seekRandomMainDrawProvider;
export 'src/playback/state/seek_style_draw_provider.dart'
    show seekFallbackDrawProvider;
export 'src/screens/settings/state/display_settings.dart'
    show nowPlayingCoverProvider;
export 'src/screens/settings/ui/soon_row.dart' show SoonRow;
export 'src/playback/domain/outside_listens.dart' show OutsideListens;
export 'src/playback/state/listen_recorder_provider.dart'
    show outsideListensProvider;
export 'src/router/state/router_provider.dart' show routerProvider;
export 'src/screens/settings/state/appearance_settings.dart'
    show AppLanguage, appLanguageProvider;

// What the account page of an extension's cloud source needs.
export 'src/library/data/cloud/cloud_account_repository.dart'
    show
        AccountPrefill,
        AccountResult,
        Added,
        AlreadyAdded,
        CloudAccountRepository,
        DifferentRoot,
        DuplicateOf,
        Edited,
        NeedsFolderDecision,
        NeedsPassword;
export 'src/library/data/cloud/cloud_accounts_query.dart' show CloudAccountView;
export 'src/library/state/cloud/browse/folder_browse_controller.dart'
    show forgetCloudListings, refreshCloudRoot;
export 'src/library/state/cloud/cloud_account_states_impl.dart'
    show
        checkingRepository,
        cloudStatusProvider,
        withCloudAccount,
        withCloudAccountFrom;
export 'src/library/state/cloud/cloud_accounts_providers.dart'
    show cloudAccountRepositoryProvider, cloudAccountsProvider;
export 'src/library/state/cloud/cloud_sync_controller.dart'
    show CloudSyncStatus, SyncPhase;
export 'src/online/ui/cloud/accounts/account_list_page.dart'
    show CloudAccountPage;
export 'src/online/ui/cloud/accounts/account_status_band.dart'
    show AccountStatusBand;
export 'src/online/ui/cloud/accounts/delete_account_dialog.dart'
    show deleteAccount;
export 'src/online/ui/cloud/accounts/library_section.dart'
    show CloudLibrarySection;
export 'src/online/ui/cloud/accounts/rescan_actions.dart' show RescanActions;
export 'src/online/ui/cloud/cloud_kinds.dart' show CloudKind;
export 'src/library/ui/folders/folder_locations.dart' show FolderLocation;
export 'src/online/ui/cloud/cloud_routes.dart' show openCloudAccountPage;
export 'src/library/state/cloud/cloud_login_vault_provider.dart'
    show cloudKeyringCheckProvider;
export 'src/platform/domain/link_opener.dart'
    show ExternalLinkOpener, LinkOpener;
export 'src/platform/domain/secure_screen.dart' show SecureScreen;
export 'src/platform/state/link_opener_provider.dart'
    show externalLinkOpenerProvider, linkOpenerProvider;
export 'src/platform/state/secure_screen_provider.dart'
    show secureScreenProvider;

// What an extension wraps the plugin `fetch` with and serves a local stream
// with. test/extension/fetch_exports_test.dart pins this group.
export 'src/plugins/data/run/fetch_handler.dart'
    show JobContext, PluginFetchHandler;
export 'src/plugins/data/run/run_cancel.dart' show RunCancel;
export 'src/plugins/domain/run/plugin_engine.dart'
    show EngineFetchOutcome, EngineFetchRequest, EngineFetchResponse;
export 'src/plugins/domain/package/plugin_kind.dart' show PluginKind;
export 'src/plugins/domain/package/plugin_manifest.dart' show PluginManifest;
export 'src/plugins/state/installed_manifest_provider.dart';
export 'src/plugins/state/plugin_run_provider.dart'
    show baseFetchHandlerProvider, pluginFetchHandlerProvider;
export 'src/plugins/state/source_problems_provider.dart';
export 'src/playback/data/stream_proxy/loopback_listener.dart'
    show BindServer, LoopbackListener;
export 'src/playback/data/stream_proxy/proxy_limits.dart' show ProxyLimits;
export 'src/playback/data/stream_proxy/proxy_routes.dart' show RouteHandler;
export 'src/playback/data/stream_proxy/proxy_token.dart' show ProxyToken;
export 'src/online/state/source/source_group_provider.dart';
export 'src/screens/plugins/plugin_slots.dart' hide readSlot;

/// Extensions of the public app, registered before any bundled (Pro) ones.
const List<HilodyExtension> builtInExtensions = [
  ScreensExtension(),
  LibraryExtension(),
  LyricsExtension(),
  OnlineExtension(),
  AiExtension(),
];

/// The default translation target follows the app language: the lyrics module
/// cannot read the appearance setting, so the app hands it over here.
final translationAppLanguageOverride = translationAppLanguageProvider
    .overrideWith((ref) => ref.watch(appLanguageProvider).name);

/// The chat reaches the shell and the router only through [ChatHost]; the app
/// supplies the shell's implementation here.
final chatHostOverride = chatHostProvider.overrideWith(
  (ref) => ChatHostShell(ref, () => ref.read(routerProvider)),
);

/// The "Ask AI" entry of menus and screens: attaches a chip and opens the
/// chat (panel on desktop, page on the phone).
final askAiEntryOverride = askAiEntryProvider.overrideWith(
  (ref) => ref.watch(chatCoreProvider) == null
      ? null
      : AskAiEntryShell(ref, () => ref.read(routerProvider)),
);

/// Chat plugins are offered only where a chat engine can run them.
final chatPluginsUsableOverride = chatPluginsUsableProvider.overrideWith(
  (ref) => ref.watch(chatCoreProvider) != null,
);

/// Plugin streams play through the online module's loopback proxy. The player
/// reads this provider once and keeps the instance (it is app-lifetime).
final pluginRemotePlaybackOverride = pluginRemotePlaybackProvider.overrideWith(
  (ref) => ref.read(onlineRemotePlaybackProvider),
);

/// Cloud streams play through the library module's loopback proxy. App-lifetime.
final cloudRemotePlaybackOverride = cloudRemotePlaybackProvider.overrideWith(
  (ref) => ref.read(cloudPlaybackProvider),
);

final remotePlaybackOverride = remotePlaybackProvider.overrideWith(
  (ref) => RoutedRemotePlayback(
    plugin: ref.read(pluginRemotePlaybackProvider),
    cloud: ref.read(cloudRemotePlaybackProvider),
  ),
);

/// Cloud lyrics port wired to the live cloud account sessions.
final cloudLyricsOverride = cloudLyricsProvider.overrideWith(
  (ref) => ref.read(cloudLyricsServiceProvider),
);

/// Source Song Info refreshes share the session throttle with playback.
final cloudSongRefreshOverride = cloudSongRefreshProvider.overrideWith(
  (ref) => ref.read(cloudPlayTouchProvider).refreshSong,
);

/// Tapping a dimmed gone source row checks the server in the background under
/// the same 30 s per-track throttle so a restored song clears its gone state.
final cloudGoneRetryOverride = cloudGoneRetryProvider.overrideWith(
  (ref) =>
      (id, uid) => ref.read(cloudPlayTouchProvider).refreshSong(id, uid: uid),
);

/// Resolves cloud account availability for track rows without per-row SQL.
final cloudAccountStatesAppOverride = cloudAccountStatesOverride(
  (track) => track.cloudSourceUid == null
      ? null
      : (uid: track.cloudSourceUid!, gone: track.cloudGone),
);

/// Opens the cloud account edit page from blocked song rows.
final openCloudAccountOverride = openCloudAccountProvider.overrideWithValue(
  openCloudAccountPage,
);

/// Opens the cloud account edit page from playback notices.
final openCloudAccountNoticeOverride = notice_listener.openCloudAccountProvider
    .overrideWith(
      (ref, router) =>
          (kind, uid) =>
              unawaited(router.push<void>(cloudAccountPath(kind, uid))),
    );

/// Opens the prefilled add-account page for tracks from a removed cloud source.
final openCloudAccountReAddOverride = openCloudAccountReAddProvider
    .overrideWithValue(
      (context, uid) => unawaited(openCloudAccountReAdd(context, uid)),
    );

/// Opens the bytes of cloud songs for work that is not playback.
final cloudTrackBytesOverride = baseTrackBytesProvider.overrideWith(
  (ref) => CloudTrackBytes(
    db: ref.watch(appDatabaseProvider),
    sessions: ref.watch(cloudAccountSessionsProvider),
    usable: (kind) => ref.read(cloudSourceBlockProvider(kind)) == null,
    isOffline: () =>
        ref.read(networkCostProvider).current == NetworkCostLevel.offline,
  ),
);

/// Composition-root overrides wiring cloud playback, lyrics, account states,
/// account navigation, source Song Info refresh and track bytes.
final List<Override> cloudAppOverrides = [
  cloudRemotePlaybackOverride,
  cloudLyricsOverride,
  cloudSongRefreshOverride,
  cloudGoneRetryOverride,
  cloudAccountStatesAppOverride,
  openCloudAccountOverride,
  openCloudAccountNoticeOverride,
  openCloudAccountReAddOverride,
  cloudTrackBytesOverride,
];

/// The `music.lyrics` script of streaming plugins runs in the online module's
/// per-install queue.
final sourceLyricsOverride = sourceLyricsPortProvider.overrideWith(
  (ref) => ref.read(onlineSourceLyricsProvider),
);

/// Covers of plugin songs come from the online module's cache. The port is
/// read when a cover is asked for, and the cache is app-lifetime.
final remoteCoversOverride = remoteCoversProvider.overrideWith(
  (ref) => ref.read(onlineRemoteCoversProvider),
);

/// Tag edits of plugin songs are laid over their cards by the online module.
final pluginTrackRebuilderOverride = pluginTrackRebuilderProvider.overrideWith(
  (ref) => ref.read(onlineTrackRebuilderProvider),
);

/// "Dấu tách" of the edit screen opens the split settings over the form, so
/// its draft stays.
final tagSplitPageOverride = tagSplitPageProvider.overrideWithValue(
  (context, {required genre}) => Scaffold(
    body: SafeArea(
      child: genre ? const GenreSplitPage() : const ArtistSplitPage(),
    ),
  ),
);

/// A held source opens its web page: the plugin's own page comes back when it
/// is still there.
final onlineWebPageOverride = onlineWebPageProvider.overrideWithValue((
  context, {
  required installId,
  required url,
}) {
  final host = WebPageHost.of(context);
  if (!host.showExisting(installId)) unawaited(host.open(installId, url));
});

/// Colours of plugin covers come from the online module, which computes and
/// stores them. Read when colours are asked for; app-lifetime.
final remoteCoverColorsOverride = remoteCoverColorsSourceProvider.overrideWith(
  (ref) => ref.read(onlineRemoteCoverColorsProvider),
);

InstalledSkinSeekStyles _toInstalledSkinSeekStyles(
  List<InstalledSeekbarSkinRecord> records,
) => InstalledSkinSeekStyles([
  for (final r in records)
    InstalledSkinSeekStyle(
      installId: r.installId,
      name: r.name,
      version: r.version,
      sha256: r.sha256,
      revision: r.revision,
      author: r.author,
      description: r.description,
      spec: r.spec,
      readAsset: r.readAsset,
      readPreview: r.readPreview,
      readManifest: r.readManifest,
      unreadable: switch (r.unreadableReason) {
        SkinUnreadableReason.broken => UnreadableReason.broken,
        SkinUnreadableReason.packageMissing => UnreadableReason.packageMissing,
        SkinUnreadableReason.reinstallFromFile =>
          UnreadableReason.reinstallFromFile,
        null => null,
      },
      previewLight: r.previewLight,
      previewDark: r.previewDark,
      hasUpdate: r.hasUpdate,
    ),
]);

/// Maps installed skin store [views] into playback [InstalledSkinSeekStyles]
/// using the skin-store validator and bounded readers in
/// `plugins/state/skins/installed_skin_seek_source.dart`.
InstalledSkinSeekStyles buildInstalledSkinSeekStyles(
  Iterable<InstalledSkinView> views, {
  required Set<String> updateIds,
  required SkinFiles files,
  Duration readTimeout = defaultSkinFileReadTimeout,
}) => _toInstalledSkinSeekStyles(
  buildInstalledSeekbarSkinRecords(
    views,
    updateIds: updateIds,
    files: files,
    readTimeout: readTimeout,
  ),
);

class _InstalledSkinSeekStylesAdapter extends InstalledSkinSeekStylesNotifier {
  List<InstalledSeekbarSkinRecord>? _lastRecords;
  InstalledSkinSeekStyles? _lastStyles;

  @override
  AsyncValue<InstalledSkinSeekStyles> build() =>
      ref.watch(installedSeekbarSkinsSourceProvider).whenData((records) {
        if (identical(records, _lastRecords) && _lastStyles != null) {
          return _lastStyles!;
        }
        _lastRecords = records;
        return _lastStyles = _toInstalledSkinSeekStyles(records);
      });
}

/// Composition-root override wiring [installedSkinSeekStylesProvider] to the
/// live skin store in `plugins/state/skins/`.
final installedSkinSeekStylesOverride = installedSkinSeekStylesProvider
    .overrideWith(_InstalledSkinSeekStylesAdapter.new);

/// Builds the root [ProviderScope] widget mounted by [runHilody].
///
/// Exposed so bootstrap tests exercise the real composition-root override list
/// and startup provider watches directly.
Widget buildHilodyRoot({
  required BootstrapResult started,
  required FontRegistrar fontRegistrar,
  required Future<bool> Function() resolveWindowMode,
  required bool edgeToEdge,
  SystemAccentSource Function()? createSystemAccent,
  String? documents,
  List<Override> overrides = const [],
  Widget child = const HilodyApp(),
}) {
  final cloudMedia = NativeCloudMedia(
    started.paths.cacheDir,
    db: started.database,
  );
  return ProviderScope(
    // A failed read shows at once; the screen has its own Retry.
    retry: (_, _) => null,
    overrides: [
      if (documents != null)
        storageVolumesProvider.overrideWithValue(IosStorageVolumes(documents)),
      nativeVersionsProvider.overrideWithValue(started.nativeVersions),
      appPathsProvider.overrideWithValue(started.paths),
      settingsStoreProvider.overrideWithValue(started.settings),
      deviceIdProvider.overrideWithValue(started.deviceId),
      fontLoaderProvider.overrideWithValue(fontRegistrar),
      edgeToEdgeResolverProvider.overrideWithValue(resolveWindowMode),
      edgeToEdgeProvider.overrideWith(
        () => EdgeToEdgeNotifier(initial: edgeToEdge),
      ),
      if (createSystemAccent != null)
        systemAccentSourceProvider.overrideWith((ref) {
          final source = createSystemAccent();
          ref.onDispose(
            () => unawaited(
              source.dispose().catchError((Object e, StackTrace st) {
                Logger('startup').fine('System accent dispose failed', e, st);
              }),
            ),
          );
          return source;
        }),
      appDatabaseProvider.overrideWithValue(started.database),
      extensionRegistryProvider.overrideWithValue(started.registry),
      localCopiesProvider.overrideWithValue(started.registry.localCopies),
      aiSourceKindsProvider.overrideWithValue(
        aiSourceKinds(started.registry.cloudSources),
      ),
      localCopiesUiProvider.overrideWithValue(started.registry.localCopiesUi),
      localLyricsReaderProvider.overrideWithValue(NativeLocalLyricsReader()),
      songLyricsEntryProvider.overrideWithValue(const LyricsSongEntry()),
      onlineSongEntryProvider.overrideWithValue(const OnlineSongEntryImpl()),
      otherSourceEntryProvider.overrideWithValue(const OtherSourceEntryImpl()),
      translationAppLanguageOverride,
      chatHostOverride,
      askAiEntryOverride,
      chatPluginsUsableOverride,
      pluginRemotePlaybackOverride,
      ...cloudAppOverrides,
      remotePlaybackOverride,
      sourceLyricsOverride,
      cloudServicesOverride(
        decode: cloudMedia.decode,
        saveCover: cloudMedia.saveCover,
      ),
      remoteCoversOverride,
      remoteCoverColorsOverride,
      pluginTrackRebuilderOverride,
      tagSplitPageOverride,
      onlineWebPageOverride,
      installedSkinSeekStylesOverride,
      ...started.registry.overrides,
      ...overrides,
    ],
    child: Consumer(
      builder: (_, ref, child) {
        // Start the schedule even when no account page is opened.
        ref.watch(cloudSyncProvider);
        ref.watch(cloudPlayTouchBootstrapProvider);
        ref.watch(cloudLoginCleanupProvider);
        // Lines of an imported backup are written when their songs show up.
        ref.watch(backupRetryProvider);
        // Keep random seek bar skin reconciliation alive from startup so
        // removing a skin from the store turns random off when <2 remain.
        ref.listen(seekRandomStateProvider, (_, _) {});
        return child!;
      },
      child: child,
    ),
  );
}

/// Resets a refused database and cleans installed plugin/skin package folders,
/// plugin run logs and local copies of remote tracks under [paths.dataDir]
/// using the existing storage roots and sweeper helpers.
///
/// The refused database files are preflighted and deleted first so a preflight
/// or permission failure leaves installed packages untouched. If the process is
/// interrupted between database deletion and package cleanup, the next start
/// either sees the still-refused DB or opens a fresh DB whose startup sweepers
/// remove any remaining unreferenced package directories and logs. Copies left
/// behind are for whatever keeps them to remove.
Future<void> resetRefusedDatabaseData(AppPaths paths) async {
  final dbFile = File('${paths.dataDir.path}/$databaseFileName');
  await deleteRefusedDatabaseFiles(dbFile);
  await PluginSweeper.sweepUnreferenced(
    PluginFiles(paths.dataDir),
    PluginRunLog.forDataDir(paths.dataDir),
  );
  await SkinSweeper.sweepUnreferenced(SkinFiles(paths.dataDir));
  // Local copies are named by track id: a new database would hand those ids to
  // other tracks. A linked folder only loses the link.
  final copies = '${paths.dataDir.path}/$localCopiesDirName';
  switch (await FileSystemEntity.type(copies, followLinks: false)) {
    case FileSystemEntityType.link:
      await Link(copies).delete();
    case FileSystemEntityType.directory:
      await Directory(copies).delete(recursive: true);
    default:
  }
}

/// Whether [resetRefusedDatabaseData] would delete a local copy. A linked
/// folder keeps its files.
bool _hasLocalCopies(AppPaths paths) {
  final copies = Directory('${paths.dataDir.path}/$localCopiesDirName');
  try {
    return FileSystemEntity.typeSync(copies.path, followLinks: false) ==
            FileSystemEntityType.directory &&
        copies.listSync().any((entry) => entry is File);
  } on FileSystemException {
    return false;
  }
}

/// Builds the startup error app for [error]: [HilodyRefusedDbApp] when the
/// schema guard or migration preflight refused the database and [paths] are
/// known, else [HilodyErrorApp].
Widget buildStartupErrorApp({
  required Object error,
  required AppPaths? paths,
  required SettingsStore? settings,
  required Future<void> Function() onRestart,
}) {
  final refusedReason = refusedDatabaseReasonOf(error);
  if (refusedReason != null && paths != null) {
    final savedLang = settings == null
        ? null
        : readSetting(settings, savedAppLanguageSetting);
    final locale = savedLang == null ? null : Locale(savedLang.name);
    return HilodyRefusedDbApp(
      reason: refusedReason,
      technicalDetail: '$error',
      locale: locale,
      hasLocalCopies: _hasLocalCopies(paths),
      onDeleteAndRestart: () async {
        await resetRefusedDatabaseData(paths);
        await onRestart();
      },
    );
  }
  return HilodyErrorApp(error: error);
}

bool _loggingInitialized = false;
bool _mediaKitInitialized = false;

/// Starts the app: native library, paths, settings, device id, database, extensions, then the UI.
/// [extensions] are registered after the built-in ones. [overrides] are extra
/// provider overrides, added to the app's own; overriding a provider that is
/// already overridden here is an error, so tests override inner providers such
/// as `onlineRemotePlaybackProvider`. A refused database opens
/// [HilodyRefusedDbApp] (allowing the user to delete the refused database and
/// installed plugin/skin packages and restart); any other startup failure is
/// logged and shown by [HilodyErrorApp].
Future<void> runHilody({
  List<HilodyExtension> extensions = const [],
  List<Override> overrides = const [],
}) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!_loggingInitialized) {
    _loggingInitialized = true;
    setupLogging();
    registerAutoEqLicense();
  }
  await _launchHilody(extensions: extensions, overrides: overrides);
}

Future<void> _launchHilody({
  required List<HilodyExtension> extensions,
  required List<Override> overrides,
}) async {
  AppPaths? resolvedPaths;
  SettingsStore? resolvedSettings;
  final BootstrapResult started;
  final String? documents;
  try {
    // The only place media_kit is initialised; modules never call it.
    if (!_mediaKitInitialized) {
      MediaKit.ensureInitialized();
      _mediaKitInitialized = true;
    }
    documents = Platform.isIOS ? await iosDocumentsPath() : null;
    started = await bootstrap(
      extensions: [...builtInExtensions, ...extensions],
      loadNative: loadNativeLibrary,
      createPaths: () async =>
          resolvedPaths = await createAppPaths(documents: documents),
      openSettings: (paths) async =>
          resolvedSettings = await JsonSettingsStore.open(
            File('${paths.configDir.path}/settings.json'),
          ),
      loadDeviceId: (paths) async {
        final file = File('${paths.dataDir.path}/device_id');
        final id = await FileDeviceId(file).load();
        // Every start: installs made before this have the file in the backup.
        if (Platform.isIOS) await excludeFromBackup(file);
        return id;
      },
      openDatabase: (paths) =>
          AppDatabase.file(File('${paths.dataDir.path}/$databaseFileName')),
      recoverDatabase: Platform.isIOS ? recoverOldDatabase : null,
      repairDatabase: documents != null
          ? (db, settings) => prepareIosFolders(
              db,
              documents!,
              settings,
              DocumentsAudioCatalog(),
            )
          : null,
    );
  } on Object catch (e, st) {
    Logger('startup').severe('Startup failed', e, st);
    runApp(
      buildStartupErrorApp(
        error: e,
        paths: resolvedPaths,
        settings: resolvedSettings,
        onRestart: () =>
            _launchHilody(extensions: extensions, overrides: overrides),
      ),
    );
    return;
  }

  // The chosen font must be in the engine before the first frame. Never
  // throws: an unusable font falls back to the default.
  final fontRegistrar = FontRegistrar();
  final fontWatch = Stopwatch()..start();
  try {
    final fontId = await prepareStartupFont(
      paths: started.paths,
      settings: started.settings,
      registrar: fontRegistrar,
    );
    Logger('startup')
        .info('Font "$fontId" ready in ${fontWatch.elapsedMilliseconds} ms');
  } on Object catch (e, st) {
    Logger('startup').warning('Startup font failed', e, st);
  }

  // Android 10 and later: pages run under the system navigation bar. Never
  // throws: on a failure the system bar stays as it was.
  Future<bool> resolveWindowMode() => resolveEdgeToEdge(
    isAndroid: Platform.isAndroid,
    sdkInt: MediaStoreChannelClient().sdkInt,
  );
  final edgeToEdge = await resolveWindowMode();

  registerBundledFontLicenses();
  // Licences of downloaded fonts: not needed for the first frame.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    registerInstalledCatalogLicenses(FontStorage(started.paths), fontRegistrar);
    // A backup copy that a closed app left behind, up to 512 MiB.
    unawaited(
      deleteBackupCopies(
        started.paths.cacheDir,
        before: DateTime.now().microsecondsSinceEpoch,
      ),
    );
  });

  runApp(
    buildHilodyRoot(
      started: started,
      fontRegistrar: fontRegistrar,
      resolveWindowMode: resolveWindowMode,
      edgeToEdge: edgeToEdge,
      createSystemAccent: systemAccentFactoryFor(Platform.operatingSystem),
      documents: documents,
      overrides: overrides,
    ),
  );
}
