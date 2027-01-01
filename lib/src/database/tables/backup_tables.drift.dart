// dart format width=80
// ignore_for_file: type=lint
import 'package:drift/drift.dart' as i0;
import 'package:hilody/src/database/tables/backup_tables.drift.dart' as i1;
import 'package:hilody/src/database/tables/backup_tables.dart' as i2;

typedef $$RestorePendingTableCreateCompanionBuilder =
    i1.RestorePendingCompanion Function({
      i0.Value<int> id,
      required String part,
      required String rowKey,
      i0.Value<String?> trackRef,
      i0.Value<String?> sourceRef,
      required String payload,
    });
typedef $$RestorePendingTableUpdateCompanionBuilder =
    i1.RestorePendingCompanion Function({
      i0.Value<int> id,
      i0.Value<String> part,
      i0.Value<String> rowKey,
      i0.Value<String?> trackRef,
      i0.Value<String?> sourceRef,
      i0.Value<String> payload,
    });

class $$RestorePendingTableFilterComposer
    extends i0.Composer<i0.GeneratedDatabase, i1.$RestorePendingTable> {
  $$RestorePendingTableFilterComposer({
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

  i0.ColumnFilters<String> get part => $composableBuilder(
    column: $table.part,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<String> get rowKey => $composableBuilder(
    column: $table.rowKey,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<String> get trackRef => $composableBuilder(
    column: $table.trackRef,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<String> get sourceRef => $composableBuilder(
    column: $table.sourceRef,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => i0.ColumnFilters(column),
  );
}

class $$RestorePendingTableOrderingComposer
    extends i0.Composer<i0.GeneratedDatabase, i1.$RestorePendingTable> {
  $$RestorePendingTableOrderingComposer({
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

  i0.ColumnOrderings<String> get part => $composableBuilder(
    column: $table.part,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<String> get rowKey => $composableBuilder(
    column: $table.rowKey,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<String> get trackRef => $composableBuilder(
    column: $table.trackRef,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<String> get sourceRef => $composableBuilder(
    column: $table.sourceRef,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => i0.ColumnOrderings(column),
  );
}

class $$RestorePendingTableAnnotationComposer
    extends i0.Composer<i0.GeneratedDatabase, i1.$RestorePendingTable> {
  $$RestorePendingTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  i0.GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  i0.GeneratedColumn<String> get part =>
      $composableBuilder(column: $table.part, builder: (column) => column);

  i0.GeneratedColumn<String> get rowKey =>
      $composableBuilder(column: $table.rowKey, builder: (column) => column);

  i0.GeneratedColumn<String> get trackRef =>
      $composableBuilder(column: $table.trackRef, builder: (column) => column);

  i0.GeneratedColumn<String> get sourceRef =>
      $composableBuilder(column: $table.sourceRef, builder: (column) => column);

  i0.GeneratedColumn<String> get payload =>
      $composableBuilder(column: $table.payload, builder: (column) => column);
}

class $$RestorePendingTableTableManager
    extends
        i0.RootTableManager<
          i0.GeneratedDatabase,
          i1.$RestorePendingTable,
          i1.RestorePendingRow,
          i1.$$RestorePendingTableFilterComposer,
          i1.$$RestorePendingTableOrderingComposer,
          i1.$$RestorePendingTableAnnotationComposer,
          $$RestorePendingTableCreateCompanionBuilder,
          $$RestorePendingTableUpdateCompanionBuilder,
          (
            i1.RestorePendingRow,
            i0.BaseReferences<
              i0.GeneratedDatabase,
              i1.$RestorePendingTable,
              i1.RestorePendingRow
            >,
          ),
          i1.RestorePendingRow,
          i0.PrefetchHooks Function()
        > {
  $$RestorePendingTableTableManager(
    i0.GeneratedDatabase db,
    i1.$RestorePendingTable table,
  ) : super(
        i0.TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              i1.$$RestorePendingTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              i1.$$RestorePendingTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () => i1
              .$$RestorePendingTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                i0.Value<int> id = const i0.Value.absent(),
                i0.Value<String> part = const i0.Value.absent(),
                i0.Value<String> rowKey = const i0.Value.absent(),
                i0.Value<String?> trackRef = const i0.Value.absent(),
                i0.Value<String?> sourceRef = const i0.Value.absent(),
                i0.Value<String> payload = const i0.Value.absent(),
              }) => i1.RestorePendingCompanion(
                id: id,
                part: part,
                rowKey: rowKey,
                trackRef: trackRef,
                sourceRef: sourceRef,
                payload: payload,
              ),
          createCompanionCallback:
              ({
                i0.Value<int> id = const i0.Value.absent(),
                required String part,
                required String rowKey,
                i0.Value<String?> trackRef = const i0.Value.absent(),
                i0.Value<String?> sourceRef = const i0.Value.absent(),
                required String payload,
              }) => i1.RestorePendingCompanion.insert(
                id: id,
                part: part,
                rowKey: rowKey,
                trackRef: trackRef,
                sourceRef: sourceRef,
                payload: payload,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<i1.$RestorePendingTable, i1.RestorePendingRow>(
                    table,
                  ),
                  i0.BaseReferences<
                    i0.GeneratedDatabase,
                    i1.$RestorePendingTable,
                    i1.RestorePendingRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$RestorePendingTableProcessedTableManager =
    i0.ProcessedTableManager<
      i0.GeneratedDatabase,
      i1.$RestorePendingTable,
      i1.RestorePendingRow,
      i1.$$RestorePendingTableFilterComposer,
      i1.$$RestorePendingTableOrderingComposer,
      i1.$$RestorePendingTableAnnotationComposer,
      $$RestorePendingTableCreateCompanionBuilder,
      $$RestorePendingTableUpdateCompanionBuilder,
      (
        i1.RestorePendingRow,
        i0.BaseReferences<
          i0.GeneratedDatabase,
          i1.$RestorePendingTable,
          i1.RestorePendingRow
        >,
      ),
      i1.RestorePendingRow,
      i0.PrefetchHooks Function()
    >;
i0.Index get restorePendingKey => i0.Index(
  'restore_pending_key',
  'CREATE UNIQUE INDEX restore_pending_key ON restore_pending (part, row_key)',
);

class $RestorePendingTable extends i2.RestorePending
    with i0.TableInfo<$RestorePendingTable, i1.RestorePendingRow> {
  @override
  final i0.GeneratedDatabase attachedDatabase;
  final String? _alias;
  $RestorePendingTable(this.attachedDatabase, [this._alias]);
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
  static const i0.VerificationMeta _partMeta = const i0.VerificationMeta(
    'part',
  );
  @override
  late final i0.GeneratedColumn<String> part = i0.GeneratedColumn<String>(
    'part',
    aliasedName,
    false,
    type: i0.DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const i0.VerificationMeta _rowKeyMeta = const i0.VerificationMeta(
    'rowKey',
  );
  @override
  late final i0.GeneratedColumn<String> rowKey = i0.GeneratedColumn<String>(
    'row_key',
    aliasedName,
    false,
    type: i0.DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const i0.VerificationMeta _trackRefMeta = const i0.VerificationMeta(
    'trackRef',
  );
  @override
  late final i0.GeneratedColumn<String> trackRef = i0.GeneratedColumn<String>(
    'track_ref',
    aliasedName,
    true,
    type: i0.DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const i0.VerificationMeta _sourceRefMeta = const i0.VerificationMeta(
    'sourceRef',
  );
  @override
  late final i0.GeneratedColumn<String> sourceRef = i0.GeneratedColumn<String>(
    'source_ref',
    aliasedName,
    true,
    type: i0.DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const i0.VerificationMeta _payloadMeta = const i0.VerificationMeta(
    'payload',
  );
  @override
  late final i0.GeneratedColumn<String> payload = i0.GeneratedColumn<String>(
    'payload',
    aliasedName,
    false,
    type: i0.DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<i0.GeneratedColumn> get $columns => [
    id,
    part,
    rowKey,
    trackRef,
    sourceRef,
    payload,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'restore_pending';
  @override
  i0.VerificationContext validateIntegrity(
    i0.Insertable<i1.RestorePendingRow> instance, {
    bool isInserting = false,
  }) {
    final context = i0.VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('part')) {
      context.handle(
        _partMeta,
        part.isAcceptableOrUnknown(data['part']!, _partMeta),
      );
    } else if (isInserting) {
      context.missing(_partMeta);
    }
    if (data.containsKey('row_key')) {
      context.handle(
        _rowKeyMeta,
        rowKey.isAcceptableOrUnknown(data['row_key']!, _rowKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_rowKeyMeta);
    }
    if (data.containsKey('track_ref')) {
      context.handle(
        _trackRefMeta,
        trackRef.isAcceptableOrUnknown(data['track_ref']!, _trackRefMeta),
      );
    }
    if (data.containsKey('source_ref')) {
      context.handle(
        _sourceRefMeta,
        sourceRef.isAcceptableOrUnknown(data['source_ref']!, _sourceRefMeta),
      );
    }
    if (data.containsKey('payload')) {
      context.handle(
        _payloadMeta,
        payload.isAcceptableOrUnknown(data['payload']!, _payloadMeta),
      );
    } else if (isInserting) {
      context.missing(_payloadMeta);
    }
    return context;
  }

  @override
  Set<i0.GeneratedColumn> get $primaryKey => {id};
  @override
  i1.RestorePendingRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return i1.RestorePendingRow(
      id: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      part: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.string,
        data['${effectivePrefix}part'],
      )!,
      rowKey: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.string,
        data['${effectivePrefix}row_key'],
      )!,
      trackRef: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.string,
        data['${effectivePrefix}track_ref'],
      ),
      sourceRef: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.string,
        data['${effectivePrefix}source_ref'],
      ),
      payload: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.string,
        data['${effectivePrefix}payload'],
      )!,
    );
  }

  @override
  $RestorePendingTable createAlias(String alias) {
    return $RestorePendingTable(attachedDatabase, alias);
  }
}

class RestorePendingRow extends i0.DataClass
    implements i0.Insertable<i1.RestorePendingRow> {
  final int id;

  /// The part of the file, by its folder name.
  final String part;

  /// What makes the line the same line in another file.
  final String rowKey;

  /// `uid` of the song the line names.
  final String? trackRef;

  /// `uid` of the source the line names.
  final String? sourceRef;

  /// The checked line, a JSON object.
  final String payload;
  const RestorePendingRow({
    required this.id,
    required this.part,
    required this.rowKey,
    this.trackRef,
    this.sourceRef,
    required this.payload,
  });
  @override
  Map<String, i0.Expression> toColumns(bool nullToAbsent) {
    final map = <String, i0.Expression>{};
    map['id'] = i0.Variable<int>(id);
    map['part'] = i0.Variable<String>(part);
    map['row_key'] = i0.Variable<String>(rowKey);
    if (!nullToAbsent || trackRef != null) {
      map['track_ref'] = i0.Variable<String>(trackRef);
    }
    if (!nullToAbsent || sourceRef != null) {
      map['source_ref'] = i0.Variable<String>(sourceRef);
    }
    map['payload'] = i0.Variable<String>(payload);
    return map;
  }

  i1.RestorePendingCompanion toCompanion(bool nullToAbsent) {
    return i1.RestorePendingCompanion(
      id: i0.Value(id),
      part: i0.Value(part),
      rowKey: i0.Value(rowKey),
      trackRef: trackRef == null && nullToAbsent
          ? const i0.Value.absent()
          : i0.Value(trackRef),
      sourceRef: sourceRef == null && nullToAbsent
          ? const i0.Value.absent()
          : i0.Value(sourceRef),
      payload: i0.Value(payload),
    );
  }

  factory RestorePendingRow.fromJson(
    Map<String, dynamic> json, {
    i0.ValueSerializer? serializer,
  }) {
    serializer ??= i0.driftRuntimeOptions.defaultSerializer;
    return RestorePendingRow(
      id: serializer.fromJson<int>(json['id']),
      part: serializer.fromJson<String>(json['part']),
      rowKey: serializer.fromJson<String>(json['rowKey']),
      trackRef: serializer.fromJson<String?>(json['trackRef']),
      sourceRef: serializer.fromJson<String?>(json['sourceRef']),
      payload: serializer.fromJson<String>(json['payload']),
    );
  }
  @override
  Map<String, dynamic> toJson({i0.ValueSerializer? serializer}) {
    serializer ??= i0.driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'part': serializer.toJson<String>(part),
      'rowKey': serializer.toJson<String>(rowKey),
      'trackRef': serializer.toJson<String?>(trackRef),
      'sourceRef': serializer.toJson<String?>(sourceRef),
      'payload': serializer.toJson<String>(payload),
    };
  }

  i1.RestorePendingRow copyWith({
    int? id,
    String? part,
    String? rowKey,
    i0.Value<String?> trackRef = const i0.Value.absent(),
    i0.Value<String?> sourceRef = const i0.Value.absent(),
    String? payload,
  }) => i1.RestorePendingRow(
    id: id ?? this.id,
    part: part ?? this.part,
    rowKey: rowKey ?? this.rowKey,
    trackRef: trackRef.present ? trackRef.value : this.trackRef,
    sourceRef: sourceRef.present ? sourceRef.value : this.sourceRef,
    payload: payload ?? this.payload,
  );
  RestorePendingRow copyWithCompanion(i1.RestorePendingCompanion data) {
    return RestorePendingRow(
      id: data.id.present ? data.id.value : this.id,
      part: data.part.present ? data.part.value : this.part,
      rowKey: data.rowKey.present ? data.rowKey.value : this.rowKey,
      trackRef: data.trackRef.present ? data.trackRef.value : this.trackRef,
      sourceRef: data.sourceRef.present ? data.sourceRef.value : this.sourceRef,
      payload: data.payload.present ? data.payload.value : this.payload,
    );
  }

  @override
  String toString() {
    return (StringBuffer('RestorePendingRow(')
          ..write('id: $id, ')
          ..write('part: $part, ')
          ..write('rowKey: $rowKey, ')
          ..write('trackRef: $trackRef, ')
          ..write('sourceRef: $sourceRef, ')
          ..write('payload: $payload')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, part, rowKey, trackRef, sourceRef, payload);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is i1.RestorePendingRow &&
          other.id == this.id &&
          other.part == this.part &&
          other.rowKey == this.rowKey &&
          other.trackRef == this.trackRef &&
          other.sourceRef == this.sourceRef &&
          other.payload == this.payload);
}

class RestorePendingCompanion extends i0.UpdateCompanion<i1.RestorePendingRow> {
  final i0.Value<int> id;
  final i0.Value<String> part;
  final i0.Value<String> rowKey;
  final i0.Value<String?> trackRef;
  final i0.Value<String?> sourceRef;
  final i0.Value<String> payload;
  const RestorePendingCompanion({
    this.id = const i0.Value.absent(),
    this.part = const i0.Value.absent(),
    this.rowKey = const i0.Value.absent(),
    this.trackRef = const i0.Value.absent(),
    this.sourceRef = const i0.Value.absent(),
    this.payload = const i0.Value.absent(),
  });
  RestorePendingCompanion.insert({
    this.id = const i0.Value.absent(),
    required String part,
    required String rowKey,
    this.trackRef = const i0.Value.absent(),
    this.sourceRef = const i0.Value.absent(),
    required String payload,
  }) : part = i0.Value(part),
       rowKey = i0.Value(rowKey),
       payload = i0.Value(payload);
  static i0.Insertable<i1.RestorePendingRow> custom({
    i0.Expression<int>? id,
    i0.Expression<String>? part,
    i0.Expression<String>? rowKey,
    i0.Expression<String>? trackRef,
    i0.Expression<String>? sourceRef,
    i0.Expression<String>? payload,
  }) {
    return i0.RawValuesInsertable({
      if (id != null) 'id': id,
      if (part != null) 'part': part,
      if (rowKey != null) 'row_key': rowKey,
      if (trackRef != null) 'track_ref': trackRef,
      if (sourceRef != null) 'source_ref': sourceRef,
      if (payload != null) 'payload': payload,
    });
  }

  i1.RestorePendingCompanion copyWith({
    i0.Value<int>? id,
    i0.Value<String>? part,
    i0.Value<String>? rowKey,
    i0.Value<String?>? trackRef,
    i0.Value<String?>? sourceRef,
    i0.Value<String>? payload,
  }) {
    return i1.RestorePendingCompanion(
      id: id ?? this.id,
      part: part ?? this.part,
      rowKey: rowKey ?? this.rowKey,
      trackRef: trackRef ?? this.trackRef,
      sourceRef: sourceRef ?? this.sourceRef,
      payload: payload ?? this.payload,
    );
  }

  @override
  Map<String, i0.Expression> toColumns(bool nullToAbsent) {
    final map = <String, i0.Expression>{};
    if (id.present) {
      map['id'] = i0.Variable<int>(id.value);
    }
    if (part.present) {
      map['part'] = i0.Variable<String>(part.value);
    }
    if (rowKey.present) {
      map['row_key'] = i0.Variable<String>(rowKey.value);
    }
    if (trackRef.present) {
      map['track_ref'] = i0.Variable<String>(trackRef.value);
    }
    if (sourceRef.present) {
      map['source_ref'] = i0.Variable<String>(sourceRef.value);
    }
    if (payload.present) {
      map['payload'] = i0.Variable<String>(payload.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('RestorePendingCompanion(')
          ..write('id: $id, ')
          ..write('part: $part, ')
          ..write('rowKey: $rowKey, ')
          ..write('trackRef: $trackRef, ')
          ..write('sourceRef: $sourceRef, ')
          ..write('payload: $payload')
          ..write(')'))
        .toString();
  }
}

i0.Index get restorePendingTrack => i0.Index(
  'restore_pending_track',
  'CREATE INDEX restore_pending_track ON restore_pending (track_ref)',
);
