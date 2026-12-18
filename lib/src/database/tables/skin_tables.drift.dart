// dart format width=80
// ignore_for_file: type=lint
import 'package:drift/drift.dart' as i0;
import 'package:hilody/src/database/tables/skin_tables.drift.dart' as i1;
import 'package:hilody/src/database/tables/skin_tables.dart' as i2;

typedef $$SkinsTableCreateCompanionBuilder = i1.SkinsCompanion Function({
  required String installId,
  required String id,
  required int version,
  required String parts,
  required String manifestJson,
  i0.Value<String?> packageDir,
  required String packageSha256,
  required int size,
  required String origin,
  i0.Value<String?> repoUrl,
  required int installedAt,
  required int updatedAt,
  i0.Value<int?> removedAt,
  i0.Value<int> rowid,
});
typedef $$SkinsTableUpdateCompanionBuilder = i1.SkinsCompanion Function({
  i0.Value<String> installId,
  i0.Value<String> id,
  i0.Value<int> version,
  i0.Value<String> parts,
  i0.Value<String> manifestJson,
  i0.Value<String?> packageDir,
  i0.Value<String> packageSha256,
  i0.Value<int> size,
  i0.Value<String> origin,
  i0.Value<String?> repoUrl,
  i0.Value<int> installedAt,
  i0.Value<int> updatedAt,
  i0.Value<int?> removedAt,
  i0.Value<int> rowid,
});

class $$SkinsTableFilterComposer
    extends i0.Composer<i0.GeneratedDatabase, i1.$SkinsTable> {
  $$SkinsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  i0.ColumnFilters<String> get installId => $composableBuilder(
    column: $table.installId,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<String> get parts => $composableBuilder(
    column: $table.parts,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<String> get manifestJson => $composableBuilder(
    column: $table.manifestJson,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<String> get packageDir => $composableBuilder(
    column: $table.packageDir,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<String> get packageSha256 => $composableBuilder(
    column: $table.packageSha256,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<int> get size => $composableBuilder(
    column: $table.size,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<String> get origin => $composableBuilder(
    column: $table.origin,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<String> get repoUrl => $composableBuilder(
    column: $table.repoUrl,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<int> get installedAt => $composableBuilder(
    column: $table.installedAt,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => i0.ColumnFilters(column),
  );

  i0.ColumnFilters<int> get removedAt => $composableBuilder(
    column: $table.removedAt,
    builder: (column) => i0.ColumnFilters(column),
  );
}

class $$SkinsTableOrderingComposer
    extends i0.Composer<i0.GeneratedDatabase, i1.$SkinsTable> {
  $$SkinsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  i0.ColumnOrderings<String> get installId => $composableBuilder(
    column: $table.installId,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<String> get parts => $composableBuilder(
    column: $table.parts,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<String> get manifestJson => $composableBuilder(
    column: $table.manifestJson,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<String> get packageDir => $composableBuilder(
    column: $table.packageDir,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<String> get packageSha256 => $composableBuilder(
    column: $table.packageSha256,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<int> get size => $composableBuilder(
    column: $table.size,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<String> get origin => $composableBuilder(
    column: $table.origin,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<String> get repoUrl => $composableBuilder(
    column: $table.repoUrl,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<int> get installedAt => $composableBuilder(
    column: $table.installedAt,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => i0.ColumnOrderings(column),
  );

  i0.ColumnOrderings<int> get removedAt => $composableBuilder(
    column: $table.removedAt,
    builder: (column) => i0.ColumnOrderings(column),
  );
}

class $$SkinsTableAnnotationComposer
    extends i0.Composer<i0.GeneratedDatabase, i1.$SkinsTable> {
  $$SkinsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  i0.GeneratedColumn<String> get installId =>
      $composableBuilder(column: $table.installId, builder: (column) => column);

  i0.GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  i0.GeneratedColumn<int> get version =>
      $composableBuilder(column: $table.version, builder: (column) => column);

  i0.GeneratedColumn<String> get parts =>
      $composableBuilder(column: $table.parts, builder: (column) => column);

  i0.GeneratedColumn<String> get manifestJson => $composableBuilder(
    column: $table.manifestJson,
    builder: (column) => column,
  );

  i0.GeneratedColumn<String> get packageDir => $composableBuilder(
    column: $table.packageDir,
    builder: (column) => column,
  );

  i0.GeneratedColumn<String> get packageSha256 => $composableBuilder(
    column: $table.packageSha256,
    builder: (column) => column,
  );

  i0.GeneratedColumn<int> get size =>
      $composableBuilder(column: $table.size, builder: (column) => column);

  i0.GeneratedColumn<String> get origin =>
      $composableBuilder(column: $table.origin, builder: (column) => column);

  i0.GeneratedColumn<String> get repoUrl =>
      $composableBuilder(column: $table.repoUrl, builder: (column) => column);

  i0.GeneratedColumn<int> get installedAt => $composableBuilder(
    column: $table.installedAt,
    builder: (column) => column,
  );

  i0.GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  i0.GeneratedColumn<int> get removedAt =>
      $composableBuilder(column: $table.removedAt, builder: (column) => column);
}

class $$SkinsTableTableManager
    extends
        i0.RootTableManager<
          i0.GeneratedDatabase,
          i1.$SkinsTable,
          i1.SkinRow,
          i1.$$SkinsTableFilterComposer,
          i1.$$SkinsTableOrderingComposer,
          i1.$$SkinsTableAnnotationComposer,
          $$SkinsTableCreateCompanionBuilder,
          $$SkinsTableUpdateCompanionBuilder,
          (
            i1.SkinRow,
            i0.BaseReferences<i0.GeneratedDatabase, i1.$SkinsTable, i1.SkinRow>,
          ),
          i1.SkinRow,
          i0.PrefetchHooks Function()
        > {
  $$SkinsTableTableManager(i0.GeneratedDatabase db, i1.$SkinsTable table)
    : super(
        i0.TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              i1.$$SkinsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              i1.$$SkinsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              i1.$$SkinsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                i0.Value<String> installId = const i0.Value.absent(),
                i0.Value<String> id = const i0.Value.absent(),
                i0.Value<int> version = const i0.Value.absent(),
                i0.Value<String> parts = const i0.Value.absent(),
                i0.Value<String> manifestJson = const i0.Value.absent(),
                i0.Value<String?> packageDir = const i0.Value.absent(),
                i0.Value<String> packageSha256 = const i0.Value.absent(),
                i0.Value<int> size = const i0.Value.absent(),
                i0.Value<String> origin = const i0.Value.absent(),
                i0.Value<String?> repoUrl = const i0.Value.absent(),
                i0.Value<int> installedAt = const i0.Value.absent(),
                i0.Value<int> updatedAt = const i0.Value.absent(),
                i0.Value<int?> removedAt = const i0.Value.absent(),
                i0.Value<int> rowid = const i0.Value.absent(),
              }) => i1.SkinsCompanion(
                installId: installId,
                id: id,
                version: version,
                parts: parts,
                manifestJson: manifestJson,
                packageDir: packageDir,
                packageSha256: packageSha256,
                size: size,
                origin: origin,
                repoUrl: repoUrl,
                installedAt: installedAt,
                updatedAt: updatedAt,
                removedAt: removedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String installId,
                required String id,
                required int version,
                required String parts,
                required String manifestJson,
                i0.Value<String?> packageDir = const i0.Value.absent(),
                required String packageSha256,
                required int size,
                required String origin,
                i0.Value<String?> repoUrl = const i0.Value.absent(),
                required int installedAt,
                required int updatedAt,
                i0.Value<int?> removedAt = const i0.Value.absent(),
                i0.Value<int> rowid = const i0.Value.absent(),
              }) => i1.SkinsCompanion.insert(
                installId: installId,
                id: id,
                version: version,
                parts: parts,
                manifestJson: manifestJson,
                packageDir: packageDir,
                packageSha256: packageSha256,
                size: size,
                origin: origin,
                repoUrl: repoUrl,
                installedAt: installedAt,
                updatedAt: updatedAt,
                removedAt: removedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<i1.$SkinsTable, i1.SkinRow>(table),
                  i0.BaseReferences<
                    i0.GeneratedDatabase,
                    i1.$SkinsTable,
                    i1.SkinRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SkinsTableProcessedTableManager =
    i0.ProcessedTableManager<
      i0.GeneratedDatabase,
      i1.$SkinsTable,
      i1.SkinRow,
      i1.$$SkinsTableFilterComposer,
      i1.$$SkinsTableOrderingComposer,
      i1.$$SkinsTableAnnotationComposer,
      $$SkinsTableCreateCompanionBuilder,
      $$SkinsTableUpdateCompanionBuilder,
      (
        i1.SkinRow,
        i0.BaseReferences<i0.GeneratedDatabase, i1.$SkinsTable, i1.SkinRow>,
      ),
      i1.SkinRow,
      i0.PrefetchHooks Function()
    >;
i0.Index get skinsRepoEntry => i0.Index(
  'skins_repo_entry',
  'CREATE UNIQUE INDEX skins_repo_entry ON skins (repo_url, id)',
);

class $SkinsTable extends i2.Skins with i0.TableInfo<$SkinsTable, i1.SkinRow> {
  @override
  final i0.GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SkinsTable(this.attachedDatabase, [this._alias]);
  static const i0.VerificationMeta _installIdMeta = const i0.VerificationMeta(
    'installId',
  );
  @override
  late final i0.GeneratedColumn<String> installId = i0.GeneratedColumn<String>(
    'install_id',
    aliasedName,
    false,
    type: i0.DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const i0.VerificationMeta _idMeta = const i0.VerificationMeta('id');
  @override
  late final i0.GeneratedColumn<String> id = i0.GeneratedColumn<String>(
    'id',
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
  static const i0.VerificationMeta _partsMeta = const i0.VerificationMeta(
    'parts',
  );
  @override
  late final i0.GeneratedColumn<String> parts = i0.GeneratedColumn<String>(
    'parts',
    aliasedName,
    false,
    type: i0.DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const i0.VerificationMeta _manifestJsonMeta =
      const i0.VerificationMeta('manifestJson');
  @override
  late final i0.GeneratedColumn<String> manifestJson =
      i0.GeneratedColumn<String>(
        'manifest_json',
        aliasedName,
        false,
        type: i0.DriftSqlType.string,
        requiredDuringInsert: true,
      );
  static const i0.VerificationMeta _packageDirMeta = const i0.VerificationMeta(
    'packageDir',
  );
  @override
  late final i0.GeneratedColumn<String> packageDir = i0.GeneratedColumn<String>(
    'package_dir',
    aliasedName,
    true,
    type: i0.DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const i0.VerificationMeta _packageSha256Meta =
      const i0.VerificationMeta('packageSha256');
  @override
  late final i0.GeneratedColumn<String> packageSha256 =
      i0.GeneratedColumn<String>(
        'package_sha256',
        aliasedName,
        false,
        type: i0.DriftSqlType.string,
        requiredDuringInsert: true,
      );
  static const i0.VerificationMeta _sizeMeta = const i0.VerificationMeta(
    'size',
  );
  @override
  late final i0.GeneratedColumn<int> size = i0.GeneratedColumn<int>(
    'size',
    aliasedName,
    false,
    type: i0.DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const i0.VerificationMeta _originMeta = const i0.VerificationMeta(
    'origin',
  );
  @override
  late final i0.GeneratedColumn<String> origin = i0.GeneratedColumn<String>(
    'origin',
    aliasedName,
    false,
    check: () => origin.isIn(i2.SkinOriginValues.values),
    type: i0.DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const i0.VerificationMeta _repoUrlMeta = const i0.VerificationMeta(
    'repoUrl',
  );
  @override
  late final i0.GeneratedColumn<String> repoUrl = i0.GeneratedColumn<String>(
    'repo_url',
    aliasedName,
    true,
    type: i0.DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const i0.VerificationMeta _installedAtMeta = const i0.VerificationMeta(
    'installedAt',
  );
  @override
  late final i0.GeneratedColumn<int> installedAt = i0.GeneratedColumn<int>(
    'installed_at',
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
  static const i0.VerificationMeta _removedAtMeta = const i0.VerificationMeta(
    'removedAt',
  );
  @override
  late final i0.GeneratedColumn<int> removedAt = i0.GeneratedColumn<int>(
    'removed_at',
    aliasedName,
    true,
    type: i0.DriftSqlType.int,
    requiredDuringInsert: false,
  );
  @override
  List<i0.GeneratedColumn> get $columns => [
    installId,
    id,
    version,
    parts,
    manifestJson,
    packageDir,
    packageSha256,
    size,
    origin,
    repoUrl,
    installedAt,
    updatedAt,
    removedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'skins';
  @override
  i0.VerificationContext validateIntegrity(
    i0.Insertable<i1.SkinRow> instance, {
    bool isInserting = false,
  }) {
    final context = i0.VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('install_id')) {
      context.handle(
        _installIdMeta,
        installId.isAcceptableOrUnknown(data['install_id']!, _installIdMeta),
      );
    } else if (isInserting) {
      context.missing(_installIdMeta);
    }
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('version')) {
      context.handle(
        _versionMeta,
        version.isAcceptableOrUnknown(data['version']!, _versionMeta),
      );
    } else if (isInserting) {
      context.missing(_versionMeta);
    }
    if (data.containsKey('parts')) {
      context.handle(
        _partsMeta,
        parts.isAcceptableOrUnknown(data['parts']!, _partsMeta),
      );
    } else if (isInserting) {
      context.missing(_partsMeta);
    }
    if (data.containsKey('manifest_json')) {
      context.handle(
        _manifestJsonMeta,
        manifestJson.isAcceptableOrUnknown(
          data['manifest_json']!,
          _manifestJsonMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_manifestJsonMeta);
    }
    if (data.containsKey('package_dir')) {
      context.handle(
        _packageDirMeta,
        packageDir.isAcceptableOrUnknown(data['package_dir']!, _packageDirMeta),
      );
    }
    if (data.containsKey('package_sha256')) {
      context.handle(
        _packageSha256Meta,
        packageSha256.isAcceptableOrUnknown(
          data['package_sha256']!,
          _packageSha256Meta,
        ),
      );
    } else if (isInserting) {
      context.missing(_packageSha256Meta);
    }
    if (data.containsKey('size')) {
      context.handle(
        _sizeMeta,
        size.isAcceptableOrUnknown(data['size']!, _sizeMeta),
      );
    } else if (isInserting) {
      context.missing(_sizeMeta);
    }
    if (data.containsKey('origin')) {
      context.handle(
        _originMeta,
        origin.isAcceptableOrUnknown(data['origin']!, _originMeta),
      );
    } else if (isInserting) {
      context.missing(_originMeta);
    }
    if (data.containsKey('repo_url')) {
      context.handle(
        _repoUrlMeta,
        repoUrl.isAcceptableOrUnknown(data['repo_url']!, _repoUrlMeta),
      );
    }
    if (data.containsKey('installed_at')) {
      context.handle(
        _installedAtMeta,
        installedAt.isAcceptableOrUnknown(
          data['installed_at']!,
          _installedAtMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_installedAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('removed_at')) {
      context.handle(
        _removedAtMeta,
        removedAt.isAcceptableOrUnknown(data['removed_at']!, _removedAtMeta),
      );
    }
    return context;
  }

  @override
  Set<i0.GeneratedColumn> get $primaryKey => {installId};
  @override
  i1.SkinRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return i1.SkinRow(
      installId: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.string,
        data['${effectivePrefix}install_id'],
      )!,
      id: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      version: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.int,
        data['${effectivePrefix}version'],
      )!,
      parts: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.string,
        data['${effectivePrefix}parts'],
      )!,
      manifestJson: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.string,
        data['${effectivePrefix}manifest_json'],
      )!,
      packageDir: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.string,
        data['${effectivePrefix}package_dir'],
      ),
      packageSha256: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.string,
        data['${effectivePrefix}package_sha256'],
      )!,
      size: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.int,
        data['${effectivePrefix}size'],
      )!,
      origin: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.string,
        data['${effectivePrefix}origin'],
      )!,
      repoUrl: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.string,
        data['${effectivePrefix}repo_url'],
      ),
      installedAt: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.int,
        data['${effectivePrefix}installed_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
      removedAt: attachedDatabase.typeMapping.read(
        i0.DriftSqlType.int,
        data['${effectivePrefix}removed_at'],
      ),
    );
  }

  @override
  $SkinsTable createAlias(String alias) {
    return $SkinsTable(attachedDatabase, alias);
  }
}

class SkinRow extends i0.DataClass implements i0.Insertable<i1.SkinRow> {
  final String installId;

  /// Skin identifier from `skin.json` (`^[a-z0-9][a-z0-9_-]{0,63}$`).
  final String id;
  final int version;

  /// JSON array of part names (for example `["seekbar"]`).
  final String parts;

  /// The original `skin.json` text (at most 256 KiB), parsed on read; unknown
  /// fields survive in it.
  final String manifestJson;

  /// Folder of the package under `skins/<install_id>/` (`v<version>-<epochMs>`).
  /// Null for a tombstone and for a row waiting for its package to be restored.
  final String? packageDir;

  /// Lower-case hex SHA-256 of the skin zip.
  final String packageSha256;

  /// Size of the skin zip in bytes.
  final int size;
  final String origin;

  /// Canonical repository address, set exactly when `origin = 'repo'`.
  final String? repoUrl;
  final int installedAt;

  /// Epoch ms of the last package switch or removal; strictly increases.
  final int updatedAt;

  /// Tombstone time; null while the skin is installed.
  final int? removedAt;
  const SkinRow({
    required this.installId,
    required this.id,
    required this.version,
    required this.parts,
    required this.manifestJson,
    this.packageDir,
    required this.packageSha256,
    required this.size,
    required this.origin,
    this.repoUrl,
    required this.installedAt,
    required this.updatedAt,
    this.removedAt,
  });
  @override
  Map<String, i0.Expression> toColumns(bool nullToAbsent) {
    final map = <String, i0.Expression>{};
    map['install_id'] = i0.Variable<String>(installId);
    map['id'] = i0.Variable<String>(id);
    map['version'] = i0.Variable<int>(version);
    map['parts'] = i0.Variable<String>(parts);
    map['manifest_json'] = i0.Variable<String>(manifestJson);
    if (!nullToAbsent || packageDir != null) {
      map['package_dir'] = i0.Variable<String>(packageDir);
    }
    map['package_sha256'] = i0.Variable<String>(packageSha256);
    map['size'] = i0.Variable<int>(size);
    map['origin'] = i0.Variable<String>(origin);
    if (!nullToAbsent || repoUrl != null) {
      map['repo_url'] = i0.Variable<String>(repoUrl);
    }
    map['installed_at'] = i0.Variable<int>(installedAt);
    map['updated_at'] = i0.Variable<int>(updatedAt);
    if (!nullToAbsent || removedAt != null) {
      map['removed_at'] = i0.Variable<int>(removedAt);
    }
    return map;
  }

  i1.SkinsCompanion toCompanion(bool nullToAbsent) {
    return i1.SkinsCompanion(
      installId: i0.Value(installId),
      id: i0.Value(id),
      version: i0.Value(version),
      parts: i0.Value(parts),
      manifestJson: i0.Value(manifestJson),
      packageDir: packageDir == null && nullToAbsent
          ? const i0.Value.absent()
          : i0.Value(packageDir),
      packageSha256: i0.Value(packageSha256),
      size: i0.Value(size),
      origin: i0.Value(origin),
      repoUrl: repoUrl == null && nullToAbsent
          ? const i0.Value.absent()
          : i0.Value(repoUrl),
      installedAt: i0.Value(installedAt),
      updatedAt: i0.Value(updatedAt),
      removedAt: removedAt == null && nullToAbsent
          ? const i0.Value.absent()
          : i0.Value(removedAt),
    );
  }

  factory SkinRow.fromJson(
    Map<String, dynamic> json, {
    i0.ValueSerializer? serializer,
  }) {
    serializer ??= i0.driftRuntimeOptions.defaultSerializer;
    return SkinRow(
      installId: serializer.fromJson<String>(json['installId']),
      id: serializer.fromJson<String>(json['id']),
      version: serializer.fromJson<int>(json['version']),
      parts: serializer.fromJson<String>(json['parts']),
      manifestJson: serializer.fromJson<String>(json['manifestJson']),
      packageDir: serializer.fromJson<String?>(json['packageDir']),
      packageSha256: serializer.fromJson<String>(json['packageSha256']),
      size: serializer.fromJson<int>(json['size']),
      origin: serializer.fromJson<String>(json['origin']),
      repoUrl: serializer.fromJson<String?>(json['repoUrl']),
      installedAt: serializer.fromJson<int>(json['installedAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
      removedAt: serializer.fromJson<int?>(json['removedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({i0.ValueSerializer? serializer}) {
    serializer ??= i0.driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'installId': serializer.toJson<String>(installId),
      'id': serializer.toJson<String>(id),
      'version': serializer.toJson<int>(version),
      'parts': serializer.toJson<String>(parts),
      'manifestJson': serializer.toJson<String>(manifestJson),
      'packageDir': serializer.toJson<String?>(packageDir),
      'packageSha256': serializer.toJson<String>(packageSha256),
      'size': serializer.toJson<int>(size),
      'origin': serializer.toJson<String>(origin),
      'repoUrl': serializer.toJson<String?>(repoUrl),
      'installedAt': serializer.toJson<int>(installedAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
      'removedAt': serializer.toJson<int?>(removedAt),
    };
  }

  i1.SkinRow copyWith({
    String? installId,
    String? id,
    int? version,
    String? parts,
    String? manifestJson,
    i0.Value<String?> packageDir = const i0.Value.absent(),
    String? packageSha256,
    int? size,
    String? origin,
    i0.Value<String?> repoUrl = const i0.Value.absent(),
    int? installedAt,
    int? updatedAt,
    i0.Value<int?> removedAt = const i0.Value.absent(),
  }) => i1.SkinRow(
    installId: installId ?? this.installId,
    id: id ?? this.id,
    version: version ?? this.version,
    parts: parts ?? this.parts,
    manifestJson: manifestJson ?? this.manifestJson,
    packageDir: packageDir.present ? packageDir.value : this.packageDir,
    packageSha256: packageSha256 ?? this.packageSha256,
    size: size ?? this.size,
    origin: origin ?? this.origin,
    repoUrl: repoUrl.present ? repoUrl.value : this.repoUrl,
    installedAt: installedAt ?? this.installedAt,
    updatedAt: updatedAt ?? this.updatedAt,
    removedAt: removedAt.present ? removedAt.value : this.removedAt,
  );
  SkinRow copyWithCompanion(i1.SkinsCompanion data) {
    return SkinRow(
      installId: data.installId.present ? data.installId.value : this.installId,
      id: data.id.present ? data.id.value : this.id,
      version: data.version.present ? data.version.value : this.version,
      parts: data.parts.present ? data.parts.value : this.parts,
      manifestJson: data.manifestJson.present
          ? data.manifestJson.value
          : this.manifestJson,
      packageDir: data.packageDir.present
          ? data.packageDir.value
          : this.packageDir,
      packageSha256: data.packageSha256.present
          ? data.packageSha256.value
          : this.packageSha256,
      size: data.size.present ? data.size.value : this.size,
      origin: data.origin.present ? data.origin.value : this.origin,
      repoUrl: data.repoUrl.present ? data.repoUrl.value : this.repoUrl,
      installedAt: data.installedAt.present
          ? data.installedAt.value
          : this.installedAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      removedAt: data.removedAt.present ? data.removedAt.value : this.removedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SkinRow(')
          ..write('installId: $installId, ')
          ..write('id: $id, ')
          ..write('version: $version, ')
          ..write('parts: $parts, ')
          ..write('manifestJson: $manifestJson, ')
          ..write('packageDir: $packageDir, ')
          ..write('packageSha256: $packageSha256, ')
          ..write('size: $size, ')
          ..write('origin: $origin, ')
          ..write('repoUrl: $repoUrl, ')
          ..write('installedAt: $installedAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('removedAt: $removedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    installId,
    id,
    version,
    parts,
    manifestJson,
    packageDir,
    packageSha256,
    size,
    origin,
    repoUrl,
    installedAt,
    updatedAt,
    removedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is i1.SkinRow &&
          other.installId == this.installId &&
          other.id == this.id &&
          other.version == this.version &&
          other.parts == this.parts &&
          other.manifestJson == this.manifestJson &&
          other.packageDir == this.packageDir &&
          other.packageSha256 == this.packageSha256 &&
          other.size == this.size &&
          other.origin == this.origin &&
          other.repoUrl == this.repoUrl &&
          other.installedAt == this.installedAt &&
          other.updatedAt == this.updatedAt &&
          other.removedAt == this.removedAt);
}

class SkinsCompanion extends i0.UpdateCompanion<i1.SkinRow> {
  final i0.Value<String> installId;
  final i0.Value<String> id;
  final i0.Value<int> version;
  final i0.Value<String> parts;
  final i0.Value<String> manifestJson;
  final i0.Value<String?> packageDir;
  final i0.Value<String> packageSha256;
  final i0.Value<int> size;
  final i0.Value<String> origin;
  final i0.Value<String?> repoUrl;
  final i0.Value<int> installedAt;
  final i0.Value<int> updatedAt;
  final i0.Value<int?> removedAt;
  final i0.Value<int> rowid;
  const SkinsCompanion({
    this.installId = const i0.Value.absent(),
    this.id = const i0.Value.absent(),
    this.version = const i0.Value.absent(),
    this.parts = const i0.Value.absent(),
    this.manifestJson = const i0.Value.absent(),
    this.packageDir = const i0.Value.absent(),
    this.packageSha256 = const i0.Value.absent(),
    this.size = const i0.Value.absent(),
    this.origin = const i0.Value.absent(),
    this.repoUrl = const i0.Value.absent(),
    this.installedAt = const i0.Value.absent(),
    this.updatedAt = const i0.Value.absent(),
    this.removedAt = const i0.Value.absent(),
    this.rowid = const i0.Value.absent(),
  });
  SkinsCompanion.insert({
    required String installId,
    required String id,
    required int version,
    required String parts,
    required String manifestJson,
    this.packageDir = const i0.Value.absent(),
    required String packageSha256,
    required int size,
    required String origin,
    this.repoUrl = const i0.Value.absent(),
    required int installedAt,
    required int updatedAt,
    this.removedAt = const i0.Value.absent(),
    this.rowid = const i0.Value.absent(),
  }) : installId = i0.Value(installId),
       id = i0.Value(id),
       version = i0.Value(version),
       parts = i0.Value(parts),
       manifestJson = i0.Value(manifestJson),
       packageSha256 = i0.Value(packageSha256),
       size = i0.Value(size),
       origin = i0.Value(origin),
       installedAt = i0.Value(installedAt),
       updatedAt = i0.Value(updatedAt);
  static i0.Insertable<i1.SkinRow> custom({
    i0.Expression<String>? installId,
    i0.Expression<String>? id,
    i0.Expression<int>? version,
    i0.Expression<String>? parts,
    i0.Expression<String>? manifestJson,
    i0.Expression<String>? packageDir,
    i0.Expression<String>? packageSha256,
    i0.Expression<int>? size,
    i0.Expression<String>? origin,
    i0.Expression<String>? repoUrl,
    i0.Expression<int>? installedAt,
    i0.Expression<int>? updatedAt,
    i0.Expression<int>? removedAt,
    i0.Expression<int>? rowid,
  }) {
    return i0.RawValuesInsertable({
      if (installId != null) 'install_id': installId,
      if (id != null) 'id': id,
      if (version != null) 'version': version,
      if (parts != null) 'parts': parts,
      if (manifestJson != null) 'manifest_json': manifestJson,
      if (packageDir != null) 'package_dir': packageDir,
      if (packageSha256 != null) 'package_sha256': packageSha256,
      if (size != null) 'size': size,
      if (origin != null) 'origin': origin,
      if (repoUrl != null) 'repo_url': repoUrl,
      if (installedAt != null) 'installed_at': installedAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (removedAt != null) 'removed_at': removedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  i1.SkinsCompanion copyWith({
    i0.Value<String>? installId,
    i0.Value<String>? id,
    i0.Value<int>? version,
    i0.Value<String>? parts,
    i0.Value<String>? manifestJson,
    i0.Value<String?>? packageDir,
    i0.Value<String>? packageSha256,
    i0.Value<int>? size,
    i0.Value<String>? origin,
    i0.Value<String?>? repoUrl,
    i0.Value<int>? installedAt,
    i0.Value<int>? updatedAt,
    i0.Value<int?>? removedAt,
    i0.Value<int>? rowid,
  }) {
    return i1.SkinsCompanion(
      installId: installId ?? this.installId,
      id: id ?? this.id,
      version: version ?? this.version,
      parts: parts ?? this.parts,
      manifestJson: manifestJson ?? this.manifestJson,
      packageDir: packageDir ?? this.packageDir,
      packageSha256: packageSha256 ?? this.packageSha256,
      size: size ?? this.size,
      origin: origin ?? this.origin,
      repoUrl: repoUrl ?? this.repoUrl,
      installedAt: installedAt ?? this.installedAt,
      updatedAt: updatedAt ?? this.updatedAt,
      removedAt: removedAt ?? this.removedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, i0.Expression> toColumns(bool nullToAbsent) {
    final map = <String, i0.Expression>{};
    if (installId.present) {
      map['install_id'] = i0.Variable<String>(installId.value);
    }
    if (id.present) {
      map['id'] = i0.Variable<String>(id.value);
    }
    if (version.present) {
      map['version'] = i0.Variable<int>(version.value);
    }
    if (parts.present) {
      map['parts'] = i0.Variable<String>(parts.value);
    }
    if (manifestJson.present) {
      map['manifest_json'] = i0.Variable<String>(manifestJson.value);
    }
    if (packageDir.present) {
      map['package_dir'] = i0.Variable<String>(packageDir.value);
    }
    if (packageSha256.present) {
      map['package_sha256'] = i0.Variable<String>(packageSha256.value);
    }
    if (size.present) {
      map['size'] = i0.Variable<int>(size.value);
    }
    if (origin.present) {
      map['origin'] = i0.Variable<String>(origin.value);
    }
    if (repoUrl.present) {
      map['repo_url'] = i0.Variable<String>(repoUrl.value);
    }
    if (installedAt.present) {
      map['installed_at'] = i0.Variable<int>(installedAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = i0.Variable<int>(updatedAt.value);
    }
    if (removedAt.present) {
      map['removed_at'] = i0.Variable<int>(removedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = i0.Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SkinsCompanion(')
          ..write('installId: $installId, ')
          ..write('id: $id, ')
          ..write('version: $version, ')
          ..write('parts: $parts, ')
          ..write('manifestJson: $manifestJson, ')
          ..write('packageDir: $packageDir, ')
          ..write('packageSha256: $packageSha256, ')
          ..write('size: $size, ')
          ..write('origin: $origin, ')
          ..write('repoUrl: $repoUrl, ')
          ..write('installedAt: $installedAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('removedAt: $removedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}
