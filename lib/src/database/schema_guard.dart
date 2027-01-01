import 'package:drift/drift.dart';

/// Start of the message [verifyDevSchema] throws; callers recognise it by text.
const String oldSchemaMessage = 'hilody.db schema does not match this build';

/// Start of the message thrown when opening a database created by a newer
/// Hilody build (`user_version > schemaVersion`). Must not match
/// [oldSchemaMessage] so old-schema recovery never moves a newer database aside.
const String newerSchemaMessage =
    'database from a newer Hilody build cannot be opened by this version';

/// Start of the message thrown when a database fails migration baseline
/// preflight (incompatible schema shape before migrating). Must not match
/// [oldSchemaMessage] so old-schema recovery never moves the database aside.
const String incompatibleMigrationBaselineMessage =
    'database schema does not match the supported migration baseline';

/// Objects introduced in schema v2; allowed to be absent or already present
/// with the exact reference shape when resuming an interrupted upgrade from
/// before v2.
const Set<String> _v2SchemaObjects = {'table:skins', 'index:skins_repo_entry'};

/// Objects introduced in schema v3; allowed to be absent or already present
/// with the exact reference shape when resuming an interrupted upgrade from
/// before v3.
const Set<String> _v3SchemaObjects = {
  'table:saved_item_tracks',
  'index:saved_item_tracks_track',
};

/// New objects introduced in schema v5; allowed to be absent or already
/// present with the exact reference shape when resuming an interrupted upgrade
/// from before v5.
const Set<String> _v5SchemaObjects = {
  'table:lyrics_readings',
  'index:lyrics_readings_lookup',
  'table:track_reading_prefs',
};

/// v5 and v6 definitions of the tables changed in schema v7.
const Map<String, SchemaObject> _v7AlteredBaselineObjects = {
  'table:lyrics_readings': (
    table: 'lyrics_readings',
    sql:
        'CREATE TABLE "lyrics_readings" ("content_hash" TEXT NOT NULL, '
        '"source" TEXT NOT NULL, "language" TEXT NOT NULL '
        'CHECK(LENGTH("language") BETWEEN 2 AND 7), "lines_json" TEXT NOT '
        'NULL CHECK(LENGTH("lines_json") <= 2097152), "engine_version" TEXT '
        'NULL, "dict_version" TEXT NULL, "plugin_version" TEXT NULL, '
        '"updated_at" INTEGER NOT NULL, PRIMARY KEY ("content_hash", '
        '"source", "language"))',
  ),
  'table:track_reading_prefs': (
    table: 'track_reading_prefs',
    sql:
        'CREATE TABLE "track_reading_prefs" ("track_id" INTEGER NOT NULL '
        'REFERENCES tracks (id) ON DELETE RESTRICT, "enabled" INTEGER NULL '
        'CHECK ("enabled" IN (0, 1)), "style" TEXT NULL, "source" TEXT NULL '
        'CHECK("source" IN (\'auto\', \'onDeviceOnly\', \'aiPlugin\')), '
        '"updated_at" INTEGER NOT NULL, PRIMARY KEY ("track_id"))',
  ),
};

/// Pre-v5 normalized table definitions for tables recreated in schema v5.
/// When migrating from before v5, each table must match either its pre-v5
/// baseline shape or (when resuming an interrupted upgrade) the v5 reference.
const Map<String, SchemaObject> _v5AlteredBaselineObjects = {
  'table:lyrics_pins': (
    table: 'lyrics_pins',
    sql:
        'CREATE TABLE "lyrics_pins" ('
        '"track_id" INTEGER NOT NULL REFERENCES tracks (id) ON DELETE RESTRICT, '
        '"uid" TEXT NOT NULL UNIQUE, '
        '"provider_id" TEXT NOT NULL, '
        '"provider_name" TEXT NOT NULL, '
        '"remote_id" TEXT NOT NULL, '
        '"synced_text" TEXT NULL, '
        '"plain_text" TEXT NULL, '
        '"instrumental" INTEGER NOT NULL DEFAULT 0 CHECK ("instrumental" IN (0, 1)), '
        '"remote_duration_ms" INTEGER NULL, '
        '"pinned_at" INTEGER NOT NULL, '
        '"updated_at" INTEGER NOT NULL, '
        'PRIMARY KEY ("track_id"), '
        'CONSTRAINT lyrics_pins_body CHECK (synced_text IS NOT NULL OR plain_text IS NOT NULL OR instrumental = 1))',
  ),
  'table:online_lyrics': (
    table: 'online_lyrics',
    sql:
        'CREATE TABLE "online_lyrics" ('
        '"cache_key" TEXT NOT NULL, '
        '"provider_id" TEXT NOT NULL, '
        '"status" TEXT NOT NULL CHECK("status" IN (\'found\', \'not_found\')), '
        '"remote_id" TEXT NULL, '
        '"synced_text" TEXT NULL, '
        '"plain_text" TEXT NULL, '
        '"instrumental" INTEGER NOT NULL DEFAULT 0 CHECK ("instrumental" IN (0, 1)), '
        '"remote_duration_ms" INTEGER NULL, '
        '"fetched_at" INTEGER NOT NULL, '
        'PRIMARY KEY ("cache_key", "provider_id"), '
        'CONSTRAINT online_lyrics_status_columns CHECK ((status = \'found\' AND remote_id IS NOT NULL AND (synced_text IS NOT NULL OR plain_text IS NOT NULL OR instrumental = 1)) OR (status = \'not_found\' AND remote_id IS NULL AND synced_text IS NULL AND plain_text IS NULL AND instrumental = 0)))',
  ),
};

/// Objects introduced in schema v6; allowed to be absent or already present
/// with the exact reference shape when resuming an interrupted upgrade from
/// before v6.
const Set<String> _v6SchemaObjects = {'table:track_edits'};

/// Objects introduced in schema v8; allowed to be absent or already present
/// with the exact reference shape when resuming an interrupted upgrade from
/// before v8.
const Set<String> _v8SchemaObjects = {'table:ai_skills'};

/// Objects introduced in schema v9; allowed to be absent or already present
/// with the exact reference shape when resuming an interrupted upgrade from
/// before v9.
const Set<String> _v9SchemaObjects = {'table:ai_store_skills'};

/// Objects introduced in schema v10; allowed to be absent or already present
/// with the exact reference shape when resuming an interrupted upgrade from
/// before v10.
const Set<String> _v10SchemaObjects = {
  'table:restore_pending',
  'index:restore_pending_key',
  'index:restore_pending_track',
};

/// Objects introduced in schema v12; allowed to be absent or already present
/// with the exact reference shape when resuming an interrupted upgrade from
/// before v12.
const Set<String> _v12SchemaObjects = {
  'table:play_matches',
  'index:play_matches_track',
};

/// Definition of `plugins` before schema v11 dropped `consented_hosts_json`;
/// the same text from v1 to v10.
const Map<String, SchemaObject> _v11AlteredBaselineObjects = {
  'table:plugins': (
    table: 'plugins',
    sql:
        'CREATE TABLE "plugins" ("install_id" TEXT NOT NULL, "kind" TEXT NOT '
        'NULL, "name" TEXT NOT NULL, "author" TEXT NULL, "version" INTEGER '
        'NOT NULL, "api_version" INTEGER NOT NULL, "manifest_json" TEXT NOT '
        'NULL, "package_dir" TEXT NULL, "package_sha256" TEXT NOT NULL, '
        '"origin" TEXT NOT NULL CHECK("origin" IN (\'repo\', \'file\', \'link\')), '
        '"repo_url" TEXT NULL, "repo_slug" TEXT NULL, "origin_label" TEXT '
        'NULL, "consented_hosts_json" TEXT NOT NULL, "installed_at" INTEGER '
        'NOT NULL, "updated_at" INTEGER NOT NULL, "removed_at" INTEGER NULL, '
        'PRIMARY KEY ("install_id"), CONSTRAINT plugins_origin_repo CHECK '
        '((origin = \'repo\' AND repo_url IS NOT NULL AND repo_slug IS NOT '
        'NULL) OR (origin <> \'repo\' AND repo_url IS NULL AND repo_slug IS '
        'NULL)), CONSTRAINT plugins_origin_link CHECK (origin <> \'link\' OR '
        'origin_label IS NOT NULL))',
  ),
};

/// Verified migration plan returned by [preflightBaseline].
typedef MigrationPlan = ({
  List<({String name, SchemaObject expected})> missingIndexes,
  Map<String, SchemaObject> expectedObjects,
});

/// One schema object: its normalized SQL and the table it belongs to.
typedef SchemaObject = ({String sql, String table});

/// Tables, indexes and triggers of [db] as `type:name` -> [SchemaObject],
/// without SQLite internals and FTS5 shadow tables.
Future<Map<String, SchemaObject>> dumpSchema(DatabaseConnectionUser db) async {
  final rows = await db.customSelect('''
    SELECT type, name, tbl_name, sql FROM sqlite_master AS m
    WHERE name NOT LIKE 'sqlite\\_%' ESCAPE '\\'
      AND sql IS NOT NULL
      AND NOT EXISTS (
        SELECT 1 FROM sqlite_master AS v
        WHERE v.sql LIKE 'CREATE VIRTUAL TABLE%'
          AND m.name IN (v.name || '_data', v.name || '_idx',
                         v.name || '_content', v.name || '_docsize',
                         v.name || '_config')
      )
  ''').get();
  return {
    for (final r in rows)
      '${r.read<String>('type')}:${r.read<String>('name')}': (
        sql: r.read<String>('sql').replaceAll(RegExp(r'\s+'), ' ').trim(),
        table: r.read<String>('tbl_name'),
      ),
  };
}

/// Path of the main database file of [db]; empty when it lives in memory.
Future<String> databaseFilePath(DatabaseConnectionUser db) async {
  final rows = await db
      .customSelect("SELECT file FROM pragma_database_list WHERE name = 'main'")
      .get();
  return rows.isEmpty ? '' : (rows.first.read<String?>('file') ?? '');
}

/// Schema guard (runs in `beforeOpen` after `onCreate` / `onUpgrade`): fails
/// when the database file does not match the current reference schema (for
/// example an incompatible older dev file or a broken migration).
///
/// Compares every table, index and trigger of the reference schema (a fresh
/// in-memory database from [openReference]) with [db]. Tables that only [db]
/// has are ignored, with their own indexes and triggers: extension databases
/// add their tables to the same file. An index or trigger that only [db] has
/// on a table of the reference schema is reported as extra. In-memory
/// databases are skipped. Throws [StateError] naming the file and the
/// differing objects.
Future<void> verifyDevSchema(
  DatabaseConnectionUser db, {
  required GeneratedDatabase Function() openReference,
}) async {
  final path = await databaseFilePath(db);
  if (path.isEmpty) return;
  final reference = openReference();
  final Map<String, SchemaObject> expected;
  try {
    expected = await dumpSchema(reference);
  } finally {
    await reference.close();
  }
  final actual = await dumpSchema(db);
  const statsCtlKey = 'table:play_stats_ctl';
  final differing = [
    for (final e in expected.entries)
      if (actual[e.key] != e.value) e.key,
    for (final e in actual.entries)
      if (!e.key.startsWith('table:') &&
          !expected.containsKey(e.key) &&
          expected.containsKey('table:${e.value.table}'))
        'extra ${e.key}',
    if (actual[statsCtlKey] != null &&
        actual[statsCtlKey] == expected[statsCtlKey] &&
        !await _hasStatsSeed(db))
      'missing seed row of play_stats_ctl',
  ]..sort();
  if (differing.isEmpty) return;
  throw StateError(
    '$oldSchemaMessage; delete it '
    '(hilody.db, hilody.db-wal and hilody.db-shm together): $path. '
    'Differing schema objects: ${differing.join(', ')}',
  );
}

/// Opens a fresh reference database, dumps its schema, and closes it.
Future<Map<String, SchemaObject>> loadReferenceSchema(
  GeneratedDatabase Function() openReference,
) async {
  final reference = openReference();
  try {
    return await dumpSchema(reference);
  } finally {
    await reference.close();
  }
}

/// Checks a database at version [from] against the supported baseline before
/// migrating to [to]. Returns missing additive indexes from earlier versions
/// that can be repaired with `IF NOT EXISTS`, plus the expected reference
/// shapes of the objects introduced after [from]. Known partial objects from
/// an interrupted upgrade are permitted when their SQL and owner table match
/// the reference schema. Any other difference (including case-insensitive name
/// collisions across SQLite's shared table/view/index namespace) throws
/// [StateError] with [incompatibleMigrationBaselineMessage] before any DDL
/// runs or [to] is stamped.
Future<MigrationPlan> preflightBaseline(
  DatabaseConnectionUser db, {
  required int from,
  required int to,
  required GeneratedDatabase Function() openReference,
  Map<String, SchemaObject>? expectedSchema,
}) async {
  final expected = expectedSchema ?? await loadReferenceSchema(openReference);
  final actual = await dumpSchema(db);
  final laterObjects = <String>{
    if (from < 2) ..._v2SchemaObjects,
    if (from < 3) ..._v3SchemaObjects,
    if (from < 5) ..._v5SchemaObjects,
    if (from < 6) ..._v6SchemaObjects,
    if (from < 8) ..._v8SchemaObjects,
    if (from < 9) ..._v9SchemaObjects,
    if (from < 10) ..._v10SchemaObjects,
    if (from < 12) ..._v12SchemaObjects,
  };
  final alteredObjects = <String, SchemaObject>{
    if (from < 5) ..._v5AlteredBaselineObjects,
    if (from >= 5 && from < 7) ..._v7AlteredBaselineObjects,
    if (from < 11) ..._v11AlteredBaselineObjects,
  };
  final missingIndexes = <({String name, SchemaObject expected})>[];
  final incompatible = <String>[];

  for (final e in expected.entries) {
    if (laterObjects.contains(e.key)) {
      if (actual.containsKey(e.key) && actual[e.key] != e.value) {
        incompatible.add(e.key);
      }
      continue;
    }
    final baseline = alteredObjects[e.key];
    if (baseline != null) {
      final actualObj = actual[e.key];
      if (actualObj != e.value && actualObj != baseline) {
        incompatible.add(e.key);
      }
      continue;
    }
    if (actual[e.key] == e.value) continue;
    if (e.key.startsWith('index:') && !actual.containsKey(e.key)) {
      missingIndexes.add((
        name: e.key.substring('index:'.length),
        expected: e.value,
      ));
    } else {
      incompatible.add(e.key);
    }
  }
  for (final e in actual.entries) {
    if (!e.key.startsWith('table:') &&
        !expected.containsKey(e.key) &&
        expected.containsKey('table:${e.value.table}')) {
      incompatible.add('extra ${e.key}');
    }
  }
  // Reject case-insensitive name collisions across SQLite's shared
  // table/view/index namespace for every object this migration creates.
  final createdByLowerName = <String, String>{
    for (final key in laterObjects)
      key.substring(key.indexOf(':') + 1).toLowerCase(): key,
    for (final idx in missingIndexes)
      idx.name.toLowerCase(): 'index:${idx.name}',
  };
  final namespaceRows = await db.customSelect('''
    SELECT type, name FROM sqlite_master
    WHERE type IN ('table', 'view', 'index')
  ''').get();
  for (final r in namespaceRows) {
    final type = r.read<String>('type');
    final name = r.read<String>('name');
    final expectedKey = createdByLowerName[name.toLowerCase()];
    if (expectedKey == null) continue;
    final actualKey = '$type:$name';
    if (actualKey != expectedKey || !actual.containsKey(expectedKey)) {
      incompatible.add('collision $actualKey ($expectedKey)');
    }
  }
  const statsCtlKey = 'table:play_stats_ctl';
  if (actual[statsCtlKey] != null &&
      actual[statsCtlKey] == expected[statsCtlKey] &&
      !await _hasStatsSeed(db)) {
    incompatible.add('missing seed row of play_stats_ctl');
  }
  if (incompatible.isNotEmpty) {
    incompatible.sort();
    throw StateError(
      '$incompatibleMigrationBaselineMessage (v$from -> v$to). '
      'Incompatible schema objects: ${incompatible.join(', ')}',
    );
  }
  missingIndexes.sort((a, b) => a.name.compareTo(b.name));
  return (
    missingIndexes: missingIndexes,
    expectedObjects: {
      for (final key in laterObjects) key: expected[key]!,
      for (final key in alteredObjects.keys) key: expected[key]!,
      // Made again with its table in v7.
      if (from >= 5 && from < 7)
        'index:lyrics_readings_lookup':
            expected['index:lyrics_readings_lookup']!,
    },
  );
}

/// The stats triggers only run while `play_stats_ctl` has its row 1.
Future<bool> _hasStatsSeed(DatabaseConnectionUser db) async {
  final rows = await db
      .customSelect('SELECT 1 FROM play_stats_ctl WHERE id = 1')
      .get();
  return rows.isNotEmpty;
}
