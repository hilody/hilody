import 'package:drift/drift.dart' show Value, Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/track_duplicates.dart';
import 'package:hilody/src/database/track_snapshot_batch.dart';
import 'package:hilody/src/library/state/scan/duplicate_hiding.dart';

import 'support/test_db.dart';

/// The rule of `tracks.lib`, written independently of the trigger SQL.
bool isLibraryRow({
  required String status,
  required int dupHidden,
  required int? excludedAt,
  required int inLibrary,
}) =>
    dupHidden == 0 &&
    ((status == TrackStatus.present && excludedAt == null) ||
        (status == TrackStatus.remote && inLibrary == 1));

typedef _Flags = ({String status, int dup, int? excluded, int inLib});

final _allFlags = <_Flags>[
  for (final status in TrackStatus.values)
    for (final dup in [0, 1])
      for (final excluded in [null, 5000])
        for (final inLib in [0, 1])
          (status: status, dup: dup, excluded: excluded, inLib: inLib),
];

TracksCompanion row(int source, String locator, {String title = 'T'}) =>
    TracksCompanion.insert(
      uid: trackUid('s$source', locator),
      sourceId: source,
      locator: locator,
      relPath: locator,
      title: title,
      titleSearch: Value(title.toLowerCase()),
      addedAt: 1000,
      updatedAt: 1000,
    );

void main() {
  late AppDatabase db;
  late int local;
  late int plugin;

  setUp(() async {
    db = openTestDb();
    local = await addSource(db, name: 'local');
    await addMount(db, local, root: '/m');
    plugin = await addSource(db, kind: SourceKind.plugin, name: 'plugin');
  });
  tearDown(() => db.close());

  var seq = 0;

  /// Inserts a row with the given flags and a hand-written [lib].
  Future<int> insertRaw(_Flags f, {required int lib}) async {
    final n = seq++;
    await db.customStatement(
      'INSERT INTO tracks (uid, source_id, locator, rel_path, title, status, '
      'missing_since, dup_hidden, excluded_at, in_library, lib, added_at, '
      'updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1, 1)',
      [
        'u$n',
        local,
        'l$n',
        'l$n',
        't$n',
        f.status,
        f.status == TrackStatus.missing ? 1 : null,
        f.dup,
        f.excluded,
        f.inLib,
        lib,
      ],
    );
    return (await db
            .customSelect('SELECT max(id) AS id FROM tracks')
            .getSingle())
        .read<int>('id');
  }

  Future<int> libOf(int id) async =>
      (await db
              .customSelect(
                'SELECT lib FROM tracks WHERE id = ?',
                variables: [Variable.withInt(id)],
              )
              .getSingle())
          .read<int>('lib');

  int expected(_Flags f) =>
      isLibraryRow(
        status: f.status,
        dupHidden: f.dup,
        excludedAt: f.excluded,
        inLibrary: f.inLib,
      )
      ? 1
      : 0;

  Future<Set<int>> ids(String where) async => {
    for (final r
        in await db.customSelect('SELECT id FROM tracks WHERE $where').get())
      r.read<int>('id'),
  };

  test(
    'insert: lib follows the flags, whatever lib the writer passed',
    () async {
      for (final f in _allFlags) {
        for (final handWritten in [0, 1]) {
          final id = await insertRaw(f, lib: handWritten);
          expect(await libOf(id), expected(f), reason: '$f lib=$handWritten');
        }
      }
    },
  );

  test(
    'update: every flag change from every state ends with the right lib',
    () async {
      final id = await insertRaw(_allFlags.first, lib: 1);
      for (final from in _allFlags) {
        for (final to in _allFlags) {
          Future<void> set(_Flags f) => db.customStatement(
            'UPDATE tracks SET status = ?, missing_since = ?, dup_hidden = ?, '
            'excluded_at = ?, in_library = ? WHERE id = ?',
            [
              f.status,
              f.status == TrackStatus.missing ? 1 : null,
              f.dup,
              f.excluded,
              f.inLib,
              id,
            ],
          );
          await set(from);
          expect(await libOf(id), expected(from), reason: 'from $from');
          await set(to);
          expect(await libOf(id), expected(to), reason: '$from -> $to');
        }
      }
    },
  );

  test('each watched column alone moves lib', () async {
    final id = await insertRaw((
      status: TrackStatus.present,
      dup: 0,
      excluded: null,
      inLib: 0,
    ), lib: 1);
    Future<void> run(String set) =>
        db.customStatement('UPDATE tracks SET $set WHERE id = ?', [id]);
    await run('dup_hidden = 1');
    expect(await libOf(id), 0);
    await run('dup_hidden = 0');
    expect(await libOf(id), 1);
    await run('excluded_at = 7');
    expect(await libOf(id), 0);
    await run('excluded_at = NULL');
    expect(await libOf(id), 1);
    await run("status = 'hidden'");
    expect(await libOf(id), 0);
    await run("status = 'remote'");
    expect(await libOf(id), 0);
    await run('in_library = 1');
    expect(await libOf(id), 1);
    await run('in_library = 0');
    expect(await libOf(id), 0);
  });

  test('a write that touches no watched column leaves lib alone', () async {
    final id = await insertRaw((
      status: TrackStatus.present,
      dup: 0,
      excluded: null,
      inLib: 0,
    ), lib: 1);
    await db.customStatement('UPDATE tracks SET title = ? WHERE id = ?', [
      'other',
      id,
    ]);
    expect(await libOf(id), 1);
  });

  test('a hand-written lib is corrected and the correction ends', () async {
    final rec = await db.customSelect('PRAGMA recursive_triggers').getSingle();
    expect(rec.read<int>('recursive_triggers'), 1);
    final id = await insertRaw((
      status: TrackStatus.hidden,
      dup: 1,
      excluded: 1,
      inLib: 0,
    ), lib: 1);
    expect(await libOf(id), 0);
    await db.customStatement('UPDATE tracks SET lib = 1 WHERE id = ?', [id]);
    expect(await libOf(id), 0, reason: 'a wrong hand write is healed');
    final ok = await insertRaw((
      status: TrackStatus.present,
      dup: 0,
      excluded: null,
      inLib: 0,
    ), lib: 1);
    await db.customStatement('UPDATE tracks SET lib = 0 WHERE id = ?', [ok]);
    expect(await libOf(ok), 1);
  });

  test('libraryMembershipCore is the membership text of the trigger', () async {
    String squash(String s) => s.replaceAll(RegExp(r'\s+|\bnew\.'), '');
    final sql =
        (await db
                .customSelect(
                  "SELECT sql FROM sqlite_master WHERE name = 'tracks_lib_update'",
                )
                .getSingle())
            .read<String>('sql');
    expect(squash(sql), contains(squash(libraryMembershipCore)));
  });

  test('bulk writers set lib themselves, without the trigger', () async {
    await upsertTrackSnapshots(db, db.tracks, [
      row(local, 'a/x.flac'),
      row(local, 'a/y.flac'),
      row(local, 'b/x.mp3'),
      row(local, 'c/w.flac'),
    ]);
    await db.customStatement(
      "UPDATE tracks SET name_key = CASE WHEN locator IN ('a/x.flac', 'b/x.mp3') "
      "THEN 'x' ELSE locator END",
    );
    final remote = await upsertTrackSnapshot(db, db.tracks, row(plugin, 'rr'));
    await db.customStatement('UPDATE tracks SET in_library = 1 WHERE id = ?', [
      remote,
    ]);
    // An excluded duplicate loser: switching duplicate hiding off must not
    // bring it back.
    await db.customStatement(
      "UPDATE tracks SET excluded_at = 5 WHERE locator = 'b/x.mp3'",
    );
    // With the trigger gone, only the writers' own `lib` is left.
    await db.customStatement('DROP TRIGGER tracks_lib_update');
    Future<void> same(String step) async {
      expect(
        await ids('lib = 1'),
        await ids(
          "dup_hidden = 0 AND ((status = 'present' AND excluded_at IS NULL) "
          "OR (status = 'remote' AND in_library = 1))",
        ),
        reason: step,
      );
    }

    await applyDuplicateHiding(db, enabled: true, rules: libraryDuplicateRules);
    expect(await ids('dup_hidden = 1'), isNotEmpty);
    await same('dup on');
    await applyDuplicateHiding(
      db,
      enabled: false,
      rules: libraryDuplicateRules,
    );
    await same('dup off');
    expect(
      await ids("lib = 1 AND locator = 'b/x.mp3'"),
      isEmpty,
      reason: 'excluded stays out',
    );
    await markTracksMissing(db, [
      (await ids("locator = 'c/w.flac'")).single,
    ], 2);
    await same('missing');
    await applyFolderExclusion(
      db,
      sourceId: local,
      folderKey: 'a',
      displayPath: '/m/a',
      now: 3,
    );
    await same('exclusion');
    await removeFolderExclusion(db, sourceId: local, folderKey: 'a', now: 4);
    await same('exclusion removed');
    await setMountEnabled(db, local, false, 4);
    await same('mount disabled');
    await setMountEnabled(db, local, true, 5);
    await same('mount enabled');
    await removeSource(db, local, 5);
    await same('source removed');
    expect(await ids('lib = 1'), {remote});
  });

  group('lib = 1 equals the old text condition without flags', () {
    Future<void> sameRows(String step) async {
      final old = await ids("status = 'present' AND dup_hidden = 0");
      final now = await ids('lib = 1');
      expect(now, old, reason: step);
    }

    test('after every writer of a watched column', () async {
      // Scanner batch upsert: new rows, then conflicts.
      final ids1 = await upsertTrackSnapshots(db, db.tracks, [
        row(local, 'a/one.flac'),
        row(local, 'a/two.flac'),
        row(local, 'b/one.mp3'),
        row(local, 'c/three.flac'),
      ]);
      await sameRows('batch insert');
      await upsertTrackSnapshots(db, db.tracks, [
        row(local, 'a/one.flac', title: 'Renamed'),
        row(local, 'd/four.flac'),
      ]);
      await sameRows('batch conflict');

      // Single upserts: scanner row and plugin row.
      await upsertTrackSnapshot(db, db.tracks, row(local, 'e/five.flac'));
      await upsertTrackSnapshot(
        db,
        db.tracks,
        row(local, 'e/five.flac', title: 'X'),
      );
      final remoteId = await upsertTrackSnapshot(
        db,
        db.tracks,
        row(plugin, 'r1'),
      );
      await sameRows('single upserts');
      expect(await libOf(remoteId), 0);

      // Name keys for duplicate hiding.
      await db.customStatement(
        "UPDATE tracks SET name_key = substr(locator, instr(locator, '/') + 1) "
        "WHERE status = 'present'",
      );

      // Missing.
      await markTracksMissing(db, [ids1[0]], 2000);
      await sameRows('missing');

      // Lifecycle: disable, enable (unhide as missing), remove, revive.
      await setMountEnabled(db, local, false, 3000);
      await sameRows('mount disabled');
      await setMountEnabled(db, local, true, 4000);
      await sameRows('mount enabled');
      await upsertTrackSnapshots(db, db.tracks, [
        row(local, 'a/one.flac'),
        row(local, 'a/two.flac'),
        row(local, 'b/one.mp3'),
      ]);
      await sameRows('rescan after unhide');
      await removeSource(db, local, 5000);
      await sameRows('source removed');
      await reviveSource(
        db,
        local,
        6000,
        name: 'local',
        account: null,
        configJson: '{}',
        credentialRef: null,
        scansIntoLibrary: false,
      );
      await sameRows('source revived');
      await upsertTrackSnapshots(db, db.tracks, [
        row(local, 'a/one.flac'),
        row(local, 'a/two.flac'),
        row(local, 'b/one.mp3'),
        row(local, 'c/three.flac'),
        row(local, 'd/four.flac'),
      ]);

      // Folder exclusion and its removal.
      await applyFolderExclusion(
        db,
        sourceId: local,
        folderKey: 'a',
        displayPath: '/m/a',
        now: 7000,
      );
      await sameRows('folder excluded');
      expect(await ids('lib = 1'), isNot(contains(ids1[1])));
      await removeFolderExclusion(
        db,
        sourceId: local,
        folderKey: 'a',
        now: 8000,
      );
      await sameRows('folder exclusion removed');
      await upsertTrackSnapshots(db, db.tracks, [
        row(local, 'a/one.flac'),
        row(local, 'a/two.flac'),
      ]);
      await sameRows('rescan after exclusion removed');

      // Duplicate hiding on and off.
      await db.customStatement(
        "UPDATE tracks SET name_key = 'same' WHERE locator IN "
        "('a/one.flac', 'b/one.mp3')",
      );
      await applyDuplicateHiding(
        db,
        enabled: true,
        rules: libraryDuplicateRules,
      );
      await sameRows('duplicate hiding on');
      expect(
        await ids('dup_hidden = 1'),
        isNotEmpty,
        reason: 'the fixture must hide a copy, or this step proves nothing',
      );
      await applyDuplicateHiding(
        db,
        enabled: false,
        rules: libraryDuplicateRules,
      );
      await sameRows('duplicate hiding off');
    });
  });

  test('snapshot upserts leave the membership columns alone', () async {
    final id = await upsertTrackSnapshot(db, db.tracks, row(plugin, 'r'));
    await db.customStatement(
      'UPDATE tracks SET in_library = 1, added_at = 555 WHERE id = ?',
      [id],
    );
    expect(await libOf(id), 1);
    final again = row(plugin, 'r', title: 'Changed');
    await upsertTrackSnapshot(db, db.tracks, again);
    await upsertTrackSnapshots(db, db.tracks, [again]);
    final stored = await (db.select(
      db.tracks,
    )..where((t) => t.id.equals(id))).getSingle();
    expect(stored.title, 'Changed');
    expect(stored.inLibrary, 1);
    expect(stored.excludedAt, isNull);
    expect(stored.addedAt, 555);
    expect(stored.lib, 1);
  });

  test('a snapshot upsert cannot write the membership columns', () async {
    final base = row(local, 'x');
    for (final c in [
      base.copyWith(inLibrary: const Value(1)),
      base.copyWith(excludedAt: const Value(1)),
      base.copyWith(lib: const Value(0)),
    ]) {
      expect(
        upsertTrackSnapshot(db, db.tracks, c),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message.toString(),
            'message',
            contains('not writable'),
          ),
        ),
      );
    }
  });

  test('the columns refuse values outside 0 and 1', () async {
    final id = await insertRaw((
      status: TrackStatus.present,
      dup: 0,
      excluded: null,
      inLib: 0,
    ), lib: 1);
    for (final col in ['lib', 'in_library']) {
      await expectLater(
        db.customStatement('UPDATE tracks SET $col = 2 WHERE id = ?', [id]),
        throwsConstraint('CHECK'),
        reason: col,
      );
    }
  });
}
