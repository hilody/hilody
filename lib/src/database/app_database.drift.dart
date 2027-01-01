// dart format width=80
// ignore_for_file: type=lint
import 'package:drift/drift.dart' as i0;
import 'package:hilody/src/database/tables/playback_stats.drift.dart' as i1;
import 'package:hilody/src/database/tables/library_source_tables.drift.dart'
    as i2;
import 'package:hilody/src/database/tables/library_track_tables.drift.dart'
    as i3;
import 'package:hilody/src/database/tables/playback_tables.drift.dart' as i4;
import 'package:hilody/src/database/tables/library_track_search.drift.dart'
    as i5;
import 'package:hilody/src/database/tables/library_membership_triggers.drift.dart'
    as i6;
import 'package:hilody/src/database/tables/library_collection_tables.drift.dart'
    as i7;
import 'package:hilody/src/database/tables/library_cover_tables.drift.dart'
    as i8;
import 'package:hilody/src/database/tables/custom_cover_triggers.drift.dart'
    as i9;
import 'package:hilody/src/database/tables/extension_tables.drift.dart' as i10;
import 'package:hilody/src/database/tables/remote_scan_node_tables.drift.dart'
    as i11;
import 'package:hilody/src/database/tables/remote_library_folder_tables.drift.dart'
    as i12;
import 'package:hilody/src/database/tables/library_track_edits_tables.drift.dart'
    as i13;
import 'package:hilody/src/database/tables/lyrics_tables.drift.dart' as i14;
import 'package:hilody/src/database/tables/lyrics_reading_tables.drift.dart'
    as i15;
import 'package:hilody/src/database/tables/lyrics_translation_tables.drift.dart'
    as i16;
import 'package:hilody/src/database/tables/song_speed_tables.drift.dart' as i17;
import 'package:hilody/src/database/tables/plugin_tables.drift.dart' as i18;
import 'package:hilody/src/database/tables/skin_tables.drift.dart' as i19;
import 'package:hilody/src/database/tables/ai_tables.drift.dart' as i20;
import 'package:hilody/src/database/tables/backup_tables.drift.dart' as i21;
import 'package:drift/internal/modular.dart' as i22;

abstract class $AppDatabase extends i0.GeneratedDatabase {
  $AppDatabase(i0.QueryExecutor e) : super(e);
  $AppDatabaseManager get managers => $AppDatabaseManager(this);
  late final i1.PlayStatsCtl playStatsCtl = i1.PlayStatsCtl(this);
  late final i2.$SourcesTable sources = i2.$SourcesTable(this);
  late final i3.$TracksTable tracks = i3.$TracksTable(this);
  late final i4.$PlayLogTable playLog = i4.$PlayLogTable(this);
  late final i4.$PlayStatsTable playStats = i4.$PlayStatsTable(this);
  late final i4.$QueueEntriesTable queueEntries = i4.$QueueEntriesTable(this);
  late final i3.$TrackDetailsTable trackDetails = i3.$TrackDetailsTable(this);
  late final i3.$TrackArtistsTable trackArtists = i3.$TrackArtistsTable(this);
  late final i3.$TrackComposersTable trackComposers = i3.$TrackComposersTable(
    this,
  );
  late final i3.$TrackAlbumArtistsTable trackAlbumArtists = i3
      .$TrackAlbumArtistsTable(this);
  late final i3.$TrackGenresTable trackGenres = i3.$TrackGenresTable(this);
  late final i2.$SourceMountsTable sourceMounts = i2.$SourceMountsTable(this);
  late final i2.$ExcludedFoldersTable excludedFolders = i2
      .$ExcludedFoldersTable(this);
  late final i5.TrackSearch trackSearch = i5.TrackSearch(this);
  late final i7.$PlaylistsTable playlists = i7.$PlaylistsTable(this);
  late final i7.$PlaylistEntriesTable playlistEntries = i7
      .$PlaylistEntriesTable(this);
  late final i7.$SavedItemsTable savedItems = i7.$SavedItemsTable(this);
  late final i7.$SavedItemTracksTable savedItemTracks = i7
      .$SavedItemTracksTable(this);
  late final i8.$CustomCoversTable customCovers = i8.$CustomCoversTable(this);
  late final i8.$CoverColorsTable coverColors = i8.$CoverColorsTable(this);
  late final i10.$ExtensionSchemaTable extensionSchema = i10
      .$ExtensionSchemaTable(this);
  late final i11.$RemoteScanNodesTable remoteScanNodes = i11
      .$RemoteScanNodesTable(this);
  late final i12.$RemoteLibraryFoldersTable remoteLibraryFolders = i12
      .$RemoteLibraryFoldersTable(this);
  late final i13.$TrackEditsTable trackEdits = i13.$TrackEditsTable(this);
  late final i14.$TrackLyricsChoicesTable trackLyricsChoices = i14
      .$TrackLyricsChoicesTable(this);
  late final i14.$LyricsPinsTable lyricsPins = i14.$LyricsPinsTable(this);
  late final i14.$LyricsRejectsTable lyricsRejects = i14.$LyricsRejectsTable(
    this,
  );
  late final i14.$OnlineLyricsTable onlineLyrics = i14.$OnlineLyricsTable(this);
  late final i15.$LyricsReadingsTable lyricsReadings = i15.$LyricsReadingsTable(
    this,
  );
  late final i15.$TrackReadingPrefsTable trackReadingPrefs = i15
      .$TrackReadingPrefsTable(this);
  late final i16.$LyricsTranslationsTable lyricsTranslations = i16
      .$LyricsTranslationsTable(this);
  late final i16.$TrackTranslationPrefsTable trackTranslationPrefs = i16
      .$TrackTranslationPrefsTable(this);
  late final i17.$SongSpeedsTable songSpeeds = i17.$SongSpeedsTable(this);
  late final i18.$PluginReposTable pluginRepos = i18.$PluginReposTable(this);
  late final i18.$PluginsTable plugins = i18.$PluginsTable(this);
  late final i18.$PluginDataTable pluginData = i18.$PluginDataTable(this);
  late final i18.$PlayMatchesTable playMatches = i18.$PlayMatchesTable(this);
  late final i19.$SkinsTable skins = i19.$SkinsTable(this);
  late final i20.$AiConversationsTable aiConversations = i20
      .$AiConversationsTable(this);
  late final i20.$AiMessagesTable aiMessages = i20.$AiMessagesTable(this);
  late final i20.$AiSkillsTable aiSkills = i20.$AiSkillsTable(this);
  late final i20.$AiStoreSkillsTable aiStoreSkills = i20.$AiStoreSkillsTable(
    this,
  );
  late final i21.$RestorePendingTable restorePending = i21.$RestorePendingTable(
    this,
  );
  i1.PlaybackStatsDrift get playbackStatsDrift =>
      i22.ReadDatabaseContainer(this)
          .accessor<i1.PlaybackStatsDrift>(i1.PlaybackStatsDrift.new);
  @override
  Iterable<i0.TableInfo<i0.Table, Object?>> get allTables =>
      allSchemaEntities.whereType<i0.TableInfo<i0.Table, Object?>>();
  @override
  List<i0.DatabaseSchemaEntity> get allSchemaEntities => [
    playStatsCtl,
    i1.$drift0,
    sources,
    tracks,
    playLog,
    playStats,
    i1.playLogStatsInsert,
    i1.playLogStatsUpdate,
    i1.playLogStatsDelete,
    queueEntries,
    i4.playLogTrackPlayed,
    i4.playLogPlayedAt,
    i4.playStatsLast,
    i4.queueEntriesTrack,
    i4.queueEntriesOrder,
    i4.queueEntriesShuffle,
    trackDetails,
    trackArtists,
    trackComposers,
    trackAlbumArtists,
    trackGenres,
    i3.tracksStatus,
    i3.tracksAddedAt,
    i3.tracksAlbumKey,
    i3.tracksAlbumBaseTitle,
    i3.tracksLanguage,
    i3.tracksCoverVersion,
    i3.tracksNameKey,
    i3.tracksVisible,
    i3.tracksOnlineLibrary,
    i3.tracksExcluded,
    i3.trackArtistsTrack,
    i3.trackComposersTrack,
    i3.trackAlbumArtistsTrack,
    i3.trackGenresTrack,
    sourceMounts,
    excludedFolders,
    i2.sourceMountsRoot,
    i2.excludedFoldersSource,
    trackSearch,
    i5.tracksSearchInsert,
    i5.tracksSearchDelete,
    i5.tracksSearchUpdate,
    i6.tracksLibInsert,
    i6.tracksLibUpdate,
    playlists,
    playlistEntries,
    i6.playlistEntriesLibraryInsert,
    i6.playlistEntriesLibraryRevive,
    savedItems,
    savedItemTracks,
    i7.playlistsFavoritesUnique,
    i7.playlistsMoodNameUnique,
    i7.playlistsOriginUnique,
    i7.playlistsOriginSource,
    i7.playlistEntriesOrder,
    i7.playlistEntriesTrack,
    i7.savedItemsLookup,
    i7.savedItemTracksTrack,
    customCovers,
    i9.customCoversPlaylistDelete,
    i9.customCoversPlaylistExistsInsert,
    i9.customCoversPlaylistExistsUpdate,
    coverColors,
    i8.customCoversCoverKey,
    extensionSchema,
    remoteScanNodes,
    remoteLibraryFolders,
    trackEdits,
    trackLyricsChoices,
    lyricsPins,
    lyricsRejects,
    onlineLyrics,
    lyricsReadings,
    trackReadingPrefs,
    lyricsTranslations,
    trackTranslationPrefs,
    songSpeeds,
    pluginRepos,
    plugins,
    pluginData,
    playMatches,
    skins,
    aiConversations,
    aiMessages,
    aiSkills,
    aiStoreSkills,
    restorePending,
    i12.remoteFolderKey,
    i15.lyricsReadingsLookup,
    i16.lyricsTranslationsLookup,
    i18.pluginsRepoEntry,
    i18.playMatchesTrack,
    i19.skinsRepoEntry,
    i20.aiConversationsLastMessage,
    i20.aiMessagesConversationSeq,
    i21.restorePendingKey,
    i21.restorePendingTrack,
  ];
  @override
  i0.StreamQueryUpdateRules
  get streamUpdateRules => const i0.StreamQueryUpdateRules([
    i0.WritePropagation(
      on: i0.TableUpdateQuery.onTableName(
        'play_log',
        limitUpdateKind: i0.UpdateKind.insert,
      ),
      result: [i0.TableUpdate('play_stats', kind: i0.UpdateKind.insert)],
    ),
    i0.WritePropagation(
      on: i0.TableUpdateQuery.onTableName(
        'play_log',
        limitUpdateKind: i0.UpdateKind.update,
      ),
      result: [
        i0.TableUpdate('play_stats', kind: i0.UpdateKind.update),
        i0.TableUpdate('play_stats', kind: i0.UpdateKind.delete),
        i0.TableUpdate('play_stats', kind: i0.UpdateKind.insert),
      ],
    ),
    i0.WritePropagation(
      on: i0.TableUpdateQuery.onTableName(
        'play_log',
        limitUpdateKind: i0.UpdateKind.delete,
      ),
      result: [
        i0.TableUpdate('play_stats', kind: i0.UpdateKind.update),
        i0.TableUpdate('play_stats', kind: i0.UpdateKind.delete),
      ],
    ),
    i0.WritePropagation(
      on: i0.TableUpdateQuery.onTableName(
        'sources',
        limitUpdateKind: i0.UpdateKind.delete,
      ),
      result: [i0.TableUpdate('source_mounts', kind: i0.UpdateKind.delete)],
    ),
    i0.WritePropagation(
      on: i0.TableUpdateQuery.onTableName(
        'sources',
        limitUpdateKind: i0.UpdateKind.delete,
      ),
      result: [i0.TableUpdate('excluded_folders', kind: i0.UpdateKind.delete)],
    ),
    i0.WritePropagation(
      on: i0.TableUpdateQuery.onTableName(
        'tracks',
        limitUpdateKind: i0.UpdateKind.insert,
      ),
      result: [i0.TableUpdate('track_search', kind: i0.UpdateKind.insert)],
    ),
    i0.WritePropagation(
      on: i0.TableUpdateQuery.onTableName(
        'tracks',
        limitUpdateKind: i0.UpdateKind.delete,
      ),
      result: [i0.TableUpdate('track_search', kind: i0.UpdateKind.insert)],
    ),
    i0.WritePropagation(
      on: i0.TableUpdateQuery.onTableName(
        'tracks',
        limitUpdateKind: i0.UpdateKind.update,
      ),
      result: [i0.TableUpdate('track_search', kind: i0.UpdateKind.insert)],
    ),
    i0.WritePropagation(
      on: i0.TableUpdateQuery.onTableName(
        'tracks',
        limitUpdateKind: i0.UpdateKind.insert,
      ),
      result: [i0.TableUpdate('tracks', kind: i0.UpdateKind.update)],
    ),
    i0.WritePropagation(
      on: i0.TableUpdateQuery.onTableName(
        'tracks',
        limitUpdateKind: i0.UpdateKind.update,
      ),
      result: [i0.TableUpdate('tracks', kind: i0.UpdateKind.update)],
    ),
    i0.WritePropagation(
      on: i0.TableUpdateQuery.onTableName(
        'playlists',
        limitUpdateKind: i0.UpdateKind.delete,
      ),
      result: [i0.TableUpdate('playlist_entries', kind: i0.UpdateKind.delete)],
    ),
    i0.WritePropagation(
      on: i0.TableUpdateQuery.onTableName(
        'playlist_entries',
        limitUpdateKind: i0.UpdateKind.insert,
      ),
      result: [i0.TableUpdate('tracks', kind: i0.UpdateKind.update)],
    ),
    i0.WritePropagation(
      on: i0.TableUpdateQuery.onTableName(
        'playlist_entries',
        limitUpdateKind: i0.UpdateKind.update,
      ),
      result: [i0.TableUpdate('tracks', kind: i0.UpdateKind.update)],
    ),
    i0.WritePropagation(
      on: i0.TableUpdateQuery.onTableName(
        'saved_items',
        limitUpdateKind: i0.UpdateKind.delete,
      ),
      result: [i0.TableUpdate('saved_item_tracks', kind: i0.UpdateKind.delete)],
    ),
    i0.WritePropagation(
      on: i0.TableUpdateQuery.onTableName(
        'playlists',
        limitUpdateKind: i0.UpdateKind.delete,
      ),
      result: [i0.TableUpdate('custom_covers', kind: i0.UpdateKind.delete)],
    ),
    i0.WritePropagation(
      on: i0.TableUpdateQuery.onTableName(
        'custom_covers',
        limitUpdateKind: i0.UpdateKind.insert,
      ),
      result: [],
    ),
    i0.WritePropagation(
      on: i0.TableUpdateQuery.onTableName(
        'custom_covers',
        limitUpdateKind: i0.UpdateKind.update,
      ),
      result: [],
    ),
    i0.WritePropagation(
      on: i0.TableUpdateQuery.onTableName(
        'sources',
        limitUpdateKind: i0.UpdateKind.delete,
      ),
      result: [i0.TableUpdate('remote_scan_nodes', kind: i0.UpdateKind.delete)],
    ),
    i0.WritePropagation(
      on: i0.TableUpdateQuery.onTableName(
        'sources',
        limitUpdateKind: i0.UpdateKind.delete,
      ),
      result: [
        i0.TableUpdate('remote_library_folders', kind: i0.UpdateKind.delete),
      ],
    ),
    i0.WritePropagation(
      on: i0.TableUpdateQuery.onTableName(
        'ai_conversations',
        limitUpdateKind: i0.UpdateKind.delete,
      ),
      result: [i0.TableUpdate('ai_messages', kind: i0.UpdateKind.delete)],
    ),
  ]);
}

class $AppDatabaseManager {
  final $AppDatabase _db;
  $AppDatabaseManager(this._db);
  i1.$PlayStatsCtlTableManager get playStatsCtl =>
      i1.$PlayStatsCtlTableManager(_db, _db.playStatsCtl);
  i2.$$SourcesTableTableManager get sources =>
      i2.$$SourcesTableTableManager(_db, _db.sources);
  i3.$$TracksTableTableManager get tracks =>
      i3.$$TracksTableTableManager(_db, _db.tracks);
  i4.$$PlayLogTableTableManager get playLog =>
      i4.$$PlayLogTableTableManager(_db, _db.playLog);
  i4.$$PlayStatsTableTableManager get playStats =>
      i4.$$PlayStatsTableTableManager(_db, _db.playStats);
  i4.$$QueueEntriesTableTableManager get queueEntries =>
      i4.$$QueueEntriesTableTableManager(_db, _db.queueEntries);
  i3.$$TrackDetailsTableTableManager get trackDetails =>
      i3.$$TrackDetailsTableTableManager(_db, _db.trackDetails);
  i3.$$TrackArtistsTableTableManager get trackArtists =>
      i3.$$TrackArtistsTableTableManager(_db, _db.trackArtists);
  i3.$$TrackComposersTableTableManager get trackComposers =>
      i3.$$TrackComposersTableTableManager(_db, _db.trackComposers);
  i3.$$TrackAlbumArtistsTableTableManager get trackAlbumArtists =>
      i3.$$TrackAlbumArtistsTableTableManager(_db, _db.trackAlbumArtists);
  i3.$$TrackGenresTableTableManager get trackGenres =>
      i3.$$TrackGenresTableTableManager(_db, _db.trackGenres);
  i2.$$SourceMountsTableTableManager get sourceMounts =>
      i2.$$SourceMountsTableTableManager(_db, _db.sourceMounts);
  i2.$$ExcludedFoldersTableTableManager get excludedFolders =>
      i2.$$ExcludedFoldersTableTableManager(_db, _db.excludedFolders);
  i5.$TrackSearchTableManager get trackSearch =>
      i5.$TrackSearchTableManager(_db, _db.trackSearch);
  i7.$$PlaylistsTableTableManager get playlists =>
      i7.$$PlaylistsTableTableManager(_db, _db.playlists);
  i7.$$PlaylistEntriesTableTableManager get playlistEntries =>
      i7.$$PlaylistEntriesTableTableManager(_db, _db.playlistEntries);
  i7.$$SavedItemsTableTableManager get savedItems =>
      i7.$$SavedItemsTableTableManager(_db, _db.savedItems);
  i7.$$SavedItemTracksTableTableManager get savedItemTracks =>
      i7.$$SavedItemTracksTableTableManager(_db, _db.savedItemTracks);
  i8.$$CustomCoversTableTableManager get customCovers =>
      i8.$$CustomCoversTableTableManager(_db, _db.customCovers);
  i8.$$CoverColorsTableTableManager get coverColors =>
      i8.$$CoverColorsTableTableManager(_db, _db.coverColors);
  i10.$$ExtensionSchemaTableTableManager get extensionSchema =>
      i10.$$ExtensionSchemaTableTableManager(_db, _db.extensionSchema);
  i11.$$RemoteScanNodesTableTableManager get remoteScanNodes =>
      i11.$$RemoteScanNodesTableTableManager(_db, _db.remoteScanNodes);
  i12.$$RemoteLibraryFoldersTableTableManager get remoteLibraryFolders => i12
      .$$RemoteLibraryFoldersTableTableManager(_db, _db.remoteLibraryFolders);
  i13.$$TrackEditsTableTableManager get trackEdits =>
      i13.$$TrackEditsTableTableManager(_db, _db.trackEdits);
  i14.$$TrackLyricsChoicesTableTableManager get trackLyricsChoices =>
      i14.$$TrackLyricsChoicesTableTableManager(_db, _db.trackLyricsChoices);
  i14.$$LyricsPinsTableTableManager get lyricsPins =>
      i14.$$LyricsPinsTableTableManager(_db, _db.lyricsPins);
  i14.$$LyricsRejectsTableTableManager get lyricsRejects =>
      i14.$$LyricsRejectsTableTableManager(_db, _db.lyricsRejects);
  i14.$$OnlineLyricsTableTableManager get onlineLyrics =>
      i14.$$OnlineLyricsTableTableManager(_db, _db.onlineLyrics);
  i15.$$LyricsReadingsTableTableManager get lyricsReadings =>
      i15.$$LyricsReadingsTableTableManager(_db, _db.lyricsReadings);
  i15.$$TrackReadingPrefsTableTableManager get trackReadingPrefs =>
      i15.$$TrackReadingPrefsTableTableManager(_db, _db.trackReadingPrefs);
  i16.$$LyricsTranslationsTableTableManager get lyricsTranslations =>
      i16.$$LyricsTranslationsTableTableManager(_db, _db.lyricsTranslations);
  i16.$$TrackTranslationPrefsTableTableManager get trackTranslationPrefs => i16
      .$$TrackTranslationPrefsTableTableManager(_db, _db.trackTranslationPrefs);
  i17.$$SongSpeedsTableTableManager get songSpeeds =>
      i17.$$SongSpeedsTableTableManager(_db, _db.songSpeeds);
  i18.$$PluginReposTableTableManager get pluginRepos =>
      i18.$$PluginReposTableTableManager(_db, _db.pluginRepos);
  i18.$$PluginsTableTableManager get plugins =>
      i18.$$PluginsTableTableManager(_db, _db.plugins);
  i18.$$PluginDataTableTableManager get pluginData =>
      i18.$$PluginDataTableTableManager(_db, _db.pluginData);
  i18.$$PlayMatchesTableTableManager get playMatches =>
      i18.$$PlayMatchesTableTableManager(_db, _db.playMatches);
  i19.$$SkinsTableTableManager get skins =>
      i19.$$SkinsTableTableManager(_db, _db.skins);
  i20.$$AiConversationsTableTableManager get aiConversations =>
      i20.$$AiConversationsTableTableManager(_db, _db.aiConversations);
  i20.$$AiMessagesTableTableManager get aiMessages =>
      i20.$$AiMessagesTableTableManager(_db, _db.aiMessages);
  i20.$$AiSkillsTableTableManager get aiSkills =>
      i20.$$AiSkillsTableTableManager(_db, _db.aiSkills);
  i20.$$AiStoreSkillsTableTableManager get aiStoreSkills =>
      i20.$$AiStoreSkillsTableTableManager(_db, _db.aiStoreSkills);
  i21.$$RestorePendingTableTableManager get restorePending =>
      i21.$$RestorePendingTableTableManager(_db, _db.restorePending);
}
