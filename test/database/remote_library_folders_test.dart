import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/database.dart';
import 'package:kanaru/src/database/remote_library_folders.dart';

import 'package:kanaru/src/database/track_duplicates.dart';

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
}
