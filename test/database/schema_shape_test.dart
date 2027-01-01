import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';

import 'support/test_db.dart';

/// Every foreign key of the database: table, column, parent, on_delete.
const _allForeignKeys = '''
  SELECT m.name AS tbl, f."from" AS col, f."table" AS parent, f.on_delete AS action
  FROM sqlite_master AS m, pragma_foreign_key_list(m.name) AS f
  WHERE m.type = 'table'
''';

void main() {
  late AppDatabase db;
  setUp(() => db = openTestDb());
  tearDown(() => db.close());

  Future<List<Map<String, Object?>>> rows(String sql) async =>
      (await db.customSelect(sql).get()).map((r) => r.data).toList();

  Future<Set<String>> names(String type) async => {
    for (final r in await rows(
      "SELECT name FROM sqlite_master WHERE type = '$type'",
    ))
      r['name']! as String,
  };

  test('a fresh database has the coded tables', () async {
    expect(
      await names('table'),
      containsAll({
        'extension_schema',
        'sources',
        'source_mounts',
        'excluded_folders',
        'tracks',
        'track_details',
        'track_edits',
        'play_log',
        'play_stats',
        'play_stats_ctl',
        'playlists',
        'playlist_entries',
        'saved_items',
        'saved_item_tracks',
        'track_artists',
        'track_lyrics_choices',
        'lyrics_pins',
        'lyrics_rejects',
        'online_lyrics',
        'lyrics_readings',
        'track_reading_prefs',
        'lyrics_translations',
        'track_translation_prefs',
        'queue_entries',
        'song_speeds',
        'cover_colors',
        'plugin_repos',
        'plugins',
        'plugin_data',
        'ai_skills',
        'ai_store_skills',
        'restore_pending',
        'play_matches',
        'skins',
      }),
    );
  });

  test('play stats triggers and indexes exist', () async {
    expect(
      await names('trigger'),
      containsAll({
        'play_log_stats_insert',
        'play_log_stats_update',
        'play_log_stats_delete',
      }),
    );
    expect(
      await names('index'),
      containsAll({
        'play_log_track_played',
        'play_log_played_at',
        'play_stats_last',
      }),
    );
  });

  test('track_search and its three triggers exist', () async {
    expect(await names('table'), contains('track_search'));
    expect(
      await names('trigger'),
      containsAll({
        'tracks_search_insert',
        'tracks_search_delete',
        'tracks_search_update',
      }),
    );
  });

  test('the update trigger WHEN mentions every indexed column', () async {
    final ftsCols = (await rows(
      "SELECT name FROM pragma_table_info('track_search')",
    )).map((r) => r['name']! as String).toList();
    expect(ftsCols, hasLength(6));
    final sql =
        (await rows(
              "SELECT sql FROM sqlite_master WHERE name = 'tracks_search_update'",
            )).single['sql']!
            as String;
    final when = sql.substring(sql.indexOf('WHEN'), sql.indexOf('BEGIN'));
    for (final c in ftsCols) {
      expect(when, contains('old.$c IS NOT new.$c'), reason: c);
    }
  });

  test('tracks has exactly its coded indexes', () async {
    final onTracks = [
      for (final r in await rows(
        "SELECT name FROM sqlite_master WHERE type = 'index' "
        "AND tbl_name = 'tracks' AND name NOT LIKE 'sqlite\\_%' ESCAPE '\\'",
      ))
        r['name']! as String,
    ]..sort();
    expect(onTracks, [
      'tracks_added_at',
      'tracks_album_base_title',
      'tracks_album_key',
      'tracks_cover_version',
      'tracks_excluded',
      'tracks_language',
      'tracks_name_key',
      'tracks_online_library',
      'tracks_status',
      'tracks_visible',
    ]);
  });

  test('only track_genres is WITHOUT ROWID', () async {
    final sql = {
      for (final r in await rows(
        "SELECT name, sql FROM sqlite_master WHERE name LIKE 'track\\_%' "
        "ESCAPE '\\' AND type = 'table'",
      ))
        r['name']! as String: (r['sql']! as String).toUpperCase(),
    };
    expect(sql['track_genres'], endsWith('WITHOUT ROWID'));
    expect(sql['track_artists'], isNot(contains('WITHOUT ROWID')));
    expect(sql['track_composers'], isNot(contains('WITHOUT ROWID')));
    expect(sql['track_album_artists'], isNot(contains('WITHOUT ROWID')));
  });

  test('named indexes exist', () async {
    expect(
      await names('index'),
      containsAll({
        'source_mounts_root',
        'excluded_folders_source',
        'tracks_status',
        'lyrics_readings_lookup',
        'lyrics_translations_lookup',
        'tracks_added_at',
        'tracks_album_key',
        'tracks_language',
        'tracks_cover_version',
        'tracks_name_key',
        'tracks_visible',
        'tracks_online_library',
        'tracks_excluded',
        'track_artists_track',
        'track_composers_track',
        'track_album_artists_track',
        'track_genres_track',
        'queue_entries_track',
        'queue_entries_order',
        'queue_entries_shuffle',
        'playlists_favorites_unique',
        'playlists_mood_name_unique',
        'playlists_origin_unique',
        'playlists_origin_source',
        'playlist_entries_order',
        'playlist_entries_track',
        'saved_items_lookup',
        'saved_item_tracks_track',
        'plugins_repo_entry',
        'skins_repo_entry',
        'restore_pending_key',
        'restore_pending_track',
        'play_matches_track',
      }),
    );
  });

  test('plugin_data references plugins with RESTRICT', () async {
    final fk = (await rows(_allForeignKeys))
        .singleWhere((r) => r['tbl'] == 'plugin_data');
    expect(fk['col'], 'install_id');
    expect(fk['parent'], 'plugins');
    expect(fk['action'], 'RESTRICT');
  });

  test('plugins, plugin_repos and skins reference nothing', () async {
    final fks = await rows(_allForeignKeys);
    expect(fks.where((r) => r['tbl'] == 'plugins'), isEmpty);
    expect(fks.where((r) => r['tbl'] == 'plugin_repos'), isEmpty);
    expect(fks.where((r) => r['tbl'] == 'skins'), isEmpty);
    expect(fks.where((r) => r['tbl'] == 'track_edits'), isEmpty);
  });

  test('every foreign key into tracks is RESTRICT', () async {
    final into = (await rows(_allForeignKeys))
        .where((r) => r['parent'] == 'tracks');
    expect(into, isNotEmpty);
    expect(into.map((r) => r['action']), everyElement('RESTRICT'));
  });

  test('mounts and excluded folders cascade from sources', () async {
    final fks = await rows(_allForeignKeys);
    for (final t in ['source_mounts', 'excluded_folders']) {
      final fk = fks.singleWhere((r) => r['tbl'] == t);
      expect(fk['parent'], 'sources');
      expect(fk['action'], 'CASCADE');
    }
  });

  test('collection foreign keys have the documented actions', () async {
    final fks = await rows(_allForeignKeys);
    String action(String tbl, String col) =>
        fks.singleWhere((r) => r['tbl'] == tbl && r['col'] == col)['action']!
            as String;
    expect(action('playlist_entries', 'playlist_id'), 'CASCADE');
    expect(action('playlist_entries', 'track_id'), 'RESTRICT');
    expect(action('playlists', 'origin_source_id'), 'RESTRICT');
    expect(action('saved_items', 'source_id'), 'RESTRICT');
    expect(action('saved_item_tracks', 'saved_item_id'), 'CASCADE');
    expect(action('saved_item_tracks', 'track_id'), 'RESTRICT');
  });

  test('every track_id column has a foreign key into tracks', () async {
    final cols = await rows('''
      SELECT m.name AS tbl, c.name AS col
      FROM sqlite_master AS m, pragma_table_info(m.name) AS c
      WHERE m.type = 'table' AND (c.name = 'track_id' OR c.name LIKE '%\\_track\\_id' ESCAPE '\\')
    ''');
    final fks = await rows(_allForeignKeys);
    expect(cols, isNotEmpty);
    for (final c in cols) {
      expect(
        fks.any(
          (f) =>
              f['tbl'] == c['tbl'] &&
              f['col'] == c['col'] &&
              f['parent'] == 'tracks',
        ),
        isTrue,
        reason: '${c['tbl']}.${c['col']} has no FK into tracks',
      );
    }
  });

  test(
    'every foreign key column leads an index or is the integer key',
    () async {
      for (final fk in await rows(_allForeignKeys)) {
        final tbl = fk['tbl']! as String;
        final col = fk['col']! as String;
        final indexed = await rows('''
        SELECT 1 FROM pragma_index_list('$tbl') AS i
        WHERE i.partial = 0 AND (SELECT name FROM pragma_index_info(i.name) WHERE seqno = 0) = '$col'
      ''');
        final pk = await rows('''
        SELECT 1 FROM pragma_table_info('$tbl')
        WHERE name = '$col' AND pk = 1 AND type = 'INTEGER'
          AND (SELECT count(*) FROM pragma_table_info('$tbl') WHERE pk > 0) = 1
      ''');
        expect(
          indexed.isNotEmpty || pk.isNotEmpty,
          isTrue,
          reason: '$tbl.$col is not indexed',
        );
      }
    },
  );

  test(
    'library membership: columns, defaults, triggers and partial indexes',
    () async {
      final cols = {
        for (final r in await rows(
          "SELECT name, dflt_value, \"notnull\" AS nn FROM pragma_table_info('tracks')",
        ))
          r['name']! as String: r,
      };
      expect(cols['in_library']!['dflt_value'], '0');
      expect(cols['in_library']!['nn'], 1);
      expect(cols['excluded_at']!['nn'], 0);
      expect(cols['lib']!['dflt_value'], '1');
      expect(cols['lib']!['nn'], 1);
      // A plain column: a generated one is never used as a covering index.
      final hidden = await rows(
        "SELECT name FROM pragma_table_xinfo('tracks') WHERE hidden <> 0",
      );
      expect(hidden, isEmpty);

      expect(
        await names('trigger'),
        containsAll({
          'tracks_lib_insert',
          'tracks_lib_update',
          'playlist_entries_library_insert',
          'playlist_entries_library_revive',
        }),
      );
      final index = {
        for (final r in await rows(
          "SELECT name, sql FROM sqlite_master WHERE name IN ('tracks_visible', 'tracks_excluded')",
        ))
          r['name']! as String: r['sql']! as String,
      };
      expect(index['tracks_visible'], endsWith('WHERE lib = 1'));
      expect(
        index['tracks_excluded'],
        endsWith('WHERE excluded_at IS NOT NULL'),
      );
    },
  );

  test('the update trigger of lib watches lib too, so a hand write heals', () async {
    final sql =
        (await rows(
              "SELECT sql FROM sqlite_master WHERE name = 'tracks_lib_update'",
            )).single['sql']!
            as String;
    final header = sql.substring(0, sql.indexOf(' ON tracks'));
    expect(
      header,
      contains('UPDATE OF status, dup_hidden, excluded_at, in_library, lib'),
    );
  });
}
