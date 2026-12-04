// dart format width=80
// ignore_for_file: type=lint
import 'package:drift/drift.dart' as i0;
import 'package:kanaru/src/database/tables/library_track_search.drift.dart'
    as i1;

typedef $TrackSearchCreateCompanionBuilder = i1.TrackSearchCompanion Function({
  required String titleSearch,
  required String artistSearch,
  required String albumSearch,
  required String albumArtistSearch,
  required String genreSearch,
  required String composerSearch,
  i0.Value<int> rowid,
});
typedef $TrackSearchUpdateCompanionBuilder = i1.TrackSearchCompanion Function({
  i0.Value<String> titleSearch,
  i0.Value<String> artistSearch,
  i0.Value<String> albumSearch,
  i0.Value<String> albumArtistSearch,
  i0.Value<String> genreSearch,
  i0.Value<String> composerSearch,
  i0.Value<int> rowid,
});

class $TrackSearchFilterComposer
    extends i0.Composer<i0.GeneratedDatabase, i1.TrackSearch> {
  $TrackSearchFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  i0.ColumnFilters<String> get titleSearch => $composableBuilder(
    column: $table.titleSearch,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<String> get artistSearch => $composableBuilder(
    column: $table.artistSearch,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<String> get albumSearch => $composableBuilder(
    column: $table.albumSearch,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<String> get albumArtistSearch => $composableBuilder(
    column: $table.albumArtistSearch,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<String> get genreSearch => $composableBuilder(
    column: $table.genreSearch,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<String> get composerSearch => $composableBuilder(
    column: $table.composerSearch,
    builder: (column) => i0.ColumnFilters(column),
  );
}

class $TrackSearchOrderingComposer
    extends i0.Composer<i0.GeneratedDatabase, i1.TrackSearch> {
  $TrackSearchOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  i0.ColumnOrderings<String> get titleSearch => $composableBuilder(
    column: $table.titleSearch,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<String> get artistSearch => $composableBuilder(
    column: $table.artistSearch,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<String> get albumSearch => $composableBuilder(
    column: $table.albumSearch,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<String> get albumArtistSearch => $composableBuilder(
    column: $table.albumArtistSearch,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<String> get genreSearch => $composableBuilder(
    column: $table.genreSearch,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<String> get composerSearch => $composableBuilder(
    column: $table.composerSearch,
    builder: (column) => i0.ColumnOrderings(column),
  );
}

class $TrackSearchAnnotationComposer
    extends i0.Composer<i0.GeneratedDatabase, i1.TrackSearch> {
  $TrackSearchAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  i0.GeneratedColumn<String> get titleSearch => $composableBuilder(
    column: $table.titleSearch,
    builder: (column) => column,
  );

  i0.GeneratedColumn<String> get artistSearch => $composableBuilder(
    column: $table.artistSearch,
    builder: (column) => column,
  );

  i0.GeneratedColumn<String> get albumSearch => $composableBuilder(
    column: $table.albumSearch,
    builder: (column) => column,
  );

  i0.GeneratedColumn<String> get albumArtistSearch => $composableBuilder(
    column: $table.albumArtistSearch,
    builder: (column) => column,
  );

  i0.GeneratedColumn<String> get genreSearch => $composableBuilder(
    column: $table.genreSearch,
    builder: (column) => column,
  );

  i0.GeneratedColumn<String> get composerSearch => $composableBuilder(
    column: $table.composerSearch,
    builder: (column) => column,
  );
}

class $TrackSearchTableManager
    extends
        i0.RootTableManager<
          i0.GeneratedDatabase,
          i1.TrackSearch,
          i1.TrackSearchData,
          i1.$TrackSearchFilterComposer,
          i1.$TrackSearchOrderingComposer,
          i1.$TrackSearchAnnotationComposer,
          $TrackSearchCreateCompanionBuilder,
          $TrackSearchUpdateCompanionBuilder,
          (
            i1.TrackSearchData,
            i0.BaseReferences<
              i0.GeneratedDatabase,
              i1.TrackSearch,
              i1.TrackSearchData
            >,
          ),
          i1.TrackSearchData,
          i0.PrefetchHooks Function()
        > {
  $TrackSearchTableManager(i0.GeneratedDatabase db, i1.TrackSearch table)
    : super(
        i0.TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              i1.$TrackSearchFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              i1.$TrackSearchOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              i1.$TrackSearchAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                i0.Value<String> titleSearch = const i0.Value.absent(),
                i0.Value<String> artistSearch = const i0.Value.absent(),
                i0.Value<String> albumSearch = const i0.Value.absent(),
                i0.Value<String> albumArtistSearch = const i0.Value.absent(),
                i0.Value<String> genreSearch = const i0.Value.absent(),
                i0.Value<String> composerSearch = const i0.Value.absent(),
                i0.Value<int> rowid = const i0.Value.absent(),
              }) => i1.TrackSearchCompanion(
                titleSearch: titleSearch,
                artistSearch: artistSearch,
                albumSearch: albumSearch,
                albumArtistSearch: albumArtistSearch,
                genreSearch: genreSearch,
                composerSearch: composerSearch,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String titleSearch,
                required String artistSearch,
                required String albumSearch,
                required String albumArtistSearch,
                required String genreSearch,
                required String composerSearch,
                i0.Value<int> rowid = const i0.Value.absent(),
              }) => i1.TrackSearchCompanion.insert(
                titleSearch: titleSearch,
                artistSearch: artistSearch,
                albumSearch: albumSearch,
                albumArtistSearch: albumArtistSearch,
                genreSearch: genreSearch,
                composerSearch: composerSearch,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<i1.TrackSearch, i1.TrackSearchData>(table),
                  i0.BaseReferences<
                    i0.GeneratedDatabase,
                    i1.TrackSearch,
                    i1.TrackSearchData
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $TrackSearchProcessedTableManager =
    i0.ProcessedTableManager<
      i0.GeneratedDatabase,
      i1.TrackSearch,
      i1.TrackSearchData,
      i1.$TrackSearchFilterComposer,
      i1.$TrackSearchOrderingComposer,
      i1.$TrackSearchAnnotationComposer,
      $TrackSearchCreateCompanionBuilder,
      $TrackSearchUpdateCompanionBuilder,
      (
        i1.TrackSearchData,
        i0.BaseReferences<
          i0.GeneratedDatabase,
          i1.TrackSearch,
          i1.TrackSearchData
        >,
      ),
      i1.TrackSearchData,
      i0.PrefetchHooks Function()
    >;

class TrackSearch extends i0.Table
    with
        i0.TableInfo<TrackSearch, i1.TrackSearchData>,
        i0.VirtualTableInfo<TrackSearch, i1.TrackSearchData> {
  @override
  final i0.GeneratedDatabase attachedDatabase;
  final String? _alias;
  TrackSearch(this.attachedDatabase, [this._alias]);
  static const i0.VerificationMeta _titleSearchMeta = const i0.VerificationMeta(
    'titleSearch',
  );
  late final i0.GeneratedColumn<String> titleSearch =
      i0.GeneratedColumn<String>(
        'title_search',
        aliasedName,
        false,
        type: i0.DriftSqlType.string,
        requiredDuringInsert: true,
        $customConstraints: '',
      );
  static const i0.VerificationMeta _artistSearchMeta =
      const i0.VerificationMeta('artistSearch');
  late final i0.GeneratedColumn<String> artistSearch =
      i0.GeneratedColumn<String>(
        'artist_search',
        aliasedName,
        false,
        type: i0.DriftSqlType.string,
        requiredDuringInsert: true,
        $customConstraints: '',
      );
  static const i0.VerificationMeta _albumSearchMeta = const i0.VerificationMeta(
    'albumSearch',
  );
  late final i0.GeneratedColumn<String> albumSearch =
      i0.GeneratedColumn<String>(
        'album_search',
        aliasedName,
        false,
        type: i0.DriftSqlType.string,
        requiredDuringInsert: true,
        $customConstraints: '',
      );
  static const i0.VerificationMeta _albumArtistSearchMeta =
      const i0.VerificationMeta('albumArtistSearch');
  late final i0.GeneratedColumn<String> albumArtistSearch =
      i0.GeneratedColumn<String>(
        'album_artist_search',
        aliasedName,
        false,
        type: i0.DriftSqlType.string,
        requiredDuringInsert: true,
        $customConstraints: '',
      );
  static const i0.VerificationMeta _genreSearchMeta = const i0.VerificationMeta(
    'genreSearch',
  );
  late final i0.GeneratedColumn<String> genreSearch =
      i0.GeneratedColumn<String>(
        'genre_search',
        aliasedName,
        false,
        type: i0.DriftSqlType.string,
        requiredDuringInsert: true,
        $customConstraints: '',
      );
  static const i0.VerificationMeta _composerSearchMeta =
      const i0.VerificationMeta('composerSearch');
  late final i0.GeneratedColumn<String> composerSearch =
      i0.GeneratedColumn<String>(
        'composer_search',
        aliasedName,
        false,
        type: i0.DriftSqlType.string,
        requiredDuringInsert: true,
        $customConstraints: '',
      );
  @override
  List<i0.GeneratedColumn> get $columns => [
    titleSearch,
    artistSearch,
    albumSearch,
    albumArtistSearch,
    genreSearch,
    composerSearch,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'track_search';
  @override
  i0.VerificationContext validateIntegrity(
    i0.Insertable<i1.TrackSearchData> instance, {
    bool isInserting = false,
  }) {
    final context = i0.VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('title_search')) {
      context.handle(
        _titleSearchMeta,
        titleSearch.isAcceptableOrUnknown(
          data['title_search']!,
          _titleSearchMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_titleSearchMeta);
    }
    if (data.containsKey('artist_search')) {
      context.handle(
        _artistSearchMeta,
        artistSearch.isAcceptableOrUnknown(
          data['artist_search']!,
          _artistSearchMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_artistSearchMeta);
    }
    if (data.containsKey('album_search')) {
      context.handle(
        _albumSearchMeta,
        albumSearch.isAcceptableOrUnknown(
          data['album_search']!,
          _albumSearchMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_albumSearchMeta);
    }
    if (data.containsKey('album_artist_search')) {
      context.handle(
        _albumArtistSearchMeta,
        albumArtistSearch.isAcceptableOrUnknown(
          data['album_artist_search']!,
          _albumArtistSearchMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_albumArtistSearchMeta);
    }
    if (data.containsKey('genre_search')) {
      context.handle(
        _genreSearchMeta,
        genreSearch.isAcceptableOrUnknown(
          data['genre_search']!,
          _genreSearchMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_genreSearchMeta);
    }
    if (data.containsKey('composer_search')) {
      context.handle(
        _composerSearchMeta,
        composerSearch.isAcceptableOrUnknown(
          data['composer_search']!,
          _composerSearchMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_composerSearchMeta);
    }
    return context;
  }

  @override
  Set<i0.GeneratedColumn> get $primaryKey => const {};
  @override
  i1.TrackSearchData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return i1.TrackSearchData(
      titleSearch: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.string,
        data['${effectivePrefix}title_search'],
      )!,
      artistSearch: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.string,
        data['${effectivePrefix}artist_search'],
      )!,
      albumSearch: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.string,
        data['${effectivePrefix}album_search'],
      )!,
      albumArtistSearch: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.string,
        data['${effectivePrefix}album_artist_search'],
      )!,
      genreSearch: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.string,
        data['${effectivePrefix}genre_search'],
      )!,
      composerSearch: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.string,
        data['${effectivePrefix}composer_search'],
      )!,
    );
  }

  @override
  TrackSearch createAlias(String alias) {
    return TrackSearch(attachedDatabase, alias);
  }

  @override
  bool get dontWriteConstraints => true;
  @override
  String get moduleAndArgs =>
      'fts5(title_search, artist_search, album_search, album_artist_search, genre_search, composer_search, content=\'tracks\', content_rowid=\'id\', tokenize=\'unicode61 remove_diacritics 0\', prefix=\'1 2 3\')';
}

class TrackSearchData extends i0.DataClass
    implements i0.Insertable<i1.TrackSearchData> {
  final String titleSearch;
  final String artistSearch;
  final String albumSearch;
  final String albumArtistSearch;
  final String genreSearch;
  final String composerSearch;
  const TrackSearchData({
    required this.titleSearch,
    required this.artistSearch,
    required this.albumSearch,
    required this.albumArtistSearch,
    required this.genreSearch,
    required this.composerSearch,
  });
  @override
  Map<String, i0.Expression> toColumns(bool nullToAbsent) {
    final map = <String, i0.Expression>{};
    map['title_search'] = i0.Variable<String>(titleSearch);
    map['artist_search'] = i0.Variable<String>(artistSearch);
    map['album_search'] = i0.Variable<String>(albumSearch);
    map['album_artist_search'] = i0.Variable<String>(albumArtistSearch);
    map['genre_search'] = i0.Variable<String>(genreSearch);
    map['composer_search'] = i0.Variable<String>(composerSearch);
    return map;
  }

  i1.TrackSearchCompanion toCompanion(bool nullToAbsent) {
    return i1.TrackSearchCompanion(
      titleSearch: i0.Value(titleSearch),
      artistSearch: i0.Value(artistSearch),
      albumSearch: i0.Value(albumSearch),
      albumArtistSearch: i0.Value(albumArtistSearch),
      genreSearch: i0.Value(genreSearch),
      composerSearch: i0.Value(composerSearch),
    );
  }

  factory TrackSearchData.fromJson(
    Map<String, dynamic> json, {
    i0.ValueSerializer? serializer,
  }) {
    serializer ??= i0.driftRuntimeOptions.defaultSerializer;
    return TrackSearchData(
      titleSearch: serializer.fromJson<String>(json['title_search']),
      artistSearch: serializer.fromJson<String>(json['artist_search']),
      albumSearch: serializer.fromJson<String>(json['album_search']),
      albumArtistSearch: serializer.fromJson<String>(
        json['album_artist_search'],
      ),
      genreSearch: serializer.fromJson<String>(json['genre_search']),
      composerSearch: serializer.fromJson<String>(json['composer_search']),
    );
  }
  @override
  Map<String, dynamic> toJson({i0.ValueSerializer? serializer}) {
    serializer ??= i0.driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'title_search': serializer.toJson<String>(titleSearch),
      'artist_search': serializer.toJson<String>(artistSearch),
      'album_search': serializer.toJson<String>(albumSearch),
      'album_artist_search': serializer.toJson<String>(albumArtistSearch),
      'genre_search': serializer.toJson<String>(genreSearch),
      'composer_search': serializer.toJson<String>(composerSearch),
    };
  }

  i1.TrackSearchData copyWith({
    String? titleSearch,
    String? artistSearch,
    String? albumSearch,
    String? albumArtistSearch,
    String? genreSearch,
    String? composerSearch,
  }) => i1.TrackSearchData(
    titleSearch: titleSearch ?? this.titleSearch,
    artistSearch: artistSearch ?? this.artistSearch,
    albumSearch: albumSearch ?? this.albumSearch,
    albumArtistSearch: albumArtistSearch ?? this.albumArtistSearch,
    genreSearch: genreSearch ?? this.genreSearch,
    composerSearch: composerSearch ?? this.composerSearch,
  );
  TrackSearchData copyWithCompanion(i1.TrackSearchCompanion data) {
    return TrackSearchData(
      titleSearch: data.titleSearch.present
          ? data.titleSearch.value
          : this.titleSearch,
      artistSearch: data.artistSearch.present
          ? data.artistSearch.value
          : this.artistSearch,
      albumSearch: data.albumSearch.present
          ? data.albumSearch.value
          : this.albumSearch,
      albumArtistSearch: data.albumArtistSearch.present
          ? data.albumArtistSearch.value
          : this.albumArtistSearch,
      genreSearch: data.genreSearch.present
          ? data.genreSearch.value
          : this.genreSearch,
      composerSearch: data.composerSearch.present
          ? data.composerSearch.value
          : this.composerSearch,
    );
  }

  @override
  String toString() {
    return (StringBuffer('TrackSearchData(')
          ..write('titleSearch: $titleSearch, ')
          ..write('artistSearch: $artistSearch, ')
          ..write('albumSearch: $albumSearch, ')
          ..write('albumArtistSearch: $albumArtistSearch, ')
          ..write('genreSearch: $genreSearch, ')
          ..write('composerSearch: $composerSearch')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    titleSearch,
    artistSearch,
    albumSearch,
    albumArtistSearch,
    genreSearch,
    composerSearch,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is i1.TrackSearchData &&
          other.titleSearch == this.titleSearch &&
          other.artistSearch == this.artistSearch &&
          other.albumSearch == this.albumSearch &&
          other.albumArtistSearch == this.albumArtistSearch &&
          other.genreSearch == this.genreSearch &&
          other.composerSearch == this.composerSearch);
}

class TrackSearchCompanion extends i0.UpdateCompanion<i1.TrackSearchData> {
  final i0.Value<String> titleSearch;
  final i0.Value<String> artistSearch;
  final i0.Value<String> albumSearch;
  final i0.Value<String> albumArtistSearch;
  final i0.Value<String> genreSearch;
  final i0.Value<String> composerSearch;
  final i0.Value<int> rowid;
  const TrackSearchCompanion({
    this.titleSearch = const i0.Value.absent(),
    this.artistSearch = const i0.Value.absent(),
    this.albumSearch = const i0.Value.absent(),
    this.albumArtistSearch = const i0.Value.absent(),
    this.genreSearch = const i0.Value.absent(),
    this.composerSearch = const i0.Value.absent(),
    this.rowid = const i0.Value.absent(),
  });
  TrackSearchCompanion.insert({
    required String titleSearch,
    required String artistSearch,
    required String albumSearch,
    required String albumArtistSearch,
    required String genreSearch,
    required String composerSearch,
    this.rowid = const i0.Value.absent(),
  }) : titleSearch = i0.Value(titleSearch),
       artistSearch = i0.Value(artistSearch),
       albumSearch = i0.Value(albumSearch),
       albumArtistSearch = i0.Value(albumArtistSearch),
       genreSearch = i0.Value(genreSearch),
       composerSearch = i0.Value(composerSearch);
  static i0.Insertable<i1.TrackSearchData> custom({
    i0.Expression<String>? titleSearch,
    i0.Expression<String>? artistSearch,
    i0.Expression<String>? albumSearch,
    i0.Expression<String>? albumArtistSearch,
    i0.Expression<String>? genreSearch,
    i0.Expression<String>? composerSearch,
    i0.Expression<int>? rowid,
  }) {
    return i0.RawValuesInsertable({
      if (titleSearch != null) 'title_search': titleSearch,
      if (artistSearch != null) 'artist_search': artistSearch,
      if (albumSearch != null) 'album_search': albumSearch,
      if (albumArtistSearch != null) 'album_artist_search': albumArtistSearch,
      if (genreSearch != null) 'genre_search': genreSearch,
      if (composerSearch != null) 'composer_search': composerSearch,
      if (rowid != null) 'rowid': rowid,
    });
  }

  i1.TrackSearchCompanion copyWith({
    i0.Value<String>? titleSearch,
    i0.Value<String>? artistSearch,
    i0.Value<String>? albumSearch,
    i0.Value<String>? albumArtistSearch,
    i0.Value<String>? genreSearch,
    i0.Value<String>? composerSearch,
    i0.Value<int>? rowid,
  }) {
    return i1.TrackSearchCompanion(
      titleSearch: titleSearch ?? this.titleSearch,
      artistSearch: artistSearch ?? this.artistSearch,
      albumSearch: albumSearch ?? this.albumSearch,
      albumArtistSearch: albumArtistSearch ?? this.albumArtistSearch,
      genreSearch: genreSearch ?? this.genreSearch,
      composerSearch: composerSearch ?? this.composerSearch,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, i0.Expression> toColumns(bool nullToAbsent) {
    final map = <String, i0.Expression>{};
    if (titleSearch.present) {
      map['title_search'] = i0.Variable<String>(titleSearch.value);
    }
    if (artistSearch.present) {
      map['artist_search'] = i0.Variable<String>(artistSearch.value);
    }
    if (albumSearch.present) {
      map['album_search'] = i0.Variable<String>(albumSearch.value);
    }
    if (albumArtistSearch.present) {
      map['album_artist_search'] = i0.Variable<String>(albumArtistSearch.value);
    }
    if (genreSearch.present) {
      map['genre_search'] = i0.Variable<String>(genreSearch.value);
    }
    if (composerSearch.present) {
      map['composer_search'] = i0.Variable<String>(composerSearch.value);
    }
    if (rowid.present) {
      map['rowid'] = i0.Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('TrackSearchCompanion(')
          ..write('titleSearch: $titleSearch, ')
          ..write('artistSearch: $artistSearch, ')
          ..write('albumSearch: $albumSearch, ')
          ..write('albumArtistSearch: $albumArtistSearch, ')
          ..write('genreSearch: $genreSearch, ')
          ..write('composerSearch: $composerSearch, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

i0.Trigger get tracksSearchInsert => i0.Trigger(
  'CREATE TRIGGER tracks_search_insert AFTER INSERT ON tracks BEGIN INSERT INTO track_search ("rowid", title_search, artist_search, album_search, album_artist_search, genre_search, composer_search) VALUES (new.id, new.title_search, new.artist_search, new.album_search, new.album_artist_search, new.genre_search, new.composer_search);END',
  'tracks_search_insert',
);
i0.Trigger get tracksSearchDelete => i0.Trigger(
  'CREATE TRIGGER tracks_search_delete AFTER DELETE ON tracks BEGIN INSERT INTO track_search (track_search, "rowid", title_search, artist_search, album_search, album_artist_search, genre_search, composer_search) VALUES (\'delete\', old.id, old.title_search, old.artist_search, old.album_search, old.album_artist_search, old.genre_search, old.composer_search);END',
  'tracks_search_delete',
);
i0.Trigger get tracksSearchUpdate => i0.Trigger(
  'CREATE TRIGGER tracks_search_update AFTER UPDATE OF title_search, artist_search, album_search, album_artist_search, genre_search, composer_search ON tracks WHEN old.title_search IS NOT new.title_search OR old.artist_search IS NOT new.artist_search OR old.album_search IS NOT new.album_search OR old.album_artist_search IS NOT new.album_artist_search OR old.genre_search IS NOT new.genre_search OR old.composer_search IS NOT new.composer_search BEGIN INSERT INTO track_search (track_search, "rowid", title_search, artist_search, album_search, album_artist_search, genre_search, composer_search) VALUES (\'delete\', old.id, old.title_search, old.artist_search, old.album_search, old.album_artist_search, old.genre_search, old.composer_search);INSERT INTO track_search ("rowid", title_search, artist_search, album_search, album_artist_search, genre_search, composer_search) VALUES (new.id, new.title_search, new.artist_search, new.album_search, new.album_artist_search, new.genre_search, new.composer_search);END',
  'tracks_search_update',
);
