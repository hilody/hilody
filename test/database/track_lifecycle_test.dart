import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/remote_library_folders.dart';

import '../support/async_settle.dart';
import 'support/test_db.dart';

void main() {
  late AppDatabase db;
  late int source;
  late int plugin;
  late int remoteTrack;
  setUp(() async {
    db = openTestDb();
    source = await addSource(db, root: '/music');
    await addMount(db, source, root: '/music');
    plugin = await addSource(db, kind: SourceKind.plugin, name: 'Plug');
    remoteTrack = await addTrack(
      db,
      plugin,
      locator: 'r',
      status: TrackStatus.remote,
    );
    await db.customStatement(
      "UPDATE source_mounts SET scan_cursor = 'c', last_scan_at = 9",
    );
  });
  tearDown(() => db.close());

  Future<String> status(String locator) async => (await (db.select(
    db.tracks,
  )..where((t) => t.locator.equals(locator))).getSingle()).status;

  Future<SourceMount> mount() => db.select(db.sourceMounts).getSingle();

  Future<void> seed() async {
    await addTrack(db, source, locator: 'p.flac');
    await addTrack(db, source, locator: 'm.flac', status: TrackStatus.missing);
  }

  test('removeSource tombstones, disables and hides', () async {
    await seed();
    await removeSource(db, source, 50);
    final src = await (db.select(
      db.sources,
    )..where((s) => s.id.equals(source))).getSingle();
    expect(src.deletedAt, 50);
    expect(src.updatedAt, 50);
    final m = await mount();
    expect(m.enabled, isFalse);
    expect(m.scanCursor, isNull);
    expect(m.lastScanAt, isNull);
    expect(await status('p.flac'), TrackStatus.hidden);
    expect(await status('m.flac'), TrackStatus.hidden);
  });

  test('reviveSource rewrites fields and unhides as missing', () async {
    await seed();
    await removeSource(db, source, 50);
    await reviveSource(
      db,
      source,
      60,
      name: 'New',
      account: 'acc',
      configJson: '{"a":1}',
      credentialRef: 'ref',
      scansIntoLibrary: false,
    );
    final src = await (db.select(
      db.sources,
    )..where((s) => s.id.equals(source))).getSingle();
    expect(src.deletedAt, isNull);
    expect(
      [src.name, src.account, src.configJson, src.credentialRef],
      ['New', 'acc', '{"a":1}', 'ref'],
    );
    expect(src.updatedAt, 60);
    final m = await mount();
    expect(m.enabled, isTrue);
    expect(m.scanCursor, isNull);
    final t = await (db.select(
      db.tracks,
    )..where((t) => t.locator.equals('p.flac'))).getSingle();
    expect(t.status, TrackStatus.missing);
    expect(t.missingSince, 60);
    // Only the scanner's upsert makes it present again.
    await upsertTrackSnapshot(
      db,
      db.tracks,
      TracksCompanion.insert(
        uid: t.uid,
        sourceId: source,
        locator: 'p.flac',
        relPath: 'p.flac',
        title: 'T',
        titleSearch: const Value('t'),
        addedAt: 70,
        updatedAt: 70,
      ),
    );
    expect(await status('p.flac'), TrackStatus.present);
  });

  test('setMountEnabled hides and unhides the same way', () async {
    await seed();
    await setMountEnabled(db, source, false, 50);
    expect((await mount()).enabled, isFalse);
    expect(await status('p.flac'), TrackStatus.hidden);
    expect(await status('m.flac'), TrackStatus.hidden);
    await db.customStatement("UPDATE source_mounts SET scan_cursor = 'z'");
    await setMountEnabled(db, source, true, 60);
    final m = await mount();
    expect(m.enabled, isTrue);
    expect(m.scanCursor, isNull);
    expect(await status('p.flac'), TrackStatus.missing);
  });

  test('unhideTracks with a locator range touches only that range', () async {
    await addTrack(db, source, locator: 'a/1.flac', status: TrackStatus.hidden);
    await addTrack(db, source, locator: 'b/1.flac', status: TrackStatus.hidden);
    await unhideTracks(db, source, 70, locatorFrom: 'a/', locatorTo: 'a0');
    expect(await status('a/1.flac'), TrackStatus.missing);
    expect(await status('b/1.flac'), TrackStatus.hidden);
    expect((await mount()).scanCursor, isNull);
  });

  test('a removed source cannot be unhidden except by revive', () async {
    await seed();
    await removeSource(db, source, 50);
    await expectLater(setMountEnabled(db, source, true, 60), throwsStateError);
    await expectLater(unhideTracks(db, source, 60), throwsStateError);
    expect(await status('p.flac'), TrackStatus.hidden);
    expect((await mount()).enabled, isFalse);
    await setMountEnabled(db, source, false, 61); // still safe
  });

  test('a locator range needs both bounds', () async {
    await expectLater(
      unhideTracks(db, source, 1, locatorFrom: 'a'),
      throwsArgumentError,
    );
  });

  test('present rows are not touched by unhide', () async {
    await seed();
    await unhideTracks(db, source, 70);
    expect(await status('p.flac'), TrackStatus.present);
  });

  test('removing a cloud account of any kind keeps only held songs', () async {
    final cloud = await addSource(db, kind: 'third', name: 'Cloud');
    await addMount(db, cloud, root: '/cloud');
    final held = await addTrack(db, cloud, locator: 'held');
    await addTrack(db, cloud, locator: 'loose');
    await addTrack(db, cloud, locator: 'saved', status: TrackStatus.remote);
    await db.customStatement('UPDATE tracks SET in_library = 1');
    final favorites = await addPlaylist(db, kind: PlaylistKind.favorites);
    await addEntry(db, favorites, held, sortKey: 'a0');

    await removeSource(db, cloud, 50);

    expect(await status('held'), TrackStatus.remote);
    expect(await status('loose'), TrackStatus.hidden);
    final saved = await (db.select(
      db.tracks,
    )..where((t) => t.locator.equals('saved'))).getSingle();
    expect(saved.inLibrary, 0);
    expect(await status('r'), TrackStatus.remote);
  });

  test('a revived source that scans brings back only its folders', () async {
    final cloud = await addSource(db, kind: 'third', name: 'Cloud');
    await addMount(db, cloud, root: '/cloud');
    await addRemoteLibraryFolder(db, cloud, 'in', 'in', 1);
    await addTrack(db, cloud, locator: 'in/a');
    await addTrack(db, cloud, locator: 'out/b');
    await removeSource(db, cloud, 50);

    await reviveSource(
      db,
      cloud,
      60,
      name: 'Cloud',
      account: null,
      configJson: '{}',
      credentialRef: null,
      scansIntoLibrary: true,
    );

    expect(await status('in/a'), TrackStatus.missing);
    expect(await status('out/b'), TrackStatus.hidden);
  });

  test('remote rows are untouched by every helper', () async {
    await db.customStatement(
      'UPDATE tracks SET in_library = 1 WHERE id = ?',
      [remoteTrack],
    );
    await setMountEnabled(db, plugin, false, 51);
    await setMountEnabled(db, plugin, true, 52);
    await removeSource(db, plugin, 50);
    await reviveSource(
      db,
      plugin,
      53,
      name: 'P',
      account: null,
      configJson: '{}',
      credentialRef: null,
      scansIntoLibrary: false,
    );
    await unhideTracks(db, plugin, 54);
    final row = await (db.select(
      db.tracks,
    )..where((t) => t.id.equals(remoteTrack))).getSingle();
    expect(row.status, TrackStatus.remote);
    expect(row.inLibrary, 1);
    expect(row.updatedAt, 1000);
    expect(row.missingSince, isNull);
  });

  test('a stream on tracks re-emits after lifecycle changes', () async {
    await seed();
    final stream =
        (db.select(
          db.tracks,
        )..where((t) => t.sourceId.equals(source))).watch().map(
          (rows) => rows.where((t) => t.status == TrackStatus.hidden).length,
        );
    final seen = <int>[];
    final sub = stream.listen(seen.add);
    addTearDown(sub.cancel);
    await until(() => seen.isNotEmpty, what: 'the first emission');
    await removeSource(db, source, 50);
    await until(() => seen.length >= 2, what: 'the emission after removal');
    await reviveSource(
      db,
      source,
      60,
      name: 'M',
      account: null,
      configJson: '{}',
      credentialRef: null,
      scansIntoLibrary: false,
    );
    await until(() => seen.length >= 3, what: 'the emission after revival');
    expect(seen, [0, 2, 0]);
  });
}
