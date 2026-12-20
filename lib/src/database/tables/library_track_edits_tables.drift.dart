// dart format width=80
// ignore_for_file: type=lint
import 'package:drift/drift.dart' as i0;
import 'package:hilody/src/database/tables/library_track_edits_tables.drift.dart'
    as i1;
import 'package:hilody/src/database/tables/library_track_edits_tables.dart'
    as i2;

typedef $$TrackEditsTableCreateCompanionBuilder =
    i1.TrackEditsCompanion Function({
      required String trackUid,
      required String edits,
      i0.Value<String?> source,
      required String sourceKind,
      required int version,
      required int updatedAt,
      i0.Value<int> rowid,
    });
typedef $$TrackEditsTableUpdateCompanionBuilder =
    i1.TrackEditsCompanion Function({
      i0.Value<String> trackUid,
      i0.Value<String> edits,
      i0.Value<String?> source,
      i0.Value<String> sourceKind,
      i0.Value<int> version,
      i0.Value<int> updatedAt,
      i0.Value<int> rowid,
    });

class $$TrackEditsTableFilterComposer
    extends i0.Composer<i0.GeneratedDatabase, i1.$TrackEditsTable> {
  $$TrackEditsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  i0.ColumnFilters<String> get trackUid => $composableBuilder(
    column: $table.trackUid,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<String> get edits => $composableBuilder(
    column: $table.edits,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<String> get source => $composableBuilder(
    column: $table.source,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<String> get sourceKind => $composableBuilder(
    column: $table.sourceKind,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => i0.ColumnFilters(column),
  );
}

class $$TrackEditsTableOrderingComposer
    extends i0.Composer<i0.GeneratedDatabase, i1.$TrackEditsTable> {
  $$TrackEditsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  i0.ColumnOrderings<String> get trackUid => $composableBuilder(
    column: $table.trackUid,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<String> get edits => $composableBuilder(
    column: $table.edits,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<String> get source => $composableBuilder(
    column: $table.source,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<String> get sourceKind => $composableBuilder(
    column: $table.sourceKind,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => i0.ColumnOrderings(column),
  );
}

class $$TrackEditsTableAnnotationComposer
    extends i0.Composer<i0.GeneratedDatabase, i1.$TrackEditsTable> {
  $$TrackEditsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  i0.GeneratedColumn<String> get trackUid =>
      $composableBuilder(column: $table.trackUid, builder: (column) => column);

  i0.GeneratedColumn<String> get edits =>
      $composableBuilder(column: $table.edits, builder: (column) => column);

  i0.GeneratedColumn<String> get source =>
      $composableBuilder(column: $table.source, builder: (column) => column);

  i0.GeneratedColumn<String> get sourceKind => $composableBuilder(
    column: $table.sourceKind,
    builder: (column) => column,
  );

  i0.GeneratedColumn<int> get version =>
      $composableBuilder(column: $table.version, builder: (column) => column);

  i0.GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$TrackEditsTableTableManager
    extends
        i0.RootTableManager<
          i0.GeneratedDatabase,
          i1.$TrackEditsTable,
          i1.TrackEditRow,
          i1.$$TrackEditsTableFilterComposer,
          i1.$$TrackEditsTableOrderingComposer,
          i1.$$TrackEditsTableAnnotationComposer,
          $$TrackEditsTableCreateCompanionBuilder,
          $$TrackEditsTableUpdateCompanionBuilder,
          (
            i1.TrackEditRow,
            i0.BaseReferences<
              i0.GeneratedDatabase,
              i1.$TrackEditsTable,
              i1.TrackEditRow
            >,
          ),
          i1.TrackEditRow,
          i0.PrefetchHooks Function()
        > {
  $$TrackEditsTableTableManager(
    i0.GeneratedDatabase db,
    i1.$TrackEditsTable table,
  ) : super(
        i0.TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              i1.$$TrackEditsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              i1.$$TrackEditsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              i1.$$TrackEditsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                i0.Value<String> trackUid = const i0.Value.absent(),
                i0.Value<String> edits = const i0.Value.absent(),
                i0.Value<String?> source = const i0.Value.absent(),
                i0.Value<String> sourceKind = const i0.Value.absent(),
                i0.Value<int> version = const i0.Value.absent(),
                i0.Value<int> updatedAt = const i0.Value.absent(),
                i0.Value<int> rowid = const i0.Value.absent(),
              }) => i1.TrackEditsCompanion(
                trackUid: trackUid,
                edits: edits,
                source: source,
                sourceKind: sourceKind,
                version: version,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String trackUid,
                required String edits,
                i0.Value<String?> source = const i0.Value.absent(),
                required String sourceKind,
                required int version,
                required int updatedAt,
                i0.Value<int> rowid = const i0.Value.absent(),
              }) => i1.TrackEditsCompanion.insert(
                trackUid: trackUid,
                edits: edits,
                source: source,
                sourceKind: sourceKind,
                version: version,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<i1.$TrackEditsTable, i1.TrackEditRow>(table),
                  i0.BaseReferences<
                    i0.GeneratedDatabase,
                    i1.$TrackEditsTable,
                    i1.TrackEditRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$TrackEditsTableProcessedTableManager =
    i0.ProcessedTableManager<
      i0.GeneratedDatabase,
      i1.$TrackEditsTable,
      i1.TrackEditRow,
      i1.$$TrackEditsTableFilterComposer,
      i1.$$TrackEditsTableOrderingComposer,
      i1.$$TrackEditsTableAnnotationComposer,
      $$TrackEditsTableCreateCompanionBuilder,
      $$TrackEditsTableUpdateCompanionBuilder,
      (
        i1.TrackEditRow,
        i0.BaseReferences<
          i0.GeneratedDatabase,
          i1.$TrackEditsTable,
          i1.TrackEditRow
        >,
      ),
      i1.TrackEditRow,
      i0.PrefetchHooks Function()
    >;

class $TrackEditsTable extends i2.TrackEdits
    with i0.TableInfo<$TrackEditsTable, i1.TrackEditRow> {
  @override
  final i0.GeneratedDatabase attachedDatabase;
  final String? _alias;
  $TrackEditsTable(this.attachedDatabase, [this._alias]);
  static const i0.VerificationMeta _trackUidMeta = const i0.VerificationMeta(
    'trackUid',
  );
  @override
  late final i0.GeneratedColumn<String> trackUid = i0.GeneratedColumn<String>(
    'track_uid',
    aliasedName,
    false,
    type: i0.DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const i0.VerificationMeta _editsMeta = const i0.VerificationMeta(
    'edits',
  );
  @override
  late final i0.GeneratedColumn<String> edits = i0.GeneratedColumn<String>(
    'edits',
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
    true,
    type: i0.DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const i0.VerificationMeta _sourceKindMeta = const i0.VerificationMeta(
    'sourceKind',
  );
  @override
  late final i0.GeneratedColumn<String> sourceKind = i0.GeneratedColumn<String>(
    'source_kind',
    aliasedName,
    false,
    type: i0.DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const i0.VerificationMeta _versionMeta = const i0.VerificationMeta(
    'version',
  );
  @override
  late final i0.GeneratedColumn<int> version = i0.GeneratedColumn<int>(
    'version',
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
  @override
  List<i0.GeneratedColumn> get $columns => [
    trackUid,
    edits,
    source,
    sourceKind,
    version,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'track_edits';
  @override
  i0.VerificationContext validateIntegrity(
    i0.Insertable<i1.TrackEditRow> instance, {
    bool isInserting = false,
  }) {
    final context = i0.VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('track_uid')) {
      context.handle(
        _trackUidMeta,
        trackUid.isAcceptableOrUnknown(data['track_uid']!, _trackUidMeta),
      );
    } else if (isInserting) {
      context.missing(_trackUidMeta);
    }
    if (data.containsKey('edits')) {
      context.handle(
        _editsMeta,
        edits.isAcceptableOrUnknown(data['edits']!, _editsMeta),
      );
    } else if (isInserting) {
      context.missing(_editsMeta);
    }
    if (data.containsKey('source')) {
      context.handle(
        _sourceMeta,
        source.isAcceptableOrUnknown(data['source']!, _sourceMeta),
      );
    }
    if (data.containsKey('source_kind')) {
      context.handle(
        _sourceKindMeta,
        sourceKind.isAcceptableOrUnknown(data['source_kind']!, _sourceKindMeta),
      );
    } else if (isInserting) {
      context.missing(_sourceKindMeta);
    }
    if (data.containsKey('version')) {
      context.handle(
        _versionMeta,
        version.isAcceptableOrUnknown(data['version']!, _versionMeta),
      );
    } else if (isInserting) {
      context.missing(_versionMeta);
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
  Set<i0.GeneratedColumn> get $primaryKey => {trackUid};
  @override
  i1.TrackEditRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return i1.TrackEditRow(
      trackUid: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.string,
        data['${effectivePrefix}track_uid'],
      )!,
      edits: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.string,
        data['${effectivePrefix}edits'],
      )!,
      source: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.string,
        data['${effectivePrefix}source'],
      ),
      sourceKind: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.string,
        data['${effectivePrefix}source_kind'],
      )!,
      version: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.int,
        data['${effectivePrefix}version'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $TrackEditsTable createAlias(String alias) {
    return $TrackEditsTable(attachedDatabase, alias);
  }
}

class TrackEditRow extends i0.DataClass
    implements i0.Insertable<i1.TrackEditRow> {
  /// Stable `tracks.uid` of the edited track (no foreign key).
  final String trackUid;

  /// JSON object `{v, <field>: <value | null>}` holding only overridden fields.
  final String edits;

  /// JSON snapshot of the last authoritative tag read; NULL until one arrives.
  final String? source;

  /// Origin category (`file`, `subsonic`, or `plugin`).
  final String sourceKind;

  /// Codec version of [edits] and [source].
  final int version;

  /// Epoch milliseconds of the last edit or source refresh.
  final int updatedAt;
  const TrackEditRow({
    required this.trackUid,
    required this.edits,
    this.source,
    required this.sourceKind,
    required this.version,
    required this.updatedAt,
  });
  @override
  Map<String, i0.Expression> toColumns(bool nullToAbsent) {
    final map = <String, i0.Expression>{};
    map['track_uid'] = i0.Variable<String>(trackUid);
    map['edits'] = i0.Variable<String>(edits);
    if (!nullToAbsent || source != null) {
      map['source'] = i0.Variable<String>(source);
    }
    map['source_kind'] = i0.Variable<String>(sourceKind);
    map['version'] = i0.Variable<int>(version);
    map['updated_at'] = i0.Variable<int>(updatedAt);
    return map;
  }

  i1.TrackEditsCompanion toCompanion(bool nullToAbsent) {
    return i1.TrackEditsCompanion(
      trackUid: i0.Value(trackUid),
      edits: i0.Value(edits),
      source: source == null && nullToAbsent
          ? const i0.Value.absent()
          : i0.Value(source),
      sourceKind: i0.Value(sourceKind),
      version: i0.Value(version),
      updatedAt: i0.Value(updatedAt),
    );
  }

  factory TrackEditRow.fromJson(
    Map<String, dynamic> json, {
    i0.ValueSerializer? serializer,
  }) {
    serializer ??= i0.driftRuntimeOptions.defaultSerializer;
    return TrackEditRow(
      trackUid: serializer.fromJson<String>(json['trackUid']),
      edits: serializer.fromJson<String>(json['edits']),
      source: serializer.fromJson<String?>(json['source']),
      sourceKind: serializer.fromJson<String>(json['sourceKind']),
      version: serializer.fromJson<int>(json['version']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({i0.ValueSerializer? serializer}) {
    serializer ??= i0.driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'trackUid': serializer.toJson<String>(trackUid),
      'edits': serializer.toJson<String>(edits),
      'source': serializer.toJson<String?>(source),
      'sourceKind': serializer.toJson<String>(sourceKind),
      'version': serializer.toJson<int>(version),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  i1.TrackEditRow copyWith({
    String? trackUid,
    String? edits,
    i0.Value<String?> source = const i0.Value.absent(),
    String? sourceKind,
    int? version,
    int? updatedAt,
  }) => i1.TrackEditRow(
    trackUid: trackUid ?? this.trackUid,
    edits: edits ?? this.edits,
    source: source.present ? source.value : this.source,
    sourceKind: sourceKind ?? this.sourceKind,
    version: version ?? this.version,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  TrackEditRow copyWithCompanion(i1.TrackEditsCompanion data) {
    return TrackEditRow(
      trackUid: data.trackUid.present ? data.trackUid.value : this.trackUid,
      edits: data.edits.present ? data.edits.value : this.edits,
      source: data.source.present ? data.source.value : this.source,
      sourceKind: data.sourceKind.present
          ? data.sourceKind.value
          : this.sourceKind,
      version: data.version.present ? data.version.value : this.version,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('TrackEditRow(')
          ..write('trackUid: $trackUid, ')
          ..write('edits: $edits, ')
          ..write('source: $source, ')
          ..write('sourceKind: $sourceKind, ')
          ..write('version: $version, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(trackUid, edits, source, sourceKind, version, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is i1.TrackEditRow &&
          other.trackUid == this.trackUid &&
          other.edits == this.edits &&
          other.source == this.source &&
          other.sourceKind == this.sourceKind &&
          other.version == this.version &&
          other.updatedAt == this.updatedAt);
}

class TrackEditsCompanion extends i0.UpdateCompanion<i1.TrackEditRow> {
  final i0.Value<String> trackUid;
  final i0.Value<String> edits;
  final i0.Value<String?> source;
  final i0.Value<String> sourceKind;
  final i0.Value<int> version;
  final i0.Value<int> updatedAt;
  final i0.Value<int> rowid;
  const TrackEditsCompanion({
    this.trackUid = const i0.Value.absent(),
    this.edits = const i0.Value.absent(),
    this.source = const i0.Value.absent(),
    this.sourceKind = const i0.Value.absent(),
    this.version = const i0.Value.absent(),
    this.updatedAt = const i0.Value.absent(),
    this.rowid = const i0.Value.absent(),
  });
  TrackEditsCompanion.insert({
    required String trackUid,
    required String edits,
    this.source = const i0.Value.absent(),
    required String sourceKind,
    required int version,
    required int updatedAt,
    this.rowid = const i0.Value.absent(),
  }) : trackUid = i0.Value(trackUid),
       edits = i0.Value(edits),
       sourceKind = i0.Value(sourceKind),
       version = i0.Value(version),
       updatedAt = i0.Value(updatedAt);
  static i0.Insertable<i1.TrackEditRow> custom({
    i0.Expression<String>? trackUid,
    i0.Expression<String>? edits,
    i0.Expression<String>? source,
    i0.Expression<String>? sourceKind,
    i0.Expression<int>? version,
    i0.Expression<int>? updatedAt,
    i0.Expression<int>? rowid,
  }) {
    return i0.RawValuesInsertable({
      if (trackUid != null) 'track_uid': trackUid,
      if (edits != null) 'edits': edits,
      if (source != null) 'source': source,
      if (sourceKind != null) 'source_kind': sourceKind,
      if (version != null) 'version': version,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  i1.TrackEditsCompanion copyWith({
    i0.Value<String>? trackUid,
    i0.Value<String>? edits,
    i0.Value<String?>? source,
    i0.Value<String>? sourceKind,
    i0.Value<int>? version,
    i0.Value<int>? updatedAt,
    i0.Value<int>? rowid,
  }) {
    return i1.TrackEditsCompanion(
      trackUid: trackUid ?? this.trackUid,
      edits: edits ?? this.edits,
      source: source ?? this.source,
      sourceKind: sourceKind ?? this.sourceKind,
      version: version ?? this.version,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, i0.Expression> toColumns(bool nullToAbsent) {
    final map = <String, i0.Expression>{};
    if (trackUid.present) {
      map['track_uid'] = i0.Variable<String>(trackUid.value);
    }
    if (edits.present) {
      map['edits'] = i0.Variable<String>(edits.value);
    }
    if (source.present) {
      map['source'] = i0.Variable<String>(source.value);
    }
    if (sourceKind.present) {
      map['source_kind'] = i0.Variable<String>(sourceKind.value);
    }
    if (version.present) {
      map['version'] = i0.Variable<int>(version.value);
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
    return (StringBuffer('TrackEditsCompanion(')
          ..write('trackUid: $trackUid, ')
          ..write('edits: $edits, ')
          ..write('source: $source, ')
          ..write('sourceKind: $sourceKind, ')
          ..write('version: $version, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}
