// dart format width=80
// ignore_for_file: type=lint
import 'package:drift/drift.dart' as i0;
import 'package:kanaru/src/database/tables/remote_scan_node_tables.drift.dart'
    as i1;
import 'package:kanaru/src/database/tables/remote_scan_node_tables.dart' as i2;
import 'package:kanaru/src/database/tables/library_source_tables.drift.dart'
    as i3;
import 'package:drift/internal/modular.dart' as i4;

typedef $$RemoteScanNodesTableCreateCompanionBuilder =
    i1.RemoteScanNodesCompanion Function({
      required int sourceId,
      required String nodeKey,
      i0.Value<String?> revision,
      i0.Value<int?> mtimeMs,
      i0.Value<int?> listedGen,
      i0.Value<int> rowid,
    });
typedef $$RemoteScanNodesTableUpdateCompanionBuilder =
    i1.RemoteScanNodesCompanion Function({
      i0.Value<int> sourceId,
      i0.Value<String> nodeKey,
      i0.Value<String?> revision,
      i0.Value<int?> mtimeMs,
      i0.Value<int?> listedGen,
      i0.Value<int> rowid,
    });

final class $$RemoteScanNodesTableReferences
    extends
        i0.BaseReferences<
          i0.GeneratedDatabase,
          i1.$RemoteScanNodesTable,
          i1.RemoteScanNode
        > {
  $$RemoteScanNodesTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static i3.$SourcesTable _sourceIdTable(i0.GeneratedDatabase db) =>
      i4.ReadDatabaseContainer(db)
          .resultSet<i3.$SourcesTable>('sources')
          .createAlias('remote_scan_nodes__source_id__sources__id');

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

class $$RemoteScanNodesTableFilterComposer
    extends i0.Composer<i0.GeneratedDatabase, i1.$RemoteScanNodesTable> {
  $$RemoteScanNodesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  i0.ColumnFilters<String> get nodeKey => $composableBuilder(
    column: $table.nodeKey,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<String> get revision => $composableBuilder(
    column: $table.revision,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<int> get mtimeMs => $composableBuilder(
    column: $table.mtimeMs,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<int> get listedGen => $composableBuilder(
    column: $table.listedGen,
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

class $$RemoteScanNodesTableOrderingComposer
    extends i0.Composer<i0.GeneratedDatabase, i1.$RemoteScanNodesTable> {
  $$RemoteScanNodesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  i0.ColumnOrderings<String> get nodeKey => $composableBuilder(
    column: $table.nodeKey,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<String> get revision => $composableBuilder(
    column: $table.revision,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<int> get mtimeMs => $composableBuilder(
    column: $table.mtimeMs,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<int> get listedGen => $composableBuilder(
    column: $table.listedGen,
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

class $$RemoteScanNodesTableAnnotationComposer
    extends i0.Composer<i0.GeneratedDatabase, i1.$RemoteScanNodesTable> {
  $$RemoteScanNodesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  i0.GeneratedColumn<String> get nodeKey =>
      $composableBuilder(column: $table.nodeKey, builder: (column) => column);

  i0.GeneratedColumn<String> get revision =>
      $composableBuilder(column: $table.revision, builder: (column) => column);

  i0.GeneratedColumn<int> get mtimeMs =>
      $composableBuilder(column: $table.mtimeMs, builder: (column) => column);

  i0.GeneratedColumn<int> get listedGen =>
      $composableBuilder(column: $table.listedGen, builder: (column) => column);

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

class $$RemoteScanNodesTableTableManager
    extends
        i0.RootTableManager<
          i0.GeneratedDatabase,
          i1.$RemoteScanNodesTable,
          i1.RemoteScanNode,
          i1.$$RemoteScanNodesTableFilterComposer,
          i1.$$RemoteScanNodesTableOrderingComposer,
          i1.$$RemoteScanNodesTableAnnotationComposer,
          $$RemoteScanNodesTableCreateCompanionBuilder,
          $$RemoteScanNodesTableUpdateCompanionBuilder,
          (i1.RemoteScanNode, i1.$$RemoteScanNodesTableReferences),
          i1.RemoteScanNode,
          i0.PrefetchHooks Function({bool sourceId})
        > {
  $$RemoteScanNodesTableTableManager(
    i0.GeneratedDatabase db,
    i1.$RemoteScanNodesTable table,
  ) : super(
        i0.TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              i1.$$RemoteScanNodesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              i1.$$RemoteScanNodesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () => i1
              .$$RemoteScanNodesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                i0.Value<int> sourceId = const i0.Value.absent(),
                i0.Value<String> nodeKey = const i0.Value.absent(),
                i0.Value<String?> revision = const i0.Value.absent(),
                i0.Value<int?> mtimeMs = const i0.Value.absent(),
                i0.Value<int?> listedGen = const i0.Value.absent(),
                i0.Value<int> rowid = const i0.Value.absent(),
              }) => i1.RemoteScanNodesCompanion(
                sourceId: sourceId,
                nodeKey: nodeKey,
                revision: revision,
                mtimeMs: mtimeMs,
                listedGen: listedGen,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required int sourceId,
                required String nodeKey,
                i0.Value<String?> revision = const i0.Value.absent(),
                i0.Value<int?> mtimeMs = const i0.Value.absent(),
                i0.Value<int?> listedGen = const i0.Value.absent(),
                i0.Value<int> rowid = const i0.Value.absent(),
              }) => i1.RemoteScanNodesCompanion.insert(
                sourceId: sourceId,
                nodeKey: nodeKey,
                revision: revision,
                mtimeMs: mtimeMs,
                listedGen: listedGen,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<i1.$RemoteScanNodesTable, i1.RemoteScanNode>(
                    table,
                  ),
                  i1.$$RemoteScanNodesTableReferences(db, table, e),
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
                        referencedTable: i1.$$RemoteScanNodesTableReferences
                            ._sourceIdTable(db),
                        referencedColumn: i1.$$RemoteScanNodesTableReferences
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

typedef $$RemoteScanNodesTableProcessedTableManager =
    i0.ProcessedTableManager<
      i0.GeneratedDatabase,
      i1.$RemoteScanNodesTable,
      i1.RemoteScanNode,
      i1.$$RemoteScanNodesTableFilterComposer,
      i1.$$RemoteScanNodesTableOrderingComposer,
      i1.$$RemoteScanNodesTableAnnotationComposer,
      $$RemoteScanNodesTableCreateCompanionBuilder,
      $$RemoteScanNodesTableUpdateCompanionBuilder,
      (i1.RemoteScanNode, i1.$$RemoteScanNodesTableReferences),
      i1.RemoteScanNode,
      i0.PrefetchHooks Function({bool sourceId})
    >;

class $RemoteScanNodesTable extends i2.RemoteScanNodes
    with i0.TableInfo<$RemoteScanNodesTable, i1.RemoteScanNode> {
  @override
  final i0.GeneratedDatabase attachedDatabase;
  final String? _alias;
  $RemoteScanNodesTable(this.attachedDatabase, [this._alias]);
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
  static const i0.VerificationMeta _nodeKeyMeta = const i0.VerificationMeta(
    'nodeKey',
  );
  @override
  late final i0.GeneratedColumn<String> nodeKey = i0.GeneratedColumn<String>(
    'node_key',
    aliasedName,
    false,
    type: i0.DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const i0.VerificationMeta _revisionMeta = const i0.VerificationMeta(
    'revision',
  );
  @override
  late final i0.GeneratedColumn<String> revision = i0.GeneratedColumn<String>(
    'revision',
    aliasedName,
    true,
    type: i0.DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const i0.VerificationMeta _mtimeMsMeta = const i0.VerificationMeta(
    'mtimeMs',
  );
  @override
  late final i0.GeneratedColumn<int> mtimeMs = i0.GeneratedColumn<int>(
    'mtime_ms',
    aliasedName,
    true,
    type: i0.DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const i0.VerificationMeta _listedGenMeta = const i0.VerificationMeta(
    'listedGen',
  );
  @override
  late final i0.GeneratedColumn<int> listedGen = i0.GeneratedColumn<int>(
    'listed_gen',
    aliasedName,
    true,
    type: i0.DriftSqlType.int,
    requiredDuringInsert: false,
  );
  @override
  List<i0.GeneratedColumn> get $columns => [
    sourceId,
    nodeKey,
    revision,
    mtimeMs,
    listedGen,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'remote_scan_nodes';
  @override
  i0.VerificationContext validateIntegrity(
    i0.Insertable<i1.RemoteScanNode> instance, {
    bool isInserting = false,
  }) {
    final context = i0.VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('source_id')) {
      context.handle(
        _sourceIdMeta,
        sourceId.isAcceptableOrUnknown(data['source_id']!, _sourceIdMeta),
      );
    } else if (isInserting) {
      context.missing(_sourceIdMeta);
    }
    if (data.containsKey('node_key')) {
      context.handle(
        _nodeKeyMeta,
        nodeKey.isAcceptableOrUnknown(data['node_key']!, _nodeKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_nodeKeyMeta);
    }
    if (data.containsKey('revision')) {
      context.handle(
        _revisionMeta,
        revision.isAcceptableOrUnknown(data['revision']!, _revisionMeta),
      );
    }
    if (data.containsKey('mtime_ms')) {
      context.handle(
        _mtimeMsMeta,
        mtimeMs.isAcceptableOrUnknown(data['mtime_ms']!, _mtimeMsMeta),
      );
    }
    if (data.containsKey('listed_gen')) {
      context.handle(
        _listedGenMeta,
        listedGen.isAcceptableOrUnknown(data['listed_gen']!, _listedGenMeta),
      );
    }
    return context;
  }

  @override
  Set<i0.GeneratedColumn> get $primaryKey => {sourceId, nodeKey};
  @override
  i1.RemoteScanNode map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return i1.RemoteScanNode(
      sourceId: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.int,
        data['${effectivePrefix}source_id'],
      )!,
      nodeKey: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.string,
        data['${effectivePrefix}node_key'],
      )!,
      revision: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.string,
        data['${effectivePrefix}revision'],
      ),
      mtimeMs: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.int,
        data['${effectivePrefix}mtime_ms'],
      ),
      listedGen: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.int,
        data['${effectivePrefix}listed_gen'],
      ),
    );
  }

  @override
  $RemoteScanNodesTable createAlias(String alias) {
    return $RemoteScanNodesTable(attachedDatabase, alias);
  }
}

class RemoteScanNode extends i0.DataClass
    implements i0.Insertable<i1.RemoteScanNode> {
  final int sourceId;
  final String nodeKey;
  final String? revision;
  final int? mtimeMs;
  final int? listedGen;
  const RemoteScanNode({
    required this.sourceId,
    required this.nodeKey,
    this.revision,
    this.mtimeMs,
    this.listedGen,
  });
  @override
  Map<String, i0.Expression> toColumns(bool nullToAbsent) {
    final map = <String, i0.Expression>{};
    map['source_id'] = i0.Variable<int>(sourceId);
    map['node_key'] = i0.Variable<String>(nodeKey);
    if (!nullToAbsent || revision != null) {
      map['revision'] = i0.Variable<String>(revision);
    }
    if (!nullToAbsent || mtimeMs != null) {
      map['mtime_ms'] = i0.Variable<int>(mtimeMs);
    }
    if (!nullToAbsent || listedGen != null) {
      map['listed_gen'] = i0.Variable<int>(listedGen);
    }
    return map;
  }

  i1.RemoteScanNodesCompanion toCompanion(bool nullToAbsent) {
    return i1.RemoteScanNodesCompanion(
      sourceId: i0.Value(sourceId),
      nodeKey: i0.Value(nodeKey),
      revision: revision == null && nullToAbsent
          ? const i0.Value.absent()
          : i0.Value(revision),
      mtimeMs: mtimeMs == null && nullToAbsent
          ? const i0.Value.absent()
          : i0.Value(mtimeMs),
      listedGen: listedGen == null && nullToAbsent
          ? const i0.Value.absent()
          : i0.Value(listedGen),
    );
  }

  factory RemoteScanNode.fromJson(
    Map<String, dynamic> json, {
    i0.ValueSerializer? serializer,
  }) {
    serializer ??= i0.driftRuntimeOptions.defaultSerializer;
    return RemoteScanNode(
      sourceId: serializer.fromJson<int>(json['sourceId']),
      nodeKey: serializer.fromJson<String>(json['nodeKey']),
      revision: serializer.fromJson<String?>(json['revision']),
      mtimeMs: serializer.fromJson<int?>(json['mtimeMs']),
      listedGen: serializer.fromJson<int?>(json['listedGen']),
    );
  }
  @override
  Map<String, dynamic> toJson({i0.ValueSerializer? serializer}) {
    serializer ??= i0.driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'sourceId': serializer.toJson<int>(sourceId),
      'nodeKey': serializer.toJson<String>(nodeKey),
      'revision': serializer.toJson<String?>(revision),
      'mtimeMs': serializer.toJson<int?>(mtimeMs),
      'listedGen': serializer.toJson<int?>(listedGen),
    };
  }

  i1.RemoteScanNode copyWith({
    int? sourceId,
    String? nodeKey,
    i0.Value<String?> revision = const i0.Value.absent(),
    i0.Value<int?> mtimeMs = const i0.Value.absent(),
    i0.Value<int?> listedGen = const i0.Value.absent(),
  }) => i1.RemoteScanNode(
    sourceId: sourceId ?? this.sourceId,
    nodeKey: nodeKey ?? this.nodeKey,
    revision: revision.present ? revision.value : this.revision,
    mtimeMs: mtimeMs.present ? mtimeMs.value : this.mtimeMs,
    listedGen: listedGen.present ? listedGen.value : this.listedGen,
  );
  RemoteScanNode copyWithCompanion(i1.RemoteScanNodesCompanion data) {
    return RemoteScanNode(
      sourceId: data.sourceId.present ? data.sourceId.value : this.sourceId,
      nodeKey: data.nodeKey.present ? data.nodeKey.value : this.nodeKey,
      revision: data.revision.present ? data.revision.value : this.revision,
      mtimeMs: data.mtimeMs.present ? data.mtimeMs.value : this.mtimeMs,
      listedGen: data.listedGen.present ? data.listedGen.value : this.listedGen,
    );
  }

  @override
  String toString() {
    return (StringBuffer('RemoteScanNode(')
          ..write('sourceId: $sourceId, ')
          ..write('nodeKey: $nodeKey, ')
          ..write('revision: $revision, ')
          ..write('mtimeMs: $mtimeMs, ')
          ..write('listedGen: $listedGen')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(sourceId, nodeKey, revision, mtimeMs, listedGen);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is i1.RemoteScanNode &&
          other.sourceId == this.sourceId &&
          other.nodeKey == this.nodeKey &&
          other.revision == this.revision &&
          other.mtimeMs == this.mtimeMs &&
          other.listedGen == this.listedGen);
}

class RemoteScanNodesCompanion extends i0.UpdateCompanion<i1.RemoteScanNode> {
  final i0.Value<int> sourceId;
  final i0.Value<String> nodeKey;
  final i0.Value<String?> revision;
  final i0.Value<int?> mtimeMs;
  final i0.Value<int?> listedGen;
  final i0.Value<int> rowid;
  const RemoteScanNodesCompanion({
    this.sourceId = const i0.Value.absent(),
    this.nodeKey = const i0.Value.absent(),
    this.revision = const i0.Value.absent(),
    this.mtimeMs = const i0.Value.absent(),
    this.listedGen = const i0.Value.absent(),
    this.rowid = const i0.Value.absent(),
  });
  RemoteScanNodesCompanion.insert({
    required int sourceId,
    required String nodeKey,
    this.revision = const i0.Value.absent(),
    this.mtimeMs = const i0.Value.absent(),
    this.listedGen = const i0.Value.absent(),
    this.rowid = const i0.Value.absent(),
  }) : sourceId = i0.Value(sourceId),
       nodeKey = i0.Value(nodeKey);
  static i0.Insertable<i1.RemoteScanNode> custom({
    i0.Expression<int>? sourceId,
    i0.Expression<String>? nodeKey,
    i0.Expression<String>? revision,
    i0.Expression<int>? mtimeMs,
    i0.Expression<int>? listedGen,
    i0.Expression<int>? rowid,
  }) {
    return i0.RawValuesInsertable({
      if (sourceId != null) 'source_id': sourceId,
      if (nodeKey != null) 'node_key': nodeKey,
      if (revision != null) 'revision': revision,
      if (mtimeMs != null) 'mtime_ms': mtimeMs,
      if (listedGen != null) 'listed_gen': listedGen,
      if (rowid != null) 'rowid': rowid,
    });
  }

  i1.RemoteScanNodesCompanion copyWith({
    i0.Value<int>? sourceId,
    i0.Value<String>? nodeKey,
    i0.Value<String?>? revision,
    i0.Value<int?>? mtimeMs,
    i0.Value<int?>? listedGen,
    i0.Value<int>? rowid,
  }) {
    return i1.RemoteScanNodesCompanion(
      sourceId: sourceId ?? this.sourceId,
      nodeKey: nodeKey ?? this.nodeKey,
      revision: revision ?? this.revision,
      mtimeMs: mtimeMs ?? this.mtimeMs,
      listedGen: listedGen ?? this.listedGen,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, i0.Expression> toColumns(bool nullToAbsent) {
    final map = <String, i0.Expression>{};
    if (sourceId.present) {
      map['source_id'] = i0.Variable<int>(sourceId.value);
    }
    if (nodeKey.present) {
      map['node_key'] = i0.Variable<String>(nodeKey.value);
    }
    if (revision.present) {
      map['revision'] = i0.Variable<String>(revision.value);
    }
    if (mtimeMs.present) {
      map['mtime_ms'] = i0.Variable<int>(mtimeMs.value);
    }
    if (listedGen.present) {
      map['listed_gen'] = i0.Variable<int>(listedGen.value);
    }
    if (rowid.present) {
      map['rowid'] = i0.Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('RemoteScanNodesCompanion(')
          ..write('sourceId: $sourceId, ')
          ..write('nodeKey: $nodeKey, ')
          ..write('revision: $revision, ')
          ..write('mtimeMs: $mtimeMs, ')
          ..write('listedGen: $listedGen, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}
