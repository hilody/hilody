import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/library/data/library_overview_query.dart';
import 'package:hilody/src/library/data/search/ai_source_filter_query.dart';
import 'package:hilody/src/library/data/search/source_kind_where.dart';
import 'package:hilody/src/library/data/search/track_lookup_query.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';
import 'package:hilody/src/plugins/domain/package/manifest_parser.dart';

import '../../database/support/test_db.dart';
import '../../online/tracks/tracks_test_support.dart';
import '../../plugins/data/store_test_support.dart';

const _kinds = {'local', 'plugin'};

/// A library of device files and plugin songs only, where nothing but the
/// plugin's own `aiAccess` keeps a song from the AI.
void main() {
  late AppDatabase db;
  late PluginRows rows;
  late int local, open, closed;
  final openId = testInstallId(1);
  final closedId = testInstallId(2);

  Map<String, Object?> manifest(String name, {Object? aiAccess}) {
    final json = streamingWith(name: name, script: {'music.search': 's.js'});
    if (aiAccess != null) {
      (json['metadata']! as Map<String, Object?>)['aiAccess'] = aiAccess;
    }
    return json;
  }

  Future<int> song(int source, String locator) async {
    final id = await addTrack(db, source, locator: locator);
    await db.customStatement(
      'UPDATE tracks SET duration_ms = 1000 WHERE id = ?',
      [id],
    );
    return id;
  }

  setUp(() async {
    db = openTestDb();
    addTearDown(db.close);
    rows = PluginRows(db);
    Future<int> plugin(String id, Map<String, Object?> json) async {
      await installStreaming(
        rows,
        installId: id,
        source: PluginSource.repo('https://repo.example/$id.json', id),
        manifest: json,
      );
      return addSource(db, kind: 'plugin', root: id);
    }

    local = await song(await addSource(db), 'a');
    open = await song(await plugin(openId, manifest('Open')), 'b');
    closed = await song(
      await plugin(closedId, manifest('Closed', aiAccess: false)),
      'c',
    );
  });

  Future<void> expectClosedIsUnseen() async {
    final overview = await LibraryOverviewQuery(db, kinds: _kinds).read();
    expect((overview.songs, overview.totalDurationMs), (2, 2000));
    final seen = await TrackLookupQuery(
      db,
      kinds: _kinds,
    ).visibleOf([local, open, closed]);
    expect([for (final hit in seen.visible) hit.id.value], [local, open]);
    final filter = AiSourceFilterQuery(db, _kinds);
    expect(await filter.blockedOf([local, open, closed]), {closed});
    expect(await filter.anyBlocked(), isTrue);
    expect(await pluginsClosedToAi(db), {closedId});
  }

  test('a plugin closed to AI is unseen, installed or removed', () async {
    await expectClosedIsUnseen();
    await rows.remove(closedId);
    await expectClosedIsUnseen();
    // The app's own reads keep every song.
    expect((await LibraryOverviewQuery(db).read()).songs, 3);
  });

  test('a plugin source with no plugin row is unseen', () async {
    // What a restore leaves: the source and its songs, not the plugin.
    final restored = await song(
      await addSource(db, kind: 'plugin', root: testInstallId(3)),
      'd',
    );
    final overview = await LibraryOverviewQuery(db, kinds: _kinds).read();
    expect(overview.songs, 2);
    expect(await AiSourceFilterQuery(db, _kinds).blockedOf([open, restored]), {
      restored,
    });
  });

  test('a playlist counts the songs it keeps', () async {
    await db.customStatement(
      'INSERT INTO playlists (uid, name, kind, created_at, updated_at) '
      "VALUES ('p', 'P', 'normal', 0, 0)",
    );
    await db.customStatement(
      'INSERT INTO playlist_entries (uid, playlist_id, track_id, sort_key, '
      "added_at, updated_at) SELECT 'e', id, ?, 'a', 0, 0 FROM playlists "
      "WHERE uid = 'p'",
      [closed],
    );
    expect(await AiSourceFilterQuery(db, _kinds).blockedPlaylistCounts(), {
      'p': 1,
    });
  });

  test('the flag is a bool, true by default', () {
    bool? read(Map<String, Object?> json) =>
        parseManifest(jsonEncode(json)).fold((m) => m.aiAccess, (_) => null);
    expect(read(manifest('A')), isTrue);
    expect(read(manifest('A', aiAccess: false)), isFalse);
    expect(read(manifest('A', aiAccess: 'no')), isNull);
  });
}
