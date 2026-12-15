// dart format width=80
// ignore_for_file: type=lint
import 'package:drift/drift.dart' as i0;
import 'package:kanaru/src/database/tables/remote_library_folder_tables.drift.dart'
    as i1;
import 'package:kanaru/src/database/tables/remote_library_folder_tables.dart'
    as i2;
import 'package:kanaru/src/database/tables/library_source_tables.drift.dart'
    as i3;
import 'package:drift/internal/modular.dart' as i4;

typedef $$RemoteLibraryFoldersTableCreateCompanionBuilder =
    i1.RemoteLibraryFoldersCompanion Function({
      i0.Value<int> id,
      required String uid,
      required int sourceId,
      required String folderKey,
      required String displayPath,
      required int addedAt,
      required int updatedAt,
      i0.Value<int?> deletedAt,
    });
typedef $$RemoteLibraryFoldersTableUpdateCompanionBuilder =
    i1.RemoteLibraryFoldersCompanion Function({
      i0.Value<int> id,
      i0.Value<String> uid,
      i0.Value<int> sourceId,
      i0.Value<String> folderKey,
      i0.Value<String> displayPath,
      i0.Value<int> addedAt,
      i0.Value<int> updatedAt,
      i0.Value<int?> deletedAt,
    });

final class $$RemoteLibraryFoldersTableReferences
    extends
        i0.BaseReferences<
          i0.GeneratedDatabase,
          i1.$RemoteLibraryFoldersTable,
          i1.RemoteLibraryFolder
        > {
  $$RemoteLibraryFoldersTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static i3.$SourcesTable _sourceIdTable(i0.GeneratedDatabase db) =>
      i4.ReadDatabaseContainer(db)
          .resultSet<i3.$SourcesTable>('sources')
          .createAlias('remote_library_folders__source_id__sources__id');

  i3.$$SourcesTableProcessedTableManager get sourceId {
    final $_column = $_itemColumn<int>('source_id')!;

    final manager = i3
        .$$SourcesTableTableManager(
          $_db,
          i4.ReadDatabaseContainer($_db).resultSet<i3.$SourcesTable>('sources'),
        )
        .filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_sourceIdTable($_db));
    if (item == null) return manager;
    return i0.ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$RemoteLibraryFoldersTableFilterComposer
    extends i0.Composer<i0.GeneratedDatabase, i1.$RemoteLibraryFoldersTable> {
  $$RemoteLibraryFoldersTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  i0.ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<String> get uid => $composableBuilder(
    column: $table.uid,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<String> get folderKey => $composableBuilder(
    column: $table.folderKey,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<String> get displayPath => $composableBuilder(
    column: $table.displayPath,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<int> get addedAt => $composableBuilder(
    column: $table.addedAt,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => i0.ColumnFilters(column),
  );

  i3.$$SourcesTableFilterComposer get sourceId {
    final i3.$$SourcesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.sourceId,
      referencedTable: i4.ReadDatabaseContainer($db)
          .resultSet<i3.$SourcesTable>('sources'),
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => i3.$$SourcesTableFilterComposer(
            $db: $db,
            $table: i4.ReadDatabaseContainer($db)
                .resultSet<i3.$SourcesTable>('sources'),
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$RemoteLibraryFoldersTableOrderingComposer
    extends i0.Composer<i0.GeneratedDatabase, i1.$RemoteLibraryFoldersTable> {
  $$RemoteLibraryFoldersTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  i0.ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<String> get uid => $composableBuilder(
    column: $table.uid,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<String> get folderKey => $composableBuilder(
    column: $table.folderKey,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<String> get displayPath => $composableBuilder(
    column: $table.displayPath,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<int> get addedAt => $composableBuilder(
    column: $table.addedAt,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<int> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i3.$$SourcesTableOrderingComposer get sourceId {
    final i3.$$SourcesTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.sourceId,
      referencedTable: i4.ReadDatabaseContainer($db)
          .resultSet<i3.$SourcesTable>('sources'),
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => i3.$$SourcesTableOrderingComposer(
            $db: $db,
            $table: i4.ReadDatabaseContainer($db)
                .resultSet<i3.$SourcesTable>('sources'),
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$RemoteLibraryFoldersTableAnnotationComposer
    extends i0.Composer<i0.GeneratedDatabase, i1.$RemoteLibraryFoldersTable> {
  $$RemoteLibraryFoldersTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  i0.GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  i0.GeneratedColumn<String> get uid =>
      $composableBuilder(column: $table.uid, builder: (column) => column);

  i0.GeneratedColumn<String> get folderKey =>
      $composableBuilder(column: $table.folderKey, builder: (column) => column);

  i0.GeneratedColumn<String> get displayPath => $composableBuilder(
    column: $table.displayPath,
    builder: (column) => column,
  );

  i0.GeneratedColumn<int> get addedAt =>
      $composableBuilder(column: $table.addedAt, builder: (column) => column);

  i0.GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  i0.GeneratedColumn<int> get deletedAt =>
      $composableBuilder(column: $table.deletedAt, builder: (column) => column);

  i3.$$SourcesTableAnnotationComposer get sourceId {
    final i3.$$SourcesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.sourceId,
      referencedTable: i4.ReadDatabaseContainer($db)
          .resultSet<i3.$SourcesTable>('sources'),
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => i3.$$SourcesTableAnnotationComposer(
            $db: $db,
            $table: i4.ReadDatabaseContainer($db)
                .resultSet<i3.$SourcesTable>('sources'),
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$RemoteLibraryFoldersTableTableManager
    extends
        i0.RootTableManager<
          i0.GeneratedDatabase,
          i1.$RemoteLibraryFoldersTable,
          i1.RemoteLibraryFolder,
          i1.$$RemoteLibraryFoldersTableFilterComposer,
          i1.$$RemoteLibraryFoldersTableOrderingComposer,
          i1.$$RemoteLibraryFoldersTableAnnotationComposer,
          $$RemoteLibraryFoldersTableCreateCompanionBuilder,
          $$RemoteLibraryFoldersTableUpdateCompanionBuilder,
          (i1.RemoteLibraryFolder, i1.$$RemoteLibraryFoldersTableReferences),
          i1.RemoteLibraryFolder,
          i0.PrefetchHooks Function({bool sourceId})
        > {
  $$RemoteLibraryFoldersTableTableManager(
    i0.GeneratedDatabase db,
    i1.$RemoteLibraryFoldersTable table,
  ) : super(
        i0.TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              i1.$$RemoteLibraryFoldersTableFilterComposer(
                $db: db,
                $table: table,
              ),
          createOrderingComposer: () =>
              i1.$$RemoteLibraryFoldersTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              i1.$$RemoteLibraryFoldersTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                i0.Value<int> id = const i0.Value.absent(),
                i0.Value<String> uid = const i0.Value.absent(),
                i0.Value<int> sourceId = const i0.Value.absent(),
                i0.Value<String> folderKey = const i0.Value.absent(),
                i0.Value<String> displayPath = const i0.Value.absent(),
                i0.Value<int> addedAt = const i0.Value.absent(),
                i0.Value<int> updatedAt = const i0.Value.absent(),
                i0.Value<int?> deletedAt = const i0.Value.absent(),
              }) => i1.RemoteLibraryFoldersCompanion(
                id: id,
                uid: uid,
                sourceId: sourceId,
                folderKey: folderKey,
                displayPath: displayPath,
                addedAt: addedAt,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
              ),
          createCompanionCallback:
              ({
                i0.Value<int> id = const i0.Value.absent(),
                required String uid,
                required int sourceId,
                required String folderKey,
                required String displayPath,
                required int addedAt,
                required int updatedAt,
                i0.Value<int?> deletedAt = const i0.Value.absent(),
              }) => i1.RemoteLibraryFoldersCompanion.insert(
                id: id,
                uid: uid,
                sourceId: sourceId,
                folderKey: folderKey,
                displayPath: displayPath,
                addedAt: addedAt,
                updatedAt: updatedAt,
                deletedAt: deletedAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<
                    i1.$RemoteLibraryFoldersTable,
                    i1.RemoteLibraryFolder
                  >(table),
                  i1.$$RemoteLibraryFoldersTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({sourceId = false}) {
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
                    if (sourceId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.sourceId,
                        referencedTable: i1
                            .$$RemoteLibraryFoldersTableReferences
                            ._sourceIdTable(db),
                        referencedColumn: i1
                            .$$RemoteLibraryFoldersTableReferences
                            ._sourceIdTable(db)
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

typedef $$RemoteLibraryFoldersTableProcessedTableManager =
    i0.ProcessedTableManager<
      i0.GeneratedDatabase,
      i1.$RemoteLibraryFoldersTable,
      i1.RemoteLibraryFolder,
      i1.$$RemoteLibraryFoldersTableFilterComposer,
      i1.$$RemoteLibraryFoldersTableOrderingComposer,
      i1.$$RemoteLibraryFoldersTableAnnotationComposer,
      $$RemoteLibraryFoldersTableCreateCompanionBuilder,
      $$RemoteLibraryFoldersTableUpdateCompanionBuilder,
      (i1.RemoteLibraryFolder, i1.$$RemoteLibraryFoldersTableReferences),
      i1.RemoteLibraryFolder,
      i0.PrefetchHooks Function({bool sourceId})
    >;
i0.Index get remoteFolderKey => i0.Index(
  'remote_folder_key',
  'CREATE INDEX remote_folder_key ON remote_library_folders (source_id, folder_key)',
);

class $RemoteLibraryFoldersTable extends i2.RemoteLibraryFolders
    with i0.TableInfo<$RemoteLibraryFoldersTable, i1.RemoteLibraryFolder> {
  @override
  final i0.GeneratedDatabase attachedDatabase;
  final String? _alias;
  $RemoteLibraryFoldersTable(this.attachedDatabase, [this._alias]);
  static const i0.VerificationMeta _idMeta = const i0.VerificationMeta('id');
  @override
  late final i0.GeneratedColumn<int> id = i0.GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: i0.DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: i0.GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const i0.VerificationMeta _uidMeta = const i0.VerificationMeta('uid');
  @override
  late final i0.GeneratedColumn<String> uid = i0.GeneratedColumn<String>(
    'uid',
    aliasedName,
    false,
    type: i0.DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: i0.GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const i0.VerificationMeta _sourceIdMeta = const i0.VerificationMeta(
    'sourceId',
  );
  @override
  late final i0.GeneratedColumn<int> sourceId = i0.GeneratedColumn<int>(
    'source_id',
    aliasedName,
    false,
    type: i0.DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: i0.GeneratedColumn.constraintIsAlways(
      'REFERENCES sources (id) ON DELETE CASCADE',
    ),
  );
  static const i0.VerificationMeta _folderKeyMeta = const i0.VerificationMeta(
    'folderKey',
  );
  @override
  late final i0.GeneratedColumn<String> folderKey = i0.GeneratedColumn<String>(
    'folder_key',
    aliasedName,
    false,
    type: i0.DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const i0.VerificationMeta _displayPathMeta = const i0.VerificationMeta(
    'displayPath',
  );
  @override
  late final i0.GeneratedColumn<String> displayPath =
      i0.GeneratedColumn<String>(
        'display_path',
        aliasedName,
        false,
        type: i0.DriftSqlType.string,
        requiredDuringInsert: true,
      );
  static const i0.VerificationMeta _addedAtMeta = const i0.VerificationMeta(
    'addedAt',
  );
  @override
  late final i0.GeneratedColumn<int> addedAt = i0.GeneratedColumn<int>(
    'added_at',
    aliasedName,
    false,
    type: i0.DriftSqlType.int,
    requiredDuringInsert: true,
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
  static const i0.VerificationMeta _deletedAtMeta = const i0.VerificationMeta(
    'deletedAt',
  );
  @override
  late final i0.GeneratedColumn<int> deletedAt = i0.GeneratedColumn<int>(
    'deleted_at',
    aliasedName,
    true,
    type: i0.DriftSqlType.int,
    requiredDuringInsert: false,
  );
  @override
  List<i0.GeneratedColumn> get $columns => [
    id,
    uid,
    sourceId,
    folderKey,
    displayPath,
    addedAt,
    updatedAt,
    deletedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'remote_library_folders';
  @override
  i0.VerificationContext validateIntegrity(
    i0.Insertable<i1.RemoteLibraryFolder> instance, {
    bool isInserting = false,
  }) {
    final context = i0.VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('uid')) {
      context.handle(
        _uidMeta,
        uid.isAcceptableOrUnknown(data['uid']!, _uidMeta),
      );
    } else if (isInserting) {
      context.missing(_uidMeta);
    }
    if (data.containsKey('source_id')) {
      context.handle(
        _sourceIdMeta,
        sourceId.isAcceptableOrUnknown(data['source_id']!, _sourceIdMeta),
      );
    } else if (isInserting) {
      context.missing(_sourceIdMeta);
    }
    if (data.containsKey('folder_key')) {
      context.handle(
        _folderKeyMeta,
        folderKey.isAcceptableOrUnknown(data['folder_key']!, _folderKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_folderKeyMeta);
    }
    if (data.containsKey('display_path')) {
      context.handle(
        _displayPathMeta,
        displayPath.isAcceptableOrUnknown(
          data['display_path']!,
          _displayPathMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_displayPathMeta);
    }
    if (data.containsKey('added_at')) {
      context.handle(
        _addedAtMeta,
        addedAt.isAcceptableOrUnknown(data['added_at']!, _addedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_addedAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('deleted_at')) {
      context.handle(
        _deletedAtMeta,
        deletedAt.isAcceptableOrUnknown(data['deleted_at']!, _deletedAtMeta),
      );
    }
    return context;
  }

  @override
  Set<i0.GeneratedColumn> get $primaryKey => {id};
  @override
  i1.RemoteLibraryFolder map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return i1.RemoteLibraryFolder(
      id: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      uid: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.string,
        data['${effectivePrefix}uid'],
      )!,
      sourceId: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.int,
        data['${effectivePrefix}source_id'],
      )!,
      folderKey: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.string,
        data['${effectivePrefix}folder_key'],
      )!,
      displayPath: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.string,
        data['${effectivePrefix}display_path'],
      )!,
      addedAt: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.int,
        data['${effectivePrefix}added_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
      deletedAt: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.int,
        data['${effectivePrefix}deleted_at'],
      ),
    );
  }

  @override
  $RemoteLibraryFoldersTable createAlias(String alias) {
    return $RemoteLibraryFoldersTable(attachedDatabase, alias);
  }
}

class RemoteLibraryFolder extends i0.DataClass
    implements i0.Insertable<i1.RemoteLibraryFolder> {
  final int id;
  final String uid;
  final int sourceId;
  final String folderKey;
  final String displayPath;
  final int addedAt;
  final int updatedAt;
  final int? deletedAt;
  const RemoteLibraryFolder({
    required this.id,
    required this.uid,
    required this.sourceId,
    required this.folderKey,
    required this.displayPath,
    required this.addedAt,
    required this.updatedAt,
    this.deletedAt,
  });
  @override
  Map<String, i0.Expression> toColumns(bool nullToAbsent) {
    final map = <String, i0.Expression>{};
    map['id'] = i0.Variable<int>(id);
    map['uid'] = i0.Variable<String>(uid);
    map['source_id'] = i0.Variable<int>(sourceId);
    map['folder_key'] = i0.Variable<String>(folderKey);
    map['display_path'] = i0.Variable<String>(displayPath);
    map['added_at'] = i0.Variable<int>(addedAt);
    map['updated_at'] = i0.Variable<int>(updatedAt);
    if (!nullToAbsent || deletedAt != null) {
      map['deleted_at'] = i0.Variable<int>(deletedAt);
    }
    return map;
  }

  i1.RemoteLibraryFoldersCompanion toCompanion(bool nullToAbsent) {
    return i1.RemoteLibraryFoldersCompanion(
      id: i0.Value(id),
      uid: i0.Value(uid),
      sourceId: i0.Value(sourceId),
      folderKey: i0.Value(folderKey),
      displayPath: i0.Value(displayPath),
      addedAt: i0.Value(addedAt),
      updatedAt: i0.Value(updatedAt),
      deletedAt: deletedAt == null && nullToAbsent
          ? const i0.Value.absent()
          : i0.Value(deletedAt),
    );
  }

  factory RemoteLibraryFolder.fromJson(
    Map<String, dynamic> json, {
    i0.ValueSerializer? serializer,
  }) {
    serializer ??= i0.driftRuntimeOptions.defaultSerializer;
    return RemoteLibraryFolder(
      id: serializer.fromJson<int>(json['id']),
      uid: serializer.fromJson<String>(json['uid']),
      sourceId: serializer.fromJson<int>(json['sourceId']),
      folderKey: serializer.fromJson<String>(json['folderKey']),
      displayPath: serializer.fromJson<String>(json['displayPath']),
      addedAt: serializer.fromJson<int>(json['addedAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
      deletedAt: serializer.fromJson<int?>(json['deletedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({i0.ValueSerializer? serializer}) {
    serializer ??= i0.driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'uid': serializer.toJson<String>(uid),
      'sourceId': serializer.toJson<int>(sourceId),
      'folderKey': serializer.toJson<String>(folderKey),
      'displayPath': serializer.toJson<String>(displayPath),
      'addedAt': serializer.toJson<int>(addedAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
      'deletedAt': serializer.toJson<int?>(deletedAt),
    };
  }

  i1.RemoteLibraryFolder copyWith({
    int? id,
    String? uid,
    int? sourceId,
    String? folderKey,
    String? displayPath,
    int? addedAt,
    int? updatedAt,
    i0.Value<int?> deletedAt = const i0.Value.absent(),
  }) => i1.RemoteLibraryFolder(
    id: id ?? this.id,
    uid: uid ?? this.uid,
    sourceId: sourceId ?? this.sourceId,
    folderKey: folderKey ?? this.folderKey,
    displayPath: displayPath ?? this.displayPath,
    addedAt: addedAt ?? this.addedAt,
    updatedAt: updatedAt ?? this.updatedAt,
    deletedAt: deletedAt.present ? deletedAt.value : this.deletedAt,
  );
  RemoteLibraryFolder copyWithCompanion(i1.RemoteLibraryFoldersCompanion data) {
    return RemoteLibraryFolder(
      id: data.id.present ? data.id.value : this.id,
      uid: data.uid.present ? data.uid.value : this.uid,
      sourceId: data.sourceId.present ? data.sourceId.value : this.sourceId,
      folderKey: data.folderKey.present ? data.folderKey.value : this.folderKey,
      displayPath: data.displayPath.present
          ? data.displayPath.value
          : this.displayPath,
      addedAt: data.addedAt.present ? data.addedAt.value : this.addedAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      deletedAt: data.deletedAt.present ? data.deletedAt.value : this.deletedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('RemoteLibraryFolder(')
          ..write('id: $id, ')
          ..write('uid: $uid, ')
          ..write('sourceId: $sourceId, ')
          ..write('folderKey: $folderKey, ')
          ..write('displayPath: $displayPath, ')
          ..write('addedAt: $addedAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    uid,
    sourceId,
    folderKey,
    displayPath,
    addedAt,
    updatedAt,
    deletedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is i1.RemoteLibraryFolder &&
          other.id == this.id &&
          other.uid == this.uid &&
          other.sourceId == this.sourceId &&
          other.folderKey == this.folderKey &&
          other.displayPath == this.displayPath &&
          other.addedAt == this.addedAt &&
          other.updatedAt == this.updatedAt &&
          other.deletedAt == this.deletedAt);
}

class RemoteLibraryFoldersCompanion
    extends i0.UpdateCompanion<i1.RemoteLibraryFolder> {
  final i0.Value<int> id;
  final i0.Value<String> uid;
  final i0.Value<int> sourceId;
  final i0.Value<String> folderKey;
  final i0.Value<String> displayPath;
  final i0.Value<int> addedAt;
  final i0.Value<int> updatedAt;
  final i0.Value<int?> deletedAt;
  const RemoteLibraryFoldersCompanion({
    this.id = const i0.Value.absent(),
    this.uid = const i0.Value.absent(),
    this.sourceId = const i0.Value.absent(),
    this.folderKey = const i0.Value.absent(),
    this.displayPath = const i0.Value.absent(),
    this.addedAt = const i0.Value.absent(),
    this.updatedAt = const i0.Value.absent(),
    this.deletedAt = const i0.Value.absent(),
  });
  RemoteLibraryFoldersCompanion.insert({
    this.id = const i0.Value.absent(),
    required String uid,
    required int sourceId,
    required String folderKey,
    required String displayPath,
    required int addedAt,
    required int updatedAt,
    this.deletedAt = const i0.Value.absent(),
  }) : uid = i0.Value(uid),
       sourceId = i0.Value(sourceId),
       folderKey = i0.Value(folderKey),
       displayPath = i0.Value(displayPath),
       addedAt = i0.Value(addedAt),
       updatedAt = i0.Value(updatedAt);
  static i0.Insertable<i1.RemoteLibraryFolder> custom({
    i0.Expression<int>? id,
    i0.Expression<String>? uid,
    i0.Expression<int>? sourceId,
    i0.Expression<String>? folderKey,
    i0.Expression<String>? displayPath,
    i0.Expression<int>? addedAt,
    i0.Expression<int>? updatedAt,
    i0.Expression<int>? deletedAt,
  }) {
    return i0.RawValuesInsertable({
      if (id != null) 'id': id,
      if (uid != null) 'uid': uid,
      if (sourceId != null) 'source_id': sourceId,
      if (folderKey != null) 'folder_key': folderKey,
      if (displayPath != null) 'display_path': displayPath,
      if (addedAt != null) 'added_at': addedAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (deletedAt != null) 'deleted_at': deletedAt,
    });
  }

  i1.RemoteLibraryFoldersCompanion copyWith({
    i0.Value<int>? id,
    i0.Value<String>? uid,
    i0.Value<int>? sourceId,
    i0.Value<String>? folderKey,
    i0.Value<String>? displayPath,
    i0.Value<int>? addedAt,
    i0.Value<int>? updatedAt,
    i0.Value<int?>? deletedAt,
  }) {
    return i1.RemoteLibraryFoldersCompanion(
      id: id ?? this.id,
      uid: uid ?? this.uid,
      sourceId: sourceId ?? this.sourceId,
      folderKey: folderKey ?? this.folderKey,
      displayPath: displayPath ?? this.displayPath,
      addedAt: addedAt ?? this.addedAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: deletedAt ?? this.deletedAt,
    );
  }

  @override
  Map<String, i0.Expression> toColumns(bool nullToAbsent) {
    final map = <String, i0.Expression>{};
    if (id.present) {
      map['id'] = i0.Variable<int>(id.value);
    }
    if (uid.present) {
      map['uid'] = i0.Variable<String>(uid.value);
    }
    if (sourceId.present) {
      map['source_id'] = i0.Variable<int>(sourceId.value);
    }
    if (folderKey.present) {
      map['folder_key'] = i0.Variable<String>(folderKey.value);
    }
    if (displayPath.present) {
      map['display_path'] = i0.Variable<String>(displayPath.value);
    }
    if (addedAt.present) {
      map['added_at'] = i0.Variable<int>(addedAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = i0.Variable<int>(updatedAt.value);
    }
    if (deletedAt.present) {
      map['deleted_at'] = i0.Variable<int>(deletedAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('RemoteLibraryFoldersCompanion(')
          ..write('id: $id, ')
          ..write('uid: $uid, ')
          ..write('sourceId: $sourceId, ')
          ..write('folderKey: $folderKey, ')
          ..write('displayPath: $displayPath, ')
          ..write('addedAt: $addedAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('deletedAt: $deletedAt')
          ..write(')'))
        .toString();
  }
}
