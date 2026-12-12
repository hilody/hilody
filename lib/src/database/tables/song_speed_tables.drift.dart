// dart format width=80
// ignore_for_file: type=lint
import 'package:drift/drift.dart' as i0;
import 'package:kanaru/src/database/tables/song_speed_tables.drift.dart' as i1;
import 'package:kanaru/src/database/tables/song_speed_tables.dart' as i2;
import 'package:drift/src/runtime/query_builder/query_builder.dart' as i3;
import 'package:kanaru/src/database/tables/library_track_tables.drift.dart'
    as i4;
import 'package:drift/internal/modular.dart' as i5;

typedef $$SongSpeedsTableCreateCompanionBuilder =
    i1.SongSpeedsCompanion Function({
      i0.Value<int> trackId,
      required int speedPct,
      required int updatedAt,
    });
typedef $$SongSpeedsTableUpdateCompanionBuilder =
    i1.SongSpeedsCompanion Function({
      i0.Value<int> trackId,
      i0.Value<int> speedPct,
      i0.Value<int> updatedAt,
    });

final class $$SongSpeedsTableReferences
    extends
        i0.BaseReferences<
          i0.GeneratedDatabase,
          i1.$SongSpeedsTable,
          i1.SongSpeedRow
        > {
  $$SongSpeedsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static i4.$TracksTable _trackIdTable(i0.GeneratedDatabase db) =>
      i5.ReadDatabaseContainer(db)
          .resultSet<i4.$TracksTable>('tracks')
          .createAlias('song_speeds__track_id__tracks__id');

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

class $$SongSpeedsTableFilterComposer
    extends i0.Composer<i0.GeneratedDatabase, i1.$SongSpeedsTable> {
  $$SongSpeedsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  i0.ColumnFilters<int> get speedPct => $composableBuilder(
    column: $table.speedPct,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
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

class $$SongSpeedsTableOrderingComposer
    extends i0.Composer<i0.GeneratedDatabase, i1.$SongSpeedsTable> {
  $$SongSpeedsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  i0.ColumnOrderings<int> get speedPct => $composableBuilder(
    column: $table.speedPct,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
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

class $$SongSpeedsTableAnnotationComposer
    extends i0.Composer<i0.GeneratedDatabase, i1.$SongSpeedsTable> {
  $$SongSpeedsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  i0.GeneratedColumn<int> get speedPct =>
      $composableBuilder(column: $table.speedPct, builder: (column) => column);

  i0.GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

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

class $$SongSpeedsTableTableManager
    extends
        i0.RootTableManager<
          i0.GeneratedDatabase,
          i1.$SongSpeedsTable,
          i1.SongSpeedRow,
          i1.$$SongSpeedsTableFilterComposer,
          i1.$$SongSpeedsTableOrderingComposer,
          i1.$$SongSpeedsTableAnnotationComposer,
          $$SongSpeedsTableCreateCompanionBuilder,
          $$SongSpeedsTableUpdateCompanionBuilder,
          (i1.SongSpeedRow, i1.$$SongSpeedsTableReferences),
          i1.SongSpeedRow,
          i0.PrefetchHooks Function({bool trackId})
        > {
  $$SongSpeedsTableTableManager(
    i0.GeneratedDatabase db,
    i1.$SongSpeedsTable table,
  ) : super(
        i0.TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              i1.$$SongSpeedsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              i1.$$SongSpeedsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              i1.$$SongSpeedsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                i0.Value<int> trackId = const i0.Value.absent(),
                i0.Value<int> speedPct = const i0.Value.absent(),
                i0.Value<int> updatedAt = const i0.Value.absent(),
              }) => i1.SongSpeedsCompanion(
                trackId: trackId,
                speedPct: speedPct,
                updatedAt: updatedAt,
              ),
          createCompanionCallback:
              ({
                i0.Value<int> trackId = const i0.Value.absent(),
                required int speedPct,
                required int updatedAt,
              }) => i1.SongSpeedsCompanion.insert(
                trackId: trackId,
                speedPct: speedPct,
                updatedAt: updatedAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<i1.$SongSpeedsTable, i1.SongSpeedRow>(table),
                  i1.$$SongSpeedsTableReferences(db, table, e),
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
                        referencedTable: i1.$$SongSpeedsTableReferences
                            ._trackIdTable(db),
                        referencedColumn: i1.$$SongSpeedsTableReferences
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

typedef $$SongSpeedsTableProcessedTableManager =
    i0.ProcessedTableManager<
      i0.GeneratedDatabase,
      i1.$SongSpeedsTable,
      i1.SongSpeedRow,
      i1.$$SongSpeedsTableFilterComposer,
      i1.$$SongSpeedsTableOrderingComposer,
      i1.$$SongSpeedsTableAnnotationComposer,
      $$SongSpeedsTableCreateCompanionBuilder,
      $$SongSpeedsTableUpdateCompanionBuilder,
      (i1.SongSpeedRow, i1.$$SongSpeedsTableReferences),
      i1.SongSpeedRow,
      i0.PrefetchHooks Function({bool trackId})
    >;

class $SongSpeedsTable extends i2.SongSpeeds
    with i0.TableInfo<$SongSpeedsTable, i1.SongSpeedRow> {
  @override
  final i0.GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SongSpeedsTable(this.attachedDatabase, [this._alias]);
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
  static const i0.VerificationMeta _speedPctMeta = const i0.VerificationMeta(
    'speedPct',
  );
  @override
  late final i0.GeneratedColumn<int> speedPct = i0.GeneratedColumn<int>(
    'speed_pct',
    aliasedName,
    false,
    check: () => i3.ComparableExpr(speedPct).isBetweenValues(50, 200),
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
  List<i0.GeneratedColumn> get $columns => [trackId, speedPct, updatedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'song_speeds';
  @override
  i0.VerificationContext validateIntegrity(
    i0.Insertable<i1.SongSpeedRow> instance, {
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
    if (data.containsKey('speed_pct')) {
      context.handle(
        _speedPctMeta,
        speedPct.isAcceptableOrUnknown(data['speed_pct']!, _speedPctMeta),
      );
    } else if (isInserting) {
      context.missing(_speedPctMeta);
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
  Set<i0.GeneratedColumn> get $primaryKey => {trackId};
  @override
  i1.SongSpeedRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return i1.SongSpeedRow(
      trackId: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.int,
        data['${effectivePrefix}track_id'],
      )!,
      speedPct: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.int,
        data['${effectivePrefix}speed_pct'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $SongSpeedsTable createAlias(String alias) {
    return $SongSpeedsTable(attachedDatabase, alias);
  }
}

class SongSpeedRow extends i0.DataClass
    implements i0.Insertable<i1.SongSpeedRow> {
  final int trackId;
  final int speedPct;

  /// Epoch ms of the last write.
  final int updatedAt;
  const SongSpeedRow({
    required this.trackId,
    required this.speedPct,
    required this.updatedAt,
  });
  @override
  Map<String, i0.Expression> toColumns(bool nullToAbsent) {
    final map = <String, i0.Expression>{};
    map['track_id'] = i0.Variable<int>(trackId);
    map['speed_pct'] = i0.Variable<int>(speedPct);
    map['updated_at'] = i0.Variable<int>(updatedAt);
    return map;
  }

  i1.SongSpeedsCompanion toCompanion(bool nullToAbsent) {
    return i1.SongSpeedsCompanion(
      trackId: i0.Value(trackId),
      speedPct: i0.Value(speedPct),
      updatedAt: i0.Value(updatedAt),
    );
  }

  factory SongSpeedRow.fromJson(
    Map<String, dynamic> json, {
    i0.ValueSerializer? serializer,
  }) {
    serializer ??= i0.driftRuntimeOptions.defaultSerializer;
    return SongSpeedRow(
      trackId: serializer.fromJson<int>(json['trackId']),
      speedPct: serializer.fromJson<int>(json['speedPct']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({i0.ValueSerializer? serializer}) {
    serializer ??= i0.driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'trackId': serializer.toJson<int>(trackId),
      'speedPct': serializer.toJson<int>(speedPct),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  i1.SongSpeedRow copyWith({int? trackId, int? speedPct, int? updatedAt}) =>
      i1.SongSpeedRow(
        trackId: trackId ?? this.trackId,
        speedPct: speedPct ?? this.speedPct,
        updatedAt: updatedAt ?? this.updatedAt,
      );
  SongSpeedRow copyWithCompanion(i1.SongSpeedsCompanion data) {
    return SongSpeedRow(
      trackId: data.trackId.present ? data.trackId.value : this.trackId,
      speedPct: data.speedPct.present ? data.speedPct.value : this.speedPct,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SongSpeedRow(')
          ..write('trackId: $trackId, ')
          ..write('speedPct: $speedPct, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(trackId, speedPct, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is i1.SongSpeedRow &&
          other.trackId == this.trackId &&
          other.speedPct == this.speedPct &&
          other.updatedAt == this.updatedAt);
}

class SongSpeedsCompanion extends i0.UpdateCompanion<i1.SongSpeedRow> {
  final i0.Value<int> trackId;
  final i0.Value<int> speedPct;
  final i0.Value<int> updatedAt;
  const SongSpeedsCompanion({
    this.trackId = const i0.Value.absent(),
    this.speedPct = const i0.Value.absent(),
    this.updatedAt = const i0.Value.absent(),
  });
  SongSpeedsCompanion.insert({
    this.trackId = const i0.Value.absent(),
    required int speedPct,
    required int updatedAt,
  }) : speedPct = i0.Value(speedPct),
       updatedAt = i0.Value(updatedAt);
  static i0.Insertable<i1.SongSpeedRow> custom({
    i0.Expression<int>? trackId,
    i0.Expression<int>? speedPct,
    i0.Expression<int>? updatedAt,
  }) {
    return i0.RawValuesInsertable({
      if (trackId != null) 'track_id': trackId,
      if (speedPct != null) 'speed_pct': speedPct,
      if (updatedAt != null) 'updated_at': updatedAt,
    });
  }

  i1.SongSpeedsCompanion copyWith({
    i0.Value<int>? trackId,
    i0.Value<int>? speedPct,
    i0.Value<int>? updatedAt,
  }) {
    return i1.SongSpeedsCompanion(
      trackId: trackId ?? this.trackId,
      speedPct: speedPct ?? this.speedPct,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  Map<String, i0.Expression> toColumns(bool nullToAbsent) {
    final map = <String, i0.Expression>{};
    if (trackId.present) {
      map['track_id'] = i0.Variable<int>(trackId.value);
    }
    if (speedPct.present) {
      map['speed_pct'] = i0.Variable<int>(speedPct.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = i0.Variable<int>(updatedAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SongSpeedsCompanion(')
          ..write('trackId: $trackId, ')
          ..write('speedPct: $speedPct, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }
}
