import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/remote_library_folders.dart';

import 'package:hilody/src/database/track_duplicates.dart';

import 'support/test_db.dart';

Future<int> seedFile(
  AppDatabase db,
  int source,
  String path, {
  String status = 'present',
  bool saved = false,
}) => db.customInsert(
  "INSERT INTO tracks(uid,source_id,locator,rel_path,title,title_search,status,in_library,missing_since,added_at,updated_at) VALUES (?,?,?,?,'song','song',?,?,?,1,1)",
  variables: [
    Variable('t$source/$path'),
    Variable(source),
    Variable(path),
    Variable(path),
    Variable(status),
    Variable(saved ? 1 : 0),
    Variable<int>(status == 'missing' ? 1 : null),
  ],
);

void main() {
  late AppDatabase db;
  late int source;
  setUp(() async {
    db = openTestDb();
    source = await addSource(db, uid: 'dav', kind: SourceKind.webdav);
    await db.customStatement(
      "INSERT INTO source_mounts(source_id,scan_cursor,added_at) VALUES(?,'keep',1)",
      [source],
    );
  });
  tearDown(() => db.close());
  test(
    'local mount wins a tie against a cloud file with a null mount root',
    () async {
      final local = await addSource(db, uid: 'local', root: '/music');
      await addMount(db, local, root: '/music');
      await seedFile(db, source, 'dav/song.mp3');
      await seedFile(db, local, 'local/song.mp3');
      await db.customStatement(
        "UPDATE tracks SET name_key='song',codec='mp3',bitrate=128",
      );
      await applyDuplicateHiding(
        db,
        enabled: true,
        rules: const DuplicateRules(
          losslessCodecs: {'flac'},
          losslessExtensions: {'flac'},
        ),
      );
      final tracks = await db.select(db.tracks).get();
      expect(tracks.map((t) => (t.sourceId, t.lib)), [(source, 0), (local, 1)]);
    },
  );

  Future<AddFolderResult> add(String key) =>
      addRemoteLibraryFolder(db, source, key, key, 2);
  Future<List<String>> keys() async => [
    for (final f in await liveRemoteLibraryFolders(db, source)) f.folderKey,
  ];
  Future<List<(String, int)>> states() async => [
    for (final t in await db.select(db.tracks).get()) (t.status, t.lib),
  ];
  for (final action in ['remove folder', 'remove source', 'undo add']) {
    test(
      '$action keeps favorites and user songs but hides queue songs',
      () async {
        final receipt = (await add('A') as FolderAdded).receipt;
        for (final kind in ['favorites', null, 'queue']) {
          final id = await seedFile(db, source, 'A/$kind');
          await db.customStatement(
            'INSERT INTO playlists(uid,name,kind,created_at,updated_at) VALUES(?,?,?,1,1)',
            ['p$id', 'list$id', kind],
          );
          await db.customStatement(
            "INSERT INTO playlist_entries(uid,playlist_id,track_id,sort_key,added_at,updated_at) SELECT ?,id,?,'a0',2,2 FROM playlists WHERE uid=?",
            ['e$id', id, 'p$id'],
          );
        }
        expect(
          (await db.select(db.tracks).get()).map((t) => t.inLibrary),
          everyElement(0),
        );
        switch (action) {
          case 'remove folder':
            await removeRemoteLibraryFolder(db, source, 'A', 3);
          case 'remove source':
            await removeSource(db, source, 3);
          case 'undo add':
            expect(await revertAdd(db, source, receipt, 3), isTrue);
        }
        final rows = await db.select(db.tracks).get();
        expect(rows.map((t) => (t.status, t.lib, t.inLibrary, t.addedAt)), [
          ('remote', 1, 1, 1),
          ('remote', 1, 1, 1),
          ('hidden', 0, 0, 1),
        ]);
      },
    );
  }

  for (final stale in [
    'undo twice',
    'undo after remove',
    'wrong source',
    'missing row',
  ]) {
    test('$stale leaves folders and tracks unchanged', () async {
      await add('A/B');
      final receipt = (await add('A') as FolderAdded).receipt;
      await seedFile(db, source, 'A/song');
      var target = source;
      switch (stale) {
        case 'undo twice':
          expect(await revertAdd(db, source, receipt, 3), isTrue);
        case 'undo after remove':
          await removeRemoteLibraryFolder(db, source, 'A', 3);
        case 'wrong source':
          target = await addSource(db, uid: 'other', kind: SourceKind.webdav);
        case 'missing row':
          await db.customStatement(
            'DELETE FROM remote_library_folders WHERE id=?',
            [receipt.folderId],
          );
      }
      final folders = await db.select(db.remoteLibraryFolders).get();
      final tracks = await db.select(db.tracks).get();
      expect(await revertAdd(db, target, receipt, 4), isFalse);
      expect(await db.select(db.remoteLibraryFolders).get(), folders);
      expect(await db.select(db.tracks).get(), tracks);
    });
  }

  for (final key in ['', 'X']) {
    test(
      'narrowing below "$key" keeps the new root and retires outside files',
      () async {
        const old = 'https://host/music', narrow = '$old/X/Albums';
        await add(key);
        await seedFile(db, source, 'X/Albums/song');
        await seedFile(db, source, 'X/other');
        await seedFile(db, source, 'X/saved', saved: true);
        expect(outsideKeys(old, narrow, await keys()), isEmpty);
        await rebaseSourcePaths(db, source, old, narrow, {}, 3);
        expect(await keys(), ['']);
        expect(await states(), [('present', 1), ('hidden', 0), ('remote', 1)]);
      },
    );
  }

  test(
    'adding parent absorbs only descendants and undo restores live scope',
    () async {
      await add('A/B');
      await add('A/C');
      await add('AA');
      await seedFile(db, source, 'A/B/file');
      await seedFile(db, source, 'A/C/file');
      await seedFile(db, source, 'A/file', status: 'hidden');
      await seedFile(db, source, 'A/heart', status: 'remote', saved: true);
      await seedFile(db, source, 'AA/file');
      final before = (await keys(), await states());
      final receipt = (await add('A') as FolderAdded).receipt;
      expect(receipt.absorbedChildKeys, ['A/B', 'A/C']);
      expect(receipt.revivedTombstone, isFalse);
      expect(await keys(), ['A', 'AA']);
      expect((await states())[2], ('missing', 0));
      expect((await add('A/B/sub') as AlreadyCovered).byKey, 'A');
      await db.customStatement("UPDATE tracks SET status='present'");
      await revertAdd(db, source, receipt, 4);
      expect(await keys(), before.$1);
      expect(await states(), before.$2);
      expect((await add('A') as FolderAdded).receipt.revivedTombstone, isTrue);
      await add('');
      expect(await keys(), ['']);
      expect((await add('x') as AlreadyCovered).byKey, '');
    },
  );
  test(
    'remove retains saved files, clears only scoped nodes and preserves cursor',
    () async {
      await add('A');
      for (final key in ['A', 'A/B', 'AA']) {
        await db.customStatement(
          'INSERT INTO remote_scan_nodes(source_id,node_key) VALUES(?,?)',
          [source, key],
        );
      }
      await seedFile(db, source, 'A/a');
      await seedFile(db, source, 'A/b', saved: true, status: 'missing');
      await seedFile(db, source, 'A/c', status: 'remote');
      await seedFile(db, source, 'AA/d');
      await removeRemoteLibraryFolder(db, source, 'A', 3);
      expect(await states(), [
        ('hidden', 0),
        ('remote', 1),
        ('remote', 0),
        ('present', 1),
      ]);
      expect((await db.select(db.remoteScanNodes).getSingle()).nodeKey, 'AA');
      expect((await db.select(db.sourceMounts).getSingle()).scanCursor, 'keep');
      await addRemoteLibraryFolder(db, source, 'A', 'new display', 4);
      expect(
        (await liveRemoteLibraryFolders(db, source)).single.displayPath,
        'new display',
      );
      expect((await states()).take(2), [('missing', 0), ('remote', 1)]);
      expect((await db.select(db.sourceMounts).getSingle()).scanCursor, 'keep');
    },
  );
  test(
    'narrow, widen and repeat with overlapping names and outside references',
    () async {
      const old = 'https://host/music', narrow = '$old/Albums';
      await add('Albums/Albums');
      await add('Other');
      for (final (key, state) in [
        ('Albums/x', 'present'),
        ('x', 'hidden'),
        ('Albums/Albums/x', 'missing'),
        ('../x', 'remote'),
        ('Other/x', 'present'),
      ]) {
        final id = await seedFile(
          db,
          source,
          key,
          status: state,
          saved: key == 'Other/x',
        );
        await db.customStatement(
          'INSERT INTO track_details(track_id,lrc_locator) VALUES(?,?)',
          [id, '$key.lrc'],
        );
      }
      final original = await db.select(db.tracks).get();
      expect(outsideKeys(old, narrow, await keys()), {'Other'});
      await expectLater(
        rebaseSourcePaths(db, source, old, narrow, {}, 4),
        throwsStateError,
      );
      expect(await keys(), ['Albums/Albums', 'Other']);
      for (var i = 0; i < 2; i++) {
        await rebaseSourcePaths(db, source, old, narrow, {'Other'}, 5);
        expect(await keys(), ['Albums']);
        final rows = await db.select(db.tracks).get();
        expect(rows.map((t) => t.locator), [
          'x',
          '../x',
          'Albums/x',
          '../../x',
          '../Other/x',
        ]);
        expect(rows.map((t) => t.relPath), rows.map((t) => t.locator));
        expect(rows.last.status, 'remote');
        expect(rows.last.lib, 1);
        expect(
          (await db.select(db.trackDetails).get()).map((t) => t.lrcLocator),
          rows.map((t) => '${t.locator}.lrc'),
        );
        await rebaseSourcePaths(db, source, narrow, old, {}, 6);
        expect(await keys(), ['Albums/Albums']);
        final back = await db.select(db.tracks).get();
        expect(
          back.map((t) => (t.id, t.uid, t.locator)),
          original.map((t) => (t.id, t.uid, t.locator)),
        );
      }
    },
  );

  test('removeSource drops saved items and retires unheld remote and in_library rows in step with cloudAccountDeleteCounts', () async {
    for (final kind in [SourceKind.subsonic, SourceKind.webdav]) {
      final uid = 'acc-$kind';
      final sid = await addSource(db, uid: uid, kind: kind);
      await db.customStatement(
        'INSERT INTO source_mounts(source_id,added_at) VALUES(?,1)',
        [sid],
      );
      final favTrack = await seedFile(
        db,
        sid,
        '$kind/fav',
        status: kind == SourceKind.subsonic ? 'remote' : 'present',
        saved: kind == SourceKind.subsonic,
      );
      final plTrack = await seedFile(
        db,
        sid,
        '$kind/pl',
        status: kind == SourceKind.subsonic ? 'remote' : 'present',
        saved: kind == SourceKind.subsonic,
      );
      final albumOnly = await seedFile(
        db,
        sid,
        '$kind/album',
        status: 'remote',
        saved: true,
      );
      final singleAdded = await seedFile(
        db,
        sid,
        '$kind/single',
        status: 'remote',
        saved: true,
      );
      if (kind == SourceKind.webdav) {
        await seedFile(db, sid, '$kind/folder-plain');
        await seedFile(db, sid, '$kind/folder-inlib', saved: true);
      }
      await db.customStatement(
        "INSERT OR IGNORE INTO playlists(uid,name,kind,created_at,updated_at) VALUES('favorites','Fav','favorites',1,1)",
      );
      await db.customStatement(
        "INSERT OR IGNORE INTO playlists(uid,name,kind,created_at,updated_at) VALUES('user-pl','Mix',NULL,1,1)",
      );
      await db.customStatement(
        "INSERT INTO playlist_entries(uid,playlist_id,track_id,sort_key,added_at,updated_at) "
        "SELECT ?,id,?,'a0',2,2 FROM playlists WHERE uid='favorites'",
        ['e-fav-$kind', favTrack],
      );
      await db.customStatement(
        "INSERT INTO playlist_entries(uid,playlist_id,track_id,sort_key,added_at,updated_at) "
        "SELECT ?,id,?,'a0',2,2 FROM playlists WHERE uid='user-pl'",
        ['e-pl-$kind', plTrack],
      );
      final savedItemId = await db.customInsert(
        "INSERT INTO saved_items(uid,kind,source_id,remote_id,snapshot_json,saved_at,updated_at) VALUES(?,?,?,?,'{}',1,1)",
        variables: [
          Variable('si-$kind'),
          const Variable(SavedItemKind.album),
          Variable(sid),
          const Variable('alb-1'),
        ],
      );
      await db.customStatement(
        'INSERT INTO saved_item_tracks(saved_item_id,track_id,position,kept,added_at) VALUES(?,?,0,0,1)',
        [savedItemId, albumOnly],
      );

      Future<int> visible() async =>
          (await db
                  .customSelect(
                    'SELECT COUNT(*) AS n FROM tracks WHERE source_id=? AND lib=1',
                    variables: [Variable(sid)],
                  )
                  .getSingle())
              .read<int>('n');

      final counts = await cloudAccountDeleteCounts(db, uid);
      final before = await visible();
      expect(counts.total, before);
      expect(counts.leaving, kind == SourceKind.subsonic ? 2 : 4);

      await removeSource(db, sid, 10);

      final after = await visible();
      expect(before - after, counts.leaving);
      expect(after, 2);
      final remainingItems = await db
          .customSelect(
            'SELECT COUNT(*) AS n FROM saved_items WHERE source_id=?',
            variables: [Variable(sid)],
          )
          .getSingle();
      expect(remainingItems.read<int>('n'), 0);
      // Unheld single-added remote row keeps its track row (for history) with lib=0.
      final singleRow = await (db.select(
        db.tracks,
      )..where((t) => t.id.equals(singleAdded))).getSingle();
      expect(
        (singleRow.status, singleRow.inLibrary, singleRow.lib),
        ('remote', 0, 0),
      );
    }
  });
}
