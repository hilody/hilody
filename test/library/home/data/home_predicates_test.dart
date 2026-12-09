import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/database.dart';
import 'package:kanaru/src/library/data/home/home_sql.dart';

import '../../../database/support/test_db.dart';
import 'home_fixture.dart';

/// Which songs each predicate lets through.
void main() {
  late AppDatabase db;
  late Map<String, int> ids;

  setUp(() async {
    db = openTestDb();
    final src = await addSource(db);
    final plugin = await addPluginSource(db, 'install-a');
    final gone = await addPluginSource(db, 'install-b', removed: true);
    ids = {
      'present': await addLibraryTrack(db, src, 'present'),
      'missing': await addLibraryTrack(
        db,
        src,
        'missing',
        status: TrackStatus.missing,
      ),
      'hidden': await addLibraryTrack(
        db,
        src,
        'hidden',
        status: TrackStatus.hidden,
      ),
      'dup': await addLibraryTrack(db, src, 'dup', dupHidden: true),
      'remote': await addRemoteTrack(db, plugin, 'remote-a'),
      'removedPlugin': await addRemoteTrack(db, gone, 'remote-b'),
    };
  });
  tearDown(() => db.close());

  Future<Set<String>> passing(String predicate) async {
    final rows = await db
        .customSelect('SELECT t.id FROM tracks t WHERE $predicate')
        .get();
    final byId = {for (final e in ids.entries) e.value: e.key};
    return {for (final r in rows) byId[r.read<int>('id')]!};
  }

  test('library: only visible local songs', () async {
    expect(await passing(libraryWhere('t')), {'present'});
  });

  test(
    'played: library plus every remote song, whatever its plugin state',
    () async {
      expect(await passing(playedWhere('t')), {
        'present',
        'remote',
        'removedPlugin',
      });
    },
  );

  test('played is bracketed, so it is safe after AND', () async {
    expect(playedWhere('t'), startsWith('('));
    expect(playedWhere('t'), endsWith(')'));
    // `AND` binds tighter than `OR`: an unbracketed predicate would let the
    // remote branch ignore the other conditions.
    final rows = await db
        .customSelect(
          'SELECT t.id FROM tracks t WHERE 0 AND ${playedWhere('t')}',
        )
        .get();
    expect(rows, isEmpty);
  });

  test('an alias that is not an identifier is refused', () {
    expect(() => playedWhere('t; DROP'), throwsArgumentError);
    expect(() => libraryWhere('t x'), throwsArgumentError);
  });
}
