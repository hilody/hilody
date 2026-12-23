// dart format width=80
// ignore_for_file: type=lint
import 'package:drift/drift.dart' as i0;
import 'package:hilody/src/database/tables/lyrics_reading_tables.drift.dart'
    as i1;
import 'package:hilody/src/database/tables/lyrics_reading_tables.dart' as i2;
import 'package:drift/src/runtime/query_builder/query_builder.dart' as i3;
import 'package:hilody/src/database/tables/library_track_tables.drift.dart'
    as i4;
import 'package:drift/internal/modular.dart' as i5;

typedef $$LyricsReadingsTableCreateCompanionBuilder =
    i1.LyricsReadingsCompanion Function({
      required String contentHash,
      required String source,
      required String language,
      required String linesJson,
      i0.Value<String?> engineVersion,
      i0.Value<String?> dictVersion,
      i0.Value<String?> settingsJson,
      i0.Value<bool> complete,
      required int updatedAt,
      i0.Value<int> rowid,
    });
typedef $$LyricsReadingsTableUpdateCompanionBuilder =
    i1.LyricsReadingsCompanion Function({
      i0.Value<String> contentHash,
      i0.Value<String> source,
      i0.Value<String> language,
      i0.Value<String> linesJson,
      i0.Value<String?> engineVersion,
      i0.Value<String?> dictVersion,
      i0.Value<String?> settingsJson,
      i0.Value<bool> complete,
      i0.Value<int> updatedAt,
      i0.Value<int> rowid,
    });

class $$LyricsReadingsTableFilterComposer
    extends i0.Composer<i0.GeneratedDatabase, i1.$LyricsReadingsTable> {
  $$LyricsReadingsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  i0.ColumnFilters<String> get contentHash => $composableBuilder(
    column: $table.contentHash,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<String> get source => $composableBuilder(
    column: $table.source,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<String> get language => $composableBuilder(
    column: $table.language,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<String> get linesJson => $composableBuilder(
    column: $table.linesJson,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<String> get engineVersion => $composableBuilder(
    column: $table.engineVersion,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<String> get dictVersion => $composableBuilder(
    column: $table.dictVersion,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<String> get settingsJson => $composableBuilder(
    column: $table.settingsJson,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<bool> get complete => $composableBuilder(
    column: $table.complete,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => i0.ColumnFilters(column),
  );
}

class $$LyricsReadingsTableOrderingComposer
    extends i0.Composer<i0.GeneratedDatabase, i1.$LyricsReadingsTable> {
  $$LyricsReadingsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  i0.ColumnOrderings<String> get contentHash => $composableBuilder(
    column: $table.contentHash,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<String> get source => $composableBuilder(
    column: $table.source,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<String> get language => $composableBuilder(
    column: $table.language,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<String> get linesJson => $composableBuilder(
    column: $table.linesJson,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<String> get engineVersion => $composableBuilder(
    column: $table.engineVersion,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<String> get dictVersion => $composableBuilder(
    column: $table.dictVersion,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<String> get settingsJson => $composableBuilder(
    column: $table.settingsJson,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<bool> get complete => $composableBuilder(
    column: $table.complete,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => i0.ColumnOrderings(column),
  );
}

class $$LyricsReadingsTableAnnotationComposer
    extends i0.Composer<i0.GeneratedDatabase, i1.$LyricsReadingsTable> {
  $$LyricsReadingsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  i0.GeneratedColumn<String> get contentHash => $composableBuilder(
    column: $table.contentHash,
    builder: (column) => column,
  );

  i0.GeneratedColumn<String> get source =>
      $composableBuilder(column: $table.source, builder: (column) => column);

  i0.GeneratedColumn<String> get language =>
      $composableBuilder(column: $table.language, builder: (column) => column);

  i0.GeneratedColumn<String> get linesJson =>
      $composableBuilder(column: $table.linesJson, builder: (column) => column);

  i0.GeneratedColumn<String> get engineVersion => $composableBuilder(
    column: $table.engineVersion,
    builder: (column) => column,
  );

  i0.GeneratedColumn<String> get dictVersion => $composableBuilder(
    column: $table.dictVersion,
    builder: (column) => column,
  );

  i0.GeneratedColumn<String> get settingsJson => $composableBuilder(
    column: $table.settingsJson,
    builder: (column) => column,
  );

  i0.GeneratedColumn<bool> get complete =>
      $composableBuilder(column: $table.complete, builder: (column) => column);

  i0.GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$LyricsReadingsTableTableManager
    extends
        i0.RootTableManager<
          i0.GeneratedDatabase,
          i1.$LyricsReadingsTable,
          i1.LyricsReadingRow,
          i1.$$LyricsReadingsTableFilterComposer,
          i1.$$LyricsReadingsTableOrderingComposer,
          i1.$$LyricsReadingsTableAnnotationComposer,
          $$LyricsReadingsTableCreateCompanionBuilder,
          $$LyricsReadingsTableUpdateCompanionBuilder,
          (
            i1.LyricsReadingRow,
            i0.BaseReferences<
              i0.GeneratedDatabase,
              i1.$LyricsReadingsTable,
              i1.LyricsReadingRow
            >,
          ),
          i1.LyricsReadingRow,
          i0.PrefetchHooks Function()
        > {
  $$LyricsReadingsTableTableManager(
    i0.GeneratedDatabase db,
    i1.$LyricsReadingsTable table,
  ) : super(
        i0.TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              i1.$$LyricsReadingsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              i1.$$LyricsReadingsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () => i1
              .$$LyricsReadingsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                i0.Value<String> contentHash = const i0.Value.absent(),
                i0.Value<String> source = const i0.Value.absent(),
                i0.Value<String> language = const i0.Value.absent(),
                i0.Value<String> linesJson = const i0.Value.absent(),
                i0.Value<String?> engineVersion = const i0.Value.absent(),
                i0.Value<String?> dictVersion = const i0.Value.absent(),
                i0.Value<String?> settingsJson = const i0.Value.absent(),
                i0.Value<bool> complete = const i0.Value.absent(),
                i0.Value<int> updatedAt = const i0.Value.absent(),
                i0.Value<int> rowid = const i0.Value.absent(),
              }) => i1.LyricsReadingsCompanion(
                contentHash: contentHash,
                source: source,
                language: language,
                linesJson: linesJson,
                engineVersion: engineVersion,
                dictVersion: dictVersion,
                settingsJson: settingsJson,
                complete: complete,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String contentHash,
                required String source,
                required String language,
                required String linesJson,
                i0.Value<String?> engineVersion = const i0.Value.absent(),
                i0.Value<String?> dictVersion = const i0.Value.absent(),
                i0.Value<String?> settingsJson = const i0.Value.absent(),
                i0.Value<bool> complete = const i0.Value.absent(),
                required int updatedAt,
                i0.Value<int> rowid = const i0.Value.absent(),
              }) => i1.LyricsReadingsCompanion.insert(
                contentHash: contentHash,
                source: source,
                language: language,
                linesJson: linesJson,
                engineVersion: engineVersion,
                dictVersion: dictVersion,
                settingsJson: settingsJson,
                complete: complete,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<i1.$LyricsReadingsTable, i1.LyricsReadingRow>(
                    table,
                  ),
                  i0.BaseReferences<
                    i0.GeneratedDatabase,
                    i1.$LyricsReadingsTable,
                    i1.LyricsReadingRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$LyricsReadingsTableProcessedTableManager =
    i0.ProcessedTableManager<
      i0.GeneratedDatabase,
      i1.$LyricsReadingsTable,
      i1.LyricsReadingRow,
      i1.$$LyricsReadingsTableFilterComposer,
      i1.$$LyricsReadingsTableOrderingComposer,
      i1.$$LyricsReadingsTableAnnotationComposer,
      $$LyricsReadingsTableCreateCompanionBuilder,
      $$LyricsReadingsTableUpdateCompanionBuilder,
      (
        i1.LyricsReadingRow,
        i0.BaseReferences<
          i0.GeneratedDatabase,
          i1.$LyricsReadingsTable,
          i1.LyricsReadingRow
        >,
      ),
      i1.LyricsReadingRow,
      i0.PrefetchHooks Function()
    >;
typedef $$TrackReadingPrefsTableCreateCompanionBuilder =
    i1.TrackReadingPrefsCompanion Function({
      i0.Value<int> trackId,
      i0.Value<bool?> enabled,
      i0.Value<String?> style,
      i0.Value<String?> source,
      required int updatedAt,
      i0.Value<String?> aiPlugin,
      i0.Value<int?> aiPluginInstalledAt,
    });
typedef $$TrackReadingPrefsTableUpdateCompanionBuilder =
    i1.TrackReadingPrefsCompanion Function({
      i0.Value<int> trackId,
      i0.Value<bool?> enabled,
      i0.Value<String?> style,
      i0.Value<String?> source,
      i0.Value<int> updatedAt,
      i0.Value<String?> aiPlugin,
      i0.Value<int?> aiPluginInstalledAt,
    });

final class $$TrackReadingPrefsTableReferences
    extends
        i0.BaseReferences<
          i0.GeneratedDatabase,
          i1.$TrackReadingPrefsTable,
          i1.TrackReadingPref
        > {
  $$TrackReadingPrefsTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static i4.$TracksTable _trackIdTable(i0.GeneratedDatabase db) =>
      i5.ReadDatabaseContainer(db)
          .resultSet<i4.$TracksTable>('tracks')
          .createAlias('track_reading_prefs__track_id__tracks__id');

  i4.$$TracksTableProcessedTableManager get trackId {
    final $_column = $_itemColumn<int>('track_id')!;

    final manager = i4
        .$$TracksTableTableManager(
          $_db,
          i5.ReadDatabaseContainer($_db).resultSet<i4.$TracksTable>('tracks'),
        )
        .filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_trackIdTable($_db));
    if (item == null) return manager;
    return i0.ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$TrackReadingPrefsTableFilterComposer
    extends i0.Composer<i0.GeneratedDatabase, i1.$TrackReadingPrefsTable> {
  $$TrackReadingPrefsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  i0.ColumnFilters<bool> get enabled => $composableBuilder(
    column: $table.enabled,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<String> get style => $composableBuilder(
    column: $table.style,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<String> get source => $composableBuilder(
    column: $table.source,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<String> get aiPlugin => $composableBuilder(
    column: $table.aiPlugin,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<int> get aiPluginInstalledAt => $composableBuilder(
    column: $table.aiPluginInstalledAt,
    builder: (column) => i0.ColumnFilters(column),
  );

  i4.$$TracksTableFilterComposer get trackId {
    final i4.$$TracksTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.trackId,
      referencedTable: i5.ReadDatabaseContainer($db)
          .resultSet<i4.$TracksTable>('tracks'),
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => i4.$$TracksTableFilterComposer(
            $db: $db,
            $table: i5.ReadDatabaseContainer($db)
                .resultSet<i4.$TracksTable>('tracks'),
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$TrackReadingPrefsTableOrderingComposer
    extends i0.Composer<i0.GeneratedDatabase, i1.$TrackReadingPrefsTable> {
  $$TrackReadingPrefsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  i0.ColumnOrderings<bool> get enabled => $composableBuilder(
    column: $table.enabled,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<String> get style => $composableBuilder(
    column: $table.style,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<String> get source => $composableBuilder(
    column: $table.source,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<String> get aiPlugin => $composableBuilder(
    column: $table.aiPlugin,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<int> get aiPluginInstalledAt => $composableBuilder(
    column: $table.aiPluginInstalledAt,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i4.$$TracksTableOrderingComposer get trackId {
    final i4.$$TracksTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.trackId,
      referencedTable: i5.ReadDatabaseContainer($db)
          .resultSet<i4.$TracksTable>('tracks'),
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => i4.$$TracksTableOrderingComposer(
            $db: $db,
            $table: i5.ReadDatabaseContainer($db)
                .resultSet<i4.$TracksTable>('tracks'),
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$TrackReadingPrefsTableAnnotationComposer
    extends i0.Composer<i0.GeneratedDatabase, i1.$TrackReadingPrefsTable> {
  $$TrackReadingPrefsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  i0.GeneratedColumn<bool> get enabled =>
      $composableBuilder(column: $table.enabled, builder: (column) => column);

  i0.GeneratedColumn<String> get style =>
      $composableBuilder(column: $table.style, builder: (column) => column);

  i0.GeneratedColumn<String> get source =>
      $composableBuilder(column: $table.source, builder: (column) => column);

  i0.GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  i0.GeneratedColumn<String> get aiPlugin =>
      $composableBuilder(column: $table.aiPlugin, builder: (column) => column);

  i0.GeneratedColumn<int> get aiPluginInstalledAt => $composableBuilder(
    column: $table.aiPluginInstalledAt,
    builder: (column) => column,
  );

  i4.$$TracksTableAnnotationComposer get trackId {
    final i4.$$TracksTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.trackId,
      referencedTable: i5.ReadDatabaseContainer($db)
          .resultSet<i4.$TracksTable>('tracks'),
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => i4.$$TracksTableAnnotationComposer(
            $db: $db,
            $table: i5.ReadDatabaseContainer($db)
                .resultSet<i4.$TracksTable>('tracks'),
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$TrackReadingPrefsTableTableManager
    extends
        i0.RootTableManager<
          i0.GeneratedDatabase,
          i1.$TrackReadingPrefsTable,
          i1.TrackReadingPref,
          i1.$$TrackReadingPrefsTableFilterComposer,
          i1.$$TrackReadingPrefsTableOrderingComposer,
          i1.$$TrackReadingPrefsTableAnnotationComposer,
          $$TrackReadingPrefsTableCreateCompanionBuilder,
          $$TrackReadingPrefsTableUpdateCompanionBuilder,
          (i1.TrackReadingPref, i1.$$TrackReadingPrefsTableReferences),
          i1.TrackReadingPref,
          i0.PrefetchHooks Function({bool trackId})
        > {
  $$TrackReadingPrefsTableTableManager(
    i0.GeneratedDatabase db,
    i1.$TrackReadingPrefsTable table,
  ) : super(
        i0.TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              i1.$$TrackReadingPrefsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () => i1
              .$$TrackReadingPrefsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              i1.$$TrackReadingPrefsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                i0.Value<int> trackId = const i0.Value.absent(),
                i0.Value<bool?> enabled = const i0.Value.absent(),
                i0.Value<String?> style = const i0.Value.absent(),
                i0.Value<String?> source = const i0.Value.absent(),
                i0.Value<int> updatedAt = const i0.Value.absent(),
                i0.Value<String?> aiPlugin = const i0.Value.absent(),
                i0.Value<int?> aiPluginInstalledAt = const i0.Value.absent(),
              }) => i1.TrackReadingPrefsCompanion(
                trackId: trackId,
                enabled: enabled,
                style: style,
                source: source,
                updatedAt: updatedAt,
                aiPlugin: aiPlugin,
                aiPluginInstalledAt: aiPluginInstalledAt,
              ),
          createCompanionCallback:
              ({
                i0.Value<int> trackId = const i0.Value.absent(),
                i0.Value<bool?> enabled = const i0.Value.absent(),
                i0.Value<String?> style = const i0.Value.absent(),
                i0.Value<String?> source = const i0.Value.absent(),
                required int updatedAt,
                i0.Value<String?> aiPlugin = const i0.Value.absent(),
                i0.Value<int?> aiPluginInstalledAt = const i0.Value.absent(),
              }) => i1.TrackReadingPrefsCompanion.insert(
                trackId: trackId,
                enabled: enabled,
                style: style,
                source: source,
                updatedAt: updatedAt,
                aiPlugin: aiPlugin,
                aiPluginInstalledAt: aiPluginInstalledAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<i1.$TrackReadingPrefsTable, i1.TrackReadingPref>(
                    table,
                  ),
                  i1.$$TrackReadingPrefsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({trackId = false}) {
            return i0.PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends i0.TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (trackId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.trackId,
                        referencedTable: i1.$$TrackReadingPrefsTableReferences
                            ._trackIdTable(db),
                        referencedColumn: i1.$$TrackReadingPrefsTableReferences
                            ._trackIdTable(db)
                            .id,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$TrackReadingPrefsTableProcessedTableManager =
    i0.ProcessedTableManager<
      i0.GeneratedDatabase,
      i1.$TrackReadingPrefsTable,
      i1.TrackReadingPref,
      i1.$$TrackReadingPrefsTableFilterComposer,
      i1.$$TrackReadingPrefsTableOrderingComposer,
      i1.$$TrackReadingPrefsTableAnnotationComposer,
      $$TrackReadingPrefsTableCreateCompanionBuilder,
      $$TrackReadingPrefsTableUpdateCompanionBuilder,
      (i1.TrackReadingPref, i1.$$TrackReadingPrefsTableReferences),
      i1.TrackReadingPref,
      i0.PrefetchHooks Function({bool trackId})
    >;
i0.Index get lyricsReadingsLookup => i0.Index(
  'lyrics_readings_lookup',
  'CREATE INDEX lyrics_readings_lookup ON lyrics_readings (content_hash, language, updated_at)',
);

class $LyricsReadingsTable extends i2.LyricsReadings
    with i0.TableInfo<$LyricsReadingsTable, i1.LyricsReadingRow> {
  @override
  final i0.GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LyricsReadingsTable(this.attachedDatabase, [this._alias]);
  static const i0.VerificationMeta _contentHashMeta = const i0.VerificationMeta(
    'contentHash',
  );
  @override
  late final i0.GeneratedColumn<String> contentHash =
      i0.GeneratedColumn<String>(
        'content_hash',
        aliasedName,
        false,
        type: i0.DriftSqlType.string,
        requiredDuringInsert: true,
      );
  static const i0.VerificationMeta _sourceMeta = const i0.VerificationMeta(
    'source',
  );
  @override
  late final i0.GeneratedColumn<String> source = i0.GeneratedColumn<String>(
    'source',
    aliasedName,
    false,
    type: i0.DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const i0.VerificationMeta _languageMeta = const i0.VerificationMeta(
    'language',
  );
  @override
  late final i0.GeneratedColumn<String> language = i0.GeneratedColumn<String>(
    'language',
    aliasedName,
    false,
    check: () => i3.ComparableExpr(language.length).isBetweenValues(2, 7),
    type: i0.DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const i0.VerificationMeta _linesJsonMeta = const i0.VerificationMeta(
    'linesJson',
  );
  @override
  late final i0.GeneratedColumn<String> linesJson = i0.GeneratedColumn<String>(
    'lines_json',
    aliasedName,
    false,
    check: () =>
        i3.ComparableExpr(linesJson.length)
            .isSmallerOrEqualValue(i2.ReadingLimits.maxLinesJsonLength),
    type: i0.DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const i0.VerificationMeta _engineVersionMeta =
      const i0.VerificationMeta('engineVersion');
  @override
  late final i0.GeneratedColumn<String> engineVersion =
      i0.GeneratedColumn<String>(
        'engine_version',
        aliasedName,
        true,
        type: i0.DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const i0.VerificationMeta _dictVersionMeta = const i0.VerificationMeta(
    'dictVersion',
  );
  @override
  late final i0.GeneratedColumn<String> dictVersion =
      i0.GeneratedColumn<String>(
        'dict_version',
        aliasedName,
        true,
        type: i0.DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const i0.VerificationMeta _settingsJsonMeta =
      const i0.VerificationMeta('settingsJson');
  @override
  late final i0.GeneratedColumn<String> settingsJson =
      i0.GeneratedColumn<String>(
        'settings_json',
        aliasedName,
        true,
        type: i0.DriftSqlType.string,
        requiredDuringInsert: false,
      );
  static const i0.VerificationMeta _completeMeta = const i0.VerificationMeta(
    'complete',
  );
  @override
  late final i0.GeneratedColumn<bool> complete = i0.GeneratedColumn<bool>(
    'complete',
    aliasedName,
    false,
    type: i0.DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: i0.GeneratedColumn.constraintIsAlways(
      'CHECK ("complete" IN (0, 1))',
    ),
    defaultValue: const i3.Constant(true),
  );
  static const i0.VerificationMeta _updatedAtMeta = const i0.VerificationMeta(
    'updatedAt',
  );
  @override
  late final i0.GeneratedColumn<int> updatedAt = i0.GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: i0.DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<i0.GeneratedColumn> get $columns => [
    contentHash,
    source,
    language,
    linesJson,
    engineVersion,
    dictVersion,
    settingsJson,
    complete,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'lyrics_readings';
  @override
  i0.VerificationContext validateIntegrity(
    i0.Insertable<i1.LyricsReadingRow> instance, {
    bool isInserting = false,
  }) {
    final context = i0.VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('content_hash')) {
      context.handle(
        _contentHashMeta,
        contentHash.isAcceptableOrUnknown(
          data['content_hash']!,
          _contentHashMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_contentHashMeta);
    }
    if (data.containsKey('source')) {
      context.handle(
        _sourceMeta,
        source.isAcceptableOrUnknown(data['source']!, _sourceMeta),
      );
    } else if (isInserting) {
      context.missing(_sourceMeta);
    }
    if (data.containsKey('language')) {
      context.handle(
        _languageMeta,
        language.isAcceptableOrUnknown(data['language']!, _languageMeta),
      );
    } else if (isInserting) {
      context.missing(_languageMeta);
    }
    if (data.containsKey('lines_json')) {
      context.handle(
        _linesJsonMeta,
        linesJson.isAcceptableOrUnknown(data['lines_json']!, _linesJsonMeta),
      );
    } else if (isInserting) {
      context.missing(_linesJsonMeta);
    }
    if (data.containsKey('engine_version')) {
      context.handle(
        _engineVersionMeta,
        engineVersion.isAcceptableOrUnknown(
          data['engine_version']!,
          _engineVersionMeta,
        ),
      );
    }
    if (data.containsKey('dict_version')) {
      context.handle(
        _dictVersionMeta,
        dictVersion.isAcceptableOrUnknown(
          data['dict_version']!,
          _dictVersionMeta,
        ),
      );
    }
    if (data.containsKey('settings_json')) {
      context.handle(
        _settingsJsonMeta,
        settingsJson.isAcceptableOrUnknown(
          data['settings_json']!,
          _settingsJsonMeta,
        ),
      );
    }
    if (data.containsKey('complete')) {
      context.handle(
        _completeMeta,
        complete.isAcceptableOrUnknown(data['complete']!, _completeMeta),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<i0.GeneratedColumn> get $primaryKey => {contentHash, source, language};
  @override
  i1.LyricsReadingRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return i1.LyricsReadingRow(
      contentHash: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.string,
        data['${effectivePrefix}content_hash'],
      )!,
      source: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.string,
        data['${effectivePrefix}source'],
      )!,
      language: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.string,
        data['${effectivePrefix}language'],
      )!,
      linesJson: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.string,
        data['${effectivePrefix}lines_json'],
      )!,
      engineVersion: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.string,
        data['${effectivePrefix}engine_version'],
      ),
      dictVersion: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.string,
        data['${effectivePrefix}dict_version'],
      ),
      settingsJson: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.string,
        data['${effectivePrefix}settings_json'],
      ),
      complete: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.bool,
        data['${effectivePrefix}complete'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $LyricsReadingsTable createAlias(String alias) {
    return $LyricsReadingsTable(attachedDatabase, alias);
  }
}

class LyricsReadingRow extends i0.DataClass
    implements i0.Insertable<i1.LyricsReadingRow> {
  final String contentHash;

  /// Source key: e.g. `'engine'` or a plugin's `install_id` (no foreign key).
  final String source;

  /// BCP 47 language code (`ja`, `zh`, `ko`, …); shape-checked only.
  final String language;

  /// JSON object mapping exact source line text to its serialized reading.
  final String linesJson;

  /// On-device engine version that produced this row; null for plugin rows.
  final String? engineVersion;

  /// On-device dictionary version used; null when no dictionary was needed or
  /// for plugin rows.
  final String? dictVersion;

  /// `{pluginVersion, model}` of an AI plugin run; null for on-device rows.
  final String? settingsJson;

  /// False while the chunks of an AI run are still arriving.
  final bool complete;
  final int updatedAt;
  const LyricsReadingRow({
    required this.contentHash,
    required this.source,
    required this.language,
    required this.linesJson,
    this.engineVersion,
    this.dictVersion,
    this.settingsJson,
    required this.complete,
    required this.updatedAt,
  });
  @override
  Map<String, i0.Expression> toColumns(bool nullToAbsent) {
    final map = <String, i0.Expression>{};
    map['content_hash'] = i0.Variable<String>(contentHash);
    map['source'] = i0.Variable<String>(source);
    map['language'] = i0.Variable<String>(language);
    map['lines_json'] = i0.Variable<String>(linesJson);
    if (!nullToAbsent || engineVersion != null) {
      map['engine_version'] = i0.Variable<String>(engineVersion);
    }
    if (!nullToAbsent || dictVersion != null) {
      map['dict_version'] = i0.Variable<String>(dictVersion);
    }
    if (!nullToAbsent || settingsJson != null) {
      map['settings_json'] = i0.Variable<String>(settingsJson);
    }
    map['complete'] = i0.Variable<bool>(complete);
    map['updated_at'] = i0.Variable<int>(updatedAt);
    return map;
  }

  i1.LyricsReadingsCompanion toCompanion(bool nullToAbsent) {
    return i1.LyricsReadingsCompanion(
      contentHash: i0.Value(contentHash),
      source: i0.Value(source),
      language: i0.Value(language),
      linesJson: i0.Value(linesJson),
      engineVersion: engineVersion == null && nullToAbsent
          ? const i0.Value.absent()
          : i0.Value(engineVersion),
      dictVersion: dictVersion == null && nullToAbsent
          ? const i0.Value.absent()
          : i0.Value(dictVersion),
      settingsJson: settingsJson == null && nullToAbsent
          ? const i0.Value.absent()
          : i0.Value(settingsJson),
      complete: i0.Value(complete),
      updatedAt: i0.Value(updatedAt),
    );
  }

  factory LyricsReadingRow.fromJson(
    Map<String, dynamic> json, {
    i0.ValueSerializer? serializer,
  }) {
    serializer ??= i0.driftRuntimeOptions.defaultSerializer;
    return LyricsReadingRow(
      contentHash: serializer.fromJson<String>(json['contentHash']),
      source: serializer.fromJson<String>(json['source']),
      language: serializer.fromJson<String>(json['language']),
      linesJson: serializer.fromJson<String>(json['linesJson']),
      engineVersion: serializer.fromJson<String?>(json['engineVersion']),
      dictVersion: serializer.fromJson<String?>(json['dictVersion']),
      settingsJson: serializer.fromJson<String?>(json['settingsJson']),
      complete: serializer.fromJson<bool>(json['complete']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({i0.ValueSerializer? serializer}) {
    serializer ??= i0.driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'contentHash': serializer.toJson<String>(contentHash),
      'source': serializer.toJson<String>(source),
      'language': serializer.toJson<String>(language),
      'linesJson': serializer.toJson<String>(linesJson),
      'engineVersion': serializer.toJson<String?>(engineVersion),
      'dictVersion': serializer.toJson<String?>(dictVersion),
      'settingsJson': serializer.toJson<String?>(settingsJson),
      'complete': serializer.toJson<bool>(complete),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  i1.LyricsReadingRow copyWith({
    String? contentHash,
    String? source,
    String? language,
    String? linesJson,
    i0.Value<String?> engineVersion = const i0.Value.absent(),
    i0.Value<String?> dictVersion = const i0.Value.absent(),
    i0.Value<String?> settingsJson = const i0.Value.absent(),
    bool? complete,
    int? updatedAt,
  }) => i1.LyricsReadingRow(
    contentHash: contentHash ?? this.contentHash,
    source: source ?? this.source,
    language: language ?? this.language,
    linesJson: linesJson ?? this.linesJson,
    engineVersion: engineVersion.present
        ? engineVersion.value
        : this.engineVersion,
    dictVersion: dictVersion.present ? dictVersion.value : this.dictVersion,
    settingsJson: settingsJson.present ? settingsJson.value : this.settingsJson,
    complete: complete ?? this.complete,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  LyricsReadingRow copyWithCompanion(i1.LyricsReadingsCompanion data) {
    return LyricsReadingRow(
      contentHash: data.contentHash.present
          ? data.contentHash.value
          : this.contentHash,
      source: data.source.present ? data.source.value : this.source,
      language: data.language.present ? data.language.value : this.language,
      linesJson: data.linesJson.present ? data.linesJson.value : this.linesJson,
      engineVersion: data.engineVersion.present
          ? data.engineVersion.value
          : this.engineVersion,
      dictVersion: data.dictVersion.present
          ? data.dictVersion.value
          : this.dictVersion,
      settingsJson: data.settingsJson.present
          ? data.settingsJson.value
          : this.settingsJson,
      complete: data.complete.present ? data.complete.value : this.complete,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LyricsReadingRow(')
          ..write('contentHash: $contentHash, ')
          ..write('source: $source, ')
          ..write('language: $language, ')
          ..write('linesJson: $linesJson, ')
          ..write('engineVersion: $engineVersion, ')
          ..write('dictVersion: $dictVersion, ')
          ..write('settingsJson: $settingsJson, ')
          ..write('complete: $complete, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    contentHash,
    source,
    language,
    linesJson,
    engineVersion,
    dictVersion,
    settingsJson,
    complete,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is i1.LyricsReadingRow &&
          other.contentHash == this.contentHash &&
          other.source == this.source &&
          other.language == this.language &&
          other.linesJson == this.linesJson &&
          other.engineVersion == this.engineVersion &&
          other.dictVersion == this.dictVersion &&
          other.settingsJson == this.settingsJson &&
          other.complete == this.complete &&
          other.updatedAt == this.updatedAt);
}

class LyricsReadingsCompanion extends i0.UpdateCompanion<i1.LyricsReadingRow> {
  final i0.Value<String> contentHash;
  final i0.Value<String> source;
  final i0.Value<String> language;
  final i0.Value<String> linesJson;
  final i0.Value<String?> engineVersion;
  final i0.Value<String?> dictVersion;
  final i0.Value<String?> settingsJson;
  final i0.Value<bool> complete;
  final i0.Value<int> updatedAt;
  final i0.Value<int> rowid;
  const LyricsReadingsCompanion({
    this.contentHash = const i0.Value.absent(),
    this.source = const i0.Value.absent(),
    this.language = const i0.Value.absent(),
    this.linesJson = const i0.Value.absent(),
    this.engineVersion = const i0.Value.absent(),
    this.dictVersion = const i0.Value.absent(),
    this.settingsJson = const i0.Value.absent(),
    this.complete = const i0.Value.absent(),
    this.updatedAt = const i0.Value.absent(),
    this.rowid = const i0.Value.absent(),
  });
  LyricsReadingsCompanion.insert({
    required String contentHash,
    required String source,
    required String language,
    required String linesJson,
    this.engineVersion = const i0.Value.absent(),
    this.dictVersion = const i0.Value.absent(),
    this.settingsJson = const i0.Value.absent(),
    this.complete = const i0.Value.absent(),
    required int updatedAt,
    this.rowid = const i0.Value.absent(),
  }) : contentHash = i0.Value(contentHash),
       source = i0.Value(source),
       language = i0.Value(language),
       linesJson = i0.Value(linesJson),
       updatedAt = i0.Value(updatedAt);
  static i0.Insertable<i1.LyricsReadingRow> custom({
    i0.Expression<String>? contentHash,
    i0.Expression<String>? source,
    i0.Expression<String>? language,
    i0.Expression<String>? linesJson,
    i0.Expression<String>? engineVersion,
    i0.Expression<String>? dictVersion,
    i0.Expression<String>? settingsJson,
    i0.Expression<bool>? complete,
    i0.Expression<int>? updatedAt,
    i0.Expression<int>? rowid,
  }) {
    return i0.RawValuesInsertable({
      if (contentHash != null) 'content_hash': contentHash,
      if (source != null) 'source': source,
      if (language != null) 'language': language,
      if (linesJson != null) 'lines_json': linesJson,
      if (engineVersion != null) 'engine_version': engineVersion,
      if (dictVersion != null) 'dict_version': dictVersion,
      if (settingsJson != null) 'settings_json': settingsJson,
      if (complete != null) 'complete': complete,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  i1.LyricsReadingsCompanion copyWith({
    i0.Value<String>? contentHash,
    i0.Value<String>? source,
    i0.Value<String>? language,
    i0.Value<String>? linesJson,
    i0.Value<String?>? engineVersion,
    i0.Value<String?>? dictVersion,
    i0.Value<String?>? settingsJson,
    i0.Value<bool>? complete,
    i0.Value<int>? updatedAt,
    i0.Value<int>? rowid,
  }) {
    return i1.LyricsReadingsCompanion(
      contentHash: contentHash ?? this.contentHash,
      source: source ?? this.source,
      language: language ?? this.language,
      linesJson: linesJson ?? this.linesJson,
      engineVersion: engineVersion ?? this.engineVersion,
      dictVersion: dictVersion ?? this.dictVersion,
      settingsJson: settingsJson ?? this.settingsJson,
      complete: complete ?? this.complete,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, i0.Expression> toColumns(bool nullToAbsent) {
    final map = <String, i0.Expression>{};
    if (contentHash.present) {
      map['content_hash'] = i0.Variable<String>(contentHash.value);
    }
    if (source.present) {
      map['source'] = i0.Variable<String>(source.value);
    }
    if (language.present) {
      map['language'] = i0.Variable<String>(language.value);
    }
    if (linesJson.present) {
      map['lines_json'] = i0.Variable<String>(linesJson.value);
    }
    if (engineVersion.present) {
      map['engine_version'] = i0.Variable<String>(engineVersion.value);
    }
    if (dictVersion.present) {
      map['dict_version'] = i0.Variable<String>(dictVersion.value);
    }
    if (settingsJson.present) {
      map['settings_json'] = i0.Variable<String>(settingsJson.value);
    }
    if (complete.present) {
      map['complete'] = i0.Variable<bool>(complete.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = i0.Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = i0.Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LyricsReadingsCompanion(')
          ..write('contentHash: $contentHash, ')
          ..write('source: $source, ')
          ..write('language: $language, ')
          ..write('linesJson: $linesJson, ')
          ..write('engineVersion: $engineVersion, ')
          ..write('dictVersion: $dictVersion, ')
          ..write('settingsJson: $settingsJson, ')
          ..write('complete: $complete, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $TrackReadingPrefsTable extends i2.TrackReadingPrefs
    with i0.TableInfo<$TrackReadingPrefsTable, i1.TrackReadingPref> {
  @override
  final i0.GeneratedDatabase attachedDatabase;
  final String? _alias;
  $TrackReadingPrefsTable(this.attachedDatabase, [this._alias]);
  static const i0.VerificationMeta _trackIdMeta = const i0.VerificationMeta(
    'trackId',
  );
  @override
  late final i0.GeneratedColumn<int> trackId = i0.GeneratedColumn<int>(
    'track_id',
    aliasedName,
    false,
    type: i0.DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: i0.GeneratedColumn.constraintIsAlways(
      'REFERENCES tracks (id) ON DELETE RESTRICT',
    ),
  );
  static const i0.VerificationMeta _enabledMeta = const i0.VerificationMeta(
    'enabled',
  );
  @override
  late final i0.GeneratedColumn<bool> enabled = i0.GeneratedColumn<bool>(
    'enabled',
    aliasedName,
    true,
    type: i0.DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: i0.GeneratedColumn.constraintIsAlways(
      'CHECK ("enabled" IN (0, 1))',
    ),
  );
  static const i0.VerificationMeta _styleMeta = const i0.VerificationMeta(
    'style',
  );
  @override
  late final i0.GeneratedColumn<String> style = i0.GeneratedColumn<String>(
    'style',
    aliasedName,
    true,
    type: i0.DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const i0.VerificationMeta _sourceMeta = const i0.VerificationMeta(
    'source',
  );
  @override
  late final i0.GeneratedColumn<String> source = i0.GeneratedColumn<String>(
    'source',
    aliasedName,
    true,
    check: () => source.isIn(i2.ReadingSourceModeValues.values),
    type: i0.DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const i0.VerificationMeta _updatedAtMeta = const i0.VerificationMeta(
    'updatedAt',
  );
  @override
  late final i0.GeneratedColumn<int> updatedAt = i0.GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: i0.DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const i0.VerificationMeta _aiPluginMeta = const i0.VerificationMeta(
    'aiPlugin',
  );
  @override
  late final i0.GeneratedColumn<String> aiPlugin = i0.GeneratedColumn<String>(
    'ai_plugin',
    aliasedName,
    true,
    type: i0.DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const i0.VerificationMeta _aiPluginInstalledAtMeta =
      const i0.VerificationMeta('aiPluginInstalledAt');
  @override
  late final i0.GeneratedColumn<int> aiPluginInstalledAt =
      i0.GeneratedColumn<int>(
        'ai_plugin_installed_at',
        aliasedName,
        true,
        type: i0.DriftSqlType.int,
        requiredDuringInsert: false,
      );
  @override
  List<i0.GeneratedColumn> get $columns => [
    trackId,
    enabled,
    style,
    source,
    updatedAt,
    aiPlugin,
    aiPluginInstalledAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'track_reading_prefs';
  @override
  i0.VerificationContext validateIntegrity(
    i0.Insertable<i1.TrackReadingPref> instance, {
    bool isInserting = false,
  }) {
    final context = i0.VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('track_id')) {
      context.handle(
        _trackIdMeta,
        trackId.isAcceptableOrUnknown(data['track_id']!, _trackIdMeta),
      );
    }
    if (data.containsKey('enabled')) {
      context.handle(
        _enabledMeta,
        enabled.isAcceptableOrUnknown(data['enabled']!, _enabledMeta),
      );
    }
    if (data.containsKey('style')) {
      context.handle(
        _styleMeta,
        style.isAcceptableOrUnknown(data['style']!, _styleMeta),
      );
    }
    if (data.containsKey('source')) {
      context.handle(
        _sourceMeta,
        source.isAcceptableOrUnknown(data['source']!, _sourceMeta),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('ai_plugin')) {
      context.handle(
        _aiPluginMeta,
        aiPlugin.isAcceptableOrUnknown(data['ai_plugin']!, _aiPluginMeta),
      );
    }
    if (data.containsKey('ai_plugin_installed_at')) {
      context.handle(
        _aiPluginInstalledAtMeta,
        aiPluginInstalledAt.isAcceptableOrUnknown(
          data['ai_plugin_installed_at']!,
          _aiPluginInstalledAtMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<i0.GeneratedColumn> get $primaryKey => {trackId};
  @override
  i1.TrackReadingPref map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return i1.TrackReadingPref(
      trackId: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.int,
        data['${effectivePrefix}track_id'],
      )!,
      enabled: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.bool,
        data['${effectivePrefix}enabled'],
      ),
      style: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.string,
        data['${effectivePrefix}style'],
      ),
      source: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.string,
        data['${effectivePrefix}source'],
      ),
      updatedAt: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
      aiPlugin: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.string,
        data['${effectivePrefix}ai_plugin'],
      ),
      aiPluginInstalledAt: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.int,
        data['${effectivePrefix}ai_plugin_installed_at'],
      ),
    );
  }

  @override
  $TrackReadingPrefsTable createAlias(String alias) {
    return $TrackReadingPrefsTable(attachedDatabase, alias);
  }
}

class TrackReadingPref extends i0.DataClass
    implements i0.Insertable<i1.TrackReadingPref> {
  final int trackId;

  /// Per-track switch override; null = follow global setting.
  final bool? enabled;

  /// Per-track style name override; null = follow global setting. Validated in
  /// Dart so adding styles needs no table rebuild.
  final String? style;

  /// Per-track source mode override (`auto`, `onDeviceOnly`, `aiPlugin`);
  /// null = follow global setting.
  final String? source;
  final int updatedAt;

  /// The AI plugin chosen for this song: its `install_id` (no foreign key)
  /// and that install's `installed_at`, so another package that takes over
  /// the id is not the chosen one. Added by `ALTER TABLE`: keep them last.
  final String? aiPlugin;
  final int? aiPluginInstalledAt;
  const TrackReadingPref({
    required this.trackId,
    this.enabled,
    this.style,
    this.source,
    required this.updatedAt,
    this.aiPlugin,
    this.aiPluginInstalledAt,
  });
  @override
  Map<String, i0.Expression> toColumns(bool nullToAbsent) {
    final map = <String, i0.Expression>{};
    map['track_id'] = i0.Variable<int>(trackId);
    if (!nullToAbsent || enabled != null) {
      map['enabled'] = i0.Variable<bool>(enabled);
    }
    if (!nullToAbsent || style != null) {
      map['style'] = i0.Variable<String>(style);
    }
    if (!nullToAbsent || source != null) {
      map['source'] = i0.Variable<String>(source);
    }
    map['updated_at'] = i0.Variable<int>(updatedAt);
    if (!nullToAbsent || aiPlugin != null) {
      map['ai_plugin'] = i0.Variable<String>(aiPlugin);
    }
    if (!nullToAbsent || aiPluginInstalledAt != null) {
      map['ai_plugin_installed_at'] = i0.Variable<int>(aiPluginInstalledAt);
    }
    return map;
  }

  i1.TrackReadingPrefsCompanion toCompanion(bool nullToAbsent) {
    return i1.TrackReadingPrefsCompanion(
      trackId: i0.Value(trackId),
      enabled: enabled == null && nullToAbsent
          ? const i0.Value.absent()
          : i0.Value(enabled),
      style: style == null && nullToAbsent
          ? const i0.Value.absent()
          : i0.Value(style),
      source: source == null && nullToAbsent
          ? const i0.Value.absent()
          : i0.Value(source),
      updatedAt: i0.Value(updatedAt),
      aiPlugin: aiPlugin == null && nullToAbsent
          ? const i0.Value.absent()
          : i0.Value(aiPlugin),
      aiPluginInstalledAt: aiPluginInstalledAt == null && nullToAbsent
          ? const i0.Value.absent()
          : i0.Value(aiPluginInstalledAt),
    );
  }

  factory TrackReadingPref.fromJson(
    Map<String, dynamic> json, {
    i0.ValueSerializer? serializer,
  }) {
    serializer ??= i0.driftRuntimeOptions.defaultSerializer;
    return TrackReadingPref(
      trackId: serializer.fromJson<int>(json['trackId']),
      enabled: serializer.fromJson<bool?>(json['enabled']),
      style: serializer.fromJson<String?>(json['style']),
      source: serializer.fromJson<String?>(json['source']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
      aiPlugin: serializer.fromJson<String?>(json['aiPlugin']),
      aiPluginInstalledAt: serializer.fromJson<int?>(
        json['aiPluginInstalledAt'],
      ),
    );
  }
  @override
  Map<String, dynamic> toJson({i0.ValueSerializer? serializer}) {
    serializer ??= i0.driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'trackId': serializer.toJson<int>(trackId),
      'enabled': serializer.toJson<bool?>(enabled),
      'style': serializer.toJson<String?>(style),
      'source': serializer.toJson<String?>(source),
      'updatedAt': serializer.toJson<int>(updatedAt),
      'aiPlugin': serializer.toJson<String?>(aiPlugin),
      'aiPluginInstalledAt': serializer.toJson<int?>(aiPluginInstalledAt),
    };
  }

  i1.TrackReadingPref copyWith({
    int? trackId,
    i0.Value<bool?> enabled = const i0.Value.absent(),
    i0.Value<String?> style = const i0.Value.absent(),
    i0.Value<String?> source = const i0.Value.absent(),
    int? updatedAt,
    i0.Value<String?> aiPlugin = const i0.Value.absent(),
    i0.Value<int?> aiPluginInstalledAt = const i0.Value.absent(),
  }) => i1.TrackReadingPref(
    trackId: trackId ?? this.trackId,
    enabled: enabled.present ? enabled.value : this.enabled,
    style: style.present ? style.value : this.style,
    source: source.present ? source.value : this.source,
    updatedAt: updatedAt ?? this.updatedAt,
    aiPlugin: aiPlugin.present ? aiPlugin.value : this.aiPlugin,
    aiPluginInstalledAt: aiPluginInstalledAt.present
        ? aiPluginInstalledAt.value
        : this.aiPluginInstalledAt,
  );
  TrackReadingPref copyWithCompanion(i1.TrackReadingPrefsCompanion data) {
    return TrackReadingPref(
      trackId: data.trackId.present ? data.trackId.value : this.trackId,
      enabled: data.enabled.present ? data.enabled.value : this.enabled,
      style: data.style.present ? data.style.value : this.style,
      source: data.source.present ? data.source.value : this.source,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      aiPlugin: data.aiPlugin.present ? data.aiPlugin.value : this.aiPlugin,
      aiPluginInstalledAt: data.aiPluginInstalledAt.present
          ? data.aiPluginInstalledAt.value
          : this.aiPluginInstalledAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('TrackReadingPref(')
          ..write('trackId: $trackId, ')
          ..write('enabled: $enabled, ')
          ..write('style: $style, ')
          ..write('source: $source, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('aiPlugin: $aiPlugin, ')
          ..write('aiPluginInstalledAt: $aiPluginInstalledAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    trackId,
    enabled,
    style,
    source,
    updatedAt,
    aiPlugin,
    aiPluginInstalledAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is i1.TrackReadingPref &&
          other.trackId == this.trackId &&
          other.enabled == this.enabled &&
          other.style == this.style &&
          other.source == this.source &&
          other.updatedAt == this.updatedAt &&
          other.aiPlugin == this.aiPlugin &&
          other.aiPluginInstalledAt == this.aiPluginInstalledAt);
}

class TrackReadingPrefsCompanion
    extends i0.UpdateCompanion<i1.TrackReadingPref> {
  final i0.Value<int> trackId;
  final i0.Value<bool?> enabled;
  final i0.Value<String?> style;
  final i0.Value<String?> source;
  final i0.Value<int> updatedAt;
  final i0.Value<String?> aiPlugin;
  final i0.Value<int?> aiPluginInstalledAt;
  const TrackReadingPrefsCompanion({
    this.trackId = const i0.Value.absent(),
    this.enabled = const i0.Value.absent(),
    this.style = const i0.Value.absent(),
    this.source = const i0.Value.absent(),
    this.updatedAt = const i0.Value.absent(),
    this.aiPlugin = const i0.Value.absent(),
    this.aiPluginInstalledAt = const i0.Value.absent(),
  });
  TrackReadingPrefsCompanion.insert({
    this.trackId = const i0.Value.absent(),
    this.enabled = const i0.Value.absent(),
    this.style = const i0.Value.absent(),
    this.source = const i0.Value.absent(),
    required int updatedAt,
    this.aiPlugin = const i0.Value.absent(),
    this.aiPluginInstalledAt = const i0.Value.absent(),
  }) : updatedAt = i0.Value(updatedAt);
  static i0.Insertable<i1.TrackReadingPref> custom({
    i0.Expression<int>? trackId,
    i0.Expression<bool>? enabled,
    i0.Expression<String>? style,
    i0.Expression<String>? source,
    i0.Expression<int>? updatedAt,
    i0.Expression<String>? aiPlugin,
    i0.Expression<int>? aiPluginInstalledAt,
  }) {
    return i0.RawValuesInsertable({
      if (trackId != null) 'track_id': trackId,
      if (enabled != null) 'enabled': enabled,
      if (style != null) 'style': style,
      if (source != null) 'source': source,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (aiPlugin != null) 'ai_plugin': aiPlugin,
      if (aiPluginInstalledAt != null)
        'ai_plugin_installed_at': aiPluginInstalledAt,
    });
  }

  i1.TrackReadingPrefsCompanion copyWith({
    i0.Value<int>? trackId,
    i0.Value<bool?>? enabled,
    i0.Value<String?>? style,
    i0.Value<String?>? source,
    i0.Value<int>? updatedAt,
    i0.Value<String?>? aiPlugin,
    i0.Value<int?>? aiPluginInstalledAt,
  }) {
    return i1.TrackReadingPrefsCompanion(
      trackId: trackId ?? this.trackId,
      enabled: enabled ?? this.enabled,
      style: style ?? this.style,
      source: source ?? this.source,
      updatedAt: updatedAt ?? this.updatedAt,
      aiPlugin: aiPlugin ?? this.aiPlugin,
      aiPluginInstalledAt: aiPluginInstalledAt ?? this.aiPluginInstalledAt,
    );
  }

  @override
  Map<String, i0.Expression> toColumns(bool nullToAbsent) {
    final map = <String, i0.Expression>{};
    if (trackId.present) {
      map['track_id'] = i0.Variable<int>(trackId.value);
    }
    if (enabled.present) {
      map['enabled'] = i0.Variable<bool>(enabled.value);
    }
    if (style.present) {
      map['style'] = i0.Variable<String>(style.value);
    }
    if (source.present) {
      map['source'] = i0.Variable<String>(source.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = i0.Variable<int>(updatedAt.value);
    }
    if (aiPlugin.present) {
      map['ai_plugin'] = i0.Variable<String>(aiPlugin.value);
    }
    if (aiPluginInstalledAt.present) {
      map['ai_plugin_installed_at'] = i0.Variable<int>(
        aiPluginInstalledAt.value,
      );
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('TrackReadingPrefsCompanion(')
          ..write('trackId: $trackId, ')
          ..write('enabled: $enabled, ')
          ..write('style: $style, ')
          ..write('source: $source, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('aiPlugin: $aiPlugin, ')
          ..write('aiPluginInstalledAt: $aiPluginInstalledAt')
          ..write(')'))
        .toString();
  }
}
