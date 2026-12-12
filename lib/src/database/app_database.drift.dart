// dart format width=80
// ignore_for_file: type=lint
import 'package:drift/drift.dart' as i0;
import 'package:kanaru/src/database/tables/playback_stats.drift.dart' as i1;
import 'package:kanaru/src/database/tables/library_source_tables.drift.dart'
    as i2;
import 'package:kanaru/src/database/tables/library_track_tables.drift.dart'
    as i3;
import 'package:kanaru/src/database/tables/playback_tables.drift.dart' as i4;
import 'package:kanaru/src/database/tables/library_track_search.drift.dart'
    as i5;
import 'package:kanaru/src/database/tables/library_membership_triggers.drift.dart'
    as i6;
import 'package:kanaru/src/database/tables/library_collection_tables.drift.dart'
    as i7;
import 'package:kanaru/src/database/tables/library_cover_tables.drift.dart'
    as i8;
import 'package:kanaru/src/database/tables/custom_cover_triggers.drift.dart'
    as i9;
import 'package:kanaru/src/database/tables/extension_tables.drift.dart' as i10;
import 'package:kanaru/src/database/tables/lyrics_tables.drift.dart' as i11;
import 'package:kanaru/src/database/tables/lyrics_translation_tables.drift.dart'
    as i12;
import 'package:kanaru/src/database/tables/song_speed_tables.drift.dart' as i13;
import 'package:kanaru/src/database/tables/plugin_tables.drift.dart' as i14;
import 'package:kanaru/src/database/tables/ai_tables.drift.dart' as i15;
import 'package:drift/internal/modular.dart' as i16;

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
  late final i8.$CustomCoversTable customCovers = i8.$CustomCoversTable(this);
  late final i8.$CoverColorsTable coverColors = i8.$CoverColorsTable(this);
  late final i10.$ExtensionSchemaTable extensionSchema = i10
      .$ExtensionSchemaTable(this);
  late final i11.$TrackLyricsChoicesTable trackLyricsChoices = i11
      .$TrackLyricsChoicesTable(this);
  late final i11.$LyricsPinsTable lyricsPins = i11.$LyricsPinsTable(this);
  late final i11.$LyricsRejectsTable lyricsRejects = i11.$LyricsRejectsTable(
    this,
  );
  late final i11.$OnlineLyricsTable onlineLyrics = i11.$OnlineLyricsTable(this);
  late final i12.$LyricsTranslationsTable lyricsTranslations = i12
      .$LyricsTranslationsTable(this);
  late final i12.$TrackTranslationPrefsTable trackTranslationPrefs = i12
      .$TrackTranslationPrefsTable(this);
  late final i13.$SongSpeedsTable songSpeeds = i13.$SongSpeedsTable(this);
  late final i14.$PluginReposTable pluginRepos = i14.$PluginReposTable(this);
  late final i14.$PluginsTable plugins = i14.$PluginsTable(this);
  late final i14.$PluginDataTable pluginData = i14.$PluginDataTable(this);
  late final i15.$AiConversationsTable aiConversations = i15
      .$AiConversationsTable(this);
  late final i15.$AiMessagesTable aiMessages = i15.$AiMessagesTable(this);
  i1.PlaybackStatsDrift get playbackStatsDrift =>
      i16.ReadDatabaseContainer(this)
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
    i7.playlistsFavoritesUnique,
    i7.playlistsMoodNameUnique,
    i7.playlistsOriginUnique,
    i7.playlistsOriginSource,
    i7.playlistEntriesOrder,
    i7.playlistEntriesTrack,
    i7.savedItemsLookup,
    customCovers,
    i9.customCoversPlaylistDelete,
    i9.customCoversPlaylistExistsInsert,
    i9.customCoversPlaylistExistsUpdate,
    coverColors,
    i8.customCoversCoverKey,
    extensionSchema,
    trackLyricsChoices,
    lyricsPins,
    lyricsRejects,
    onlineLyrics,
    lyricsTranslations,
    trackTranslationPrefs,
    songSpeeds,
    pluginRepos,
    plugins,
    pluginData,
    aiConversations,
    aiMessages,
    i12.lyricsTranslationsLookup,
    i14.pluginsRepoEntry,
    i15.aiConversationsLastMessage,
    i15.aiMessagesConversationSeq,
  ];
  @override
  i0.StreamQueryUpdateRules get streamUpdateRules =>
      const i0.StreamQueryUpdateRules([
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
          result: [
            i0.TableUpdate('excluded_folders', kind: i0.UpdateKind.delete),
          ],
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
          result: [
            i0.TableUpdate('playlist_entries', kind: i0.UpdateKind.delete),
          ],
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
  i8.$$CustomCoversTableTableManager get customCovers =>
      i8.$$CustomCoversTableTableManager(_db, _db.customCovers);
  i8.$$CoverColorsTableTableManager get coverColors =>
      i8.$$CoverColorsTableTableManager(_db, _db.coverColors);
  i10.$$ExtensionSchemaTableTableManager get extensionSchema =>
      i10.$$ExtensionSchemaTableTableManager(_db, _db.extensionSchema);
  i11.$$TrackLyricsChoicesTableTableManager get trackLyricsChoices =>
      i11.$$TrackLyricsChoicesTableTableManager(_db, _db.trackLyricsChoices);
  i11.$$LyricsPinsTableTableManager get lyricsPins =>
      i11.$$LyricsPinsTableTableManager(_db, _db.lyricsPins);
  i11.$$LyricsRejectsTableTableManager get lyricsRejects =>
      i11.$$LyricsRejectsTableTableManager(_db, _db.lyricsRejects);
  i11.$$OnlineLyricsTableTableManager get onlineLyrics =>
      i11.$$OnlineLyricsTableTableManager(_db, _db.onlineLyrics);
  i12.$$LyricsTranslationsTableTableManager get lyricsTranslations =>
      i12.$$LyricsTranslationsTableTableManager(_db, _db.lyricsTranslations);
  i12.$$TrackTranslationPrefsTableTableManager get trackTranslationPrefs => i12
      .$$TrackTranslationPrefsTableTableManager(_db, _db.trackTranslationPrefs);
  i13.$$SongSpeedsTableTableManager get songSpeeds =>
      i13.$$SongSpeedsTableTableManager(_db, _db.songSpeeds);
  i14.$$PluginReposTableTableManager get pluginRepos =>
      i14.$$PluginReposTableTableManager(_db, _db.pluginRepos);
  i14.$$PluginsTableTableManager get plugins =>
      i14.$$PluginsTableTableManager(_db, _db.plugins);
  i14.$$PluginDataTableTableManager get pluginData =>
      i14.$$PluginDataTableTableManager(_db, _db.pluginData);
  i15.$$AiConversationsTableTableManager get aiConversations =>
      i15.$$AiConversationsTableTableManager(_db, _db.aiConversations);
  i15.$$AiMessagesTableTableManager get aiMessages =>
      i15.$$AiMessagesTableTableManager(_db, _db.aiMessages);
}
