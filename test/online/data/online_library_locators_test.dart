import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/library/data/membership/membership_repository.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/data/lookup/online_library_locators.dart';

import '../../database/support/test_db.dart';

void main() {
  late AppDatabase db;
  late MembershipRepository membership;
  late OnlineLibraryLocators lookup;

  setUp(() {
    db = openTestDb();
    membership = MembershipRepository(db);
    lookup = OnlineLibraryLocators(db);
  });

  tearDown(() => db.close());

  test('empty locator list returns empty set', () async {
    await addSource(db, kind: SourceKind.subsonic, uid: 'sub-1');
    expect(await lookup.read('sub-1', const []), isEmpty);
  });

  test(
    'returns only remote tracks with in_library = 1 for the requested locators',
    () async {
      final sub = await addSource(db, kind: SourceKind.subsonic, uid: 'sub-1');
      final inLib = TrackId(
        await addTrack(db, sub, locator: 's-in', status: TrackStatus.remote),
      );
      await addTrack(db, sub, locator: 's-out', status: TrackStatus.remote);
      final unasked = TrackId(
        await addTrack(db, sub, locator: 's-other', status: TrackStatus.remote),
      );
      // Non-remote track must not match even if it is in the same source and
      // has in_library = 1.
      final present = await addTrack(
        db,
        sub,
        locator: 's-present',
        status: TrackStatus.present,
      );
      await db.customStatement(
        'UPDATE tracks SET in_library = 1 WHERE id = ?',
        [present],
      );
      await membership.addRemote([inLib, unasked], 1000);

      expect(
        await lookup.read('sub-1', ['s-in', 's-out', 's-present', 's-missing']),
        {'s-in'},
      );

      await membership.removeRemote([inLib], 2000);
      expect(await lookup.read('sub-1', ['s-in']), isEmpty);
    },
  );

  test('ignores other sources and deleted sources', () async {
    final s1 = await addSource(db, kind: SourceKind.subsonic, uid: 'sub-1');
    final s2 = await addSource(
      db,
      kind: SourceKind.plugin,
      uid: 'plug-1',
      name: 'Audius',
    );
    final t1 = TrackId(
      await addTrack(db, s1, locator: 'shared', status: TrackStatus.remote),
    );
    final t2 = TrackId(
      await addTrack(db, s2, locator: 'shared', status: TrackStatus.remote),
    );
    final t2Only = TrackId(
      await addTrack(db, s2, locator: 'only-2', status: TrackStatus.remote),
    );
    await membership.addRemote([t1, t2, t2Only], 1000);

    expect(await lookup.read('sub-1', ['shared', 'only-2']), {'shared'});
    expect(await lookup.read('plug-1', ['shared', 'only-2']), {
      'shared',
      'only-2',
    });

    await db.customStatement(
      'UPDATE sources SET deleted_at = 5000 WHERE uid = ?',
      ['sub-1'],
    );
    expect(await lookup.read('sub-1', ['shared']), isEmpty);
  });

  test('chunks reads cleanly above 500 locators', () async {
    final sub = await addSource(db, kind: SourceKind.subsonic, uid: 'sub-big');
    final locators = [for (var i = 0; i < 520; i++) 'loc-$i'];
    final first = TrackId(
      await addTrack(db, sub, locator: 'loc-0', status: TrackStatus.remote),
    );
    final last = TrackId(
      await addTrack(db, sub, locator: 'loc-519', status: TrackStatus.remote),
    );
    await membership.addRemote([first, last], 1000);

    expect(await lookup.read('sub-big', locators), {'loc-0', 'loc-519'});
  });
}
