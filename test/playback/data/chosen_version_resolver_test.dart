import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/data/chosen_version_resolver.dart';
import 'package:hilody/src/playback/data/playable_resolver.dart';
import 'package:hilody/src/playback/data/start_guard.dart';
import 'package:hilody/src/playback/domain/playable.dart';

import '../../database/support/test_db.dart';
import '../support/fake_remote_playback.dart';

class _Selects extends QueryInterceptor {
  var count = 0;

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    count++;
    return super.runSelect(executor, statement, args);
  }
}

void main() {
  late AppDatabase db;
  late _Selects selects;
  late int zing;
  late int yt;
  late int local;
  late bool removed;
  var asked = 0;

  setUp(() async {
    selects = _Selects();
    db = AppDatabase(
      NativeDatabase.memory(setup: configureConnection).interceptWith(selects),
    );
    addTearDown(db.close);
    zing = await addSource(db, kind: SourceKind.plugin, root: 'zing');
    yt = await addSource(db, kind: SourceKind.plugin, root: 'yt');
    local = await addSource(db, root: '/music');
    await addMount(db, local, root: '/music');
    removed = false;
    asked = 0;
  });

  Future<TrackId> song(
    int source,
    String locator, {
    String status = TrackStatus.remote,
  }) async =>
      TrackId(await addTrack(db, source, locator: locator, status: status));

  Future<void> choose(
    String item,
    TrackId version, {
    String? target = 'yt',
    int chosen = 1,
    String from = 'zing',
  }) => db.customStatement(
    'INSERT INTO play_matches (from_install, item_id, track_uid, '
    'target_install, chosen, updated_at) '
    "SELECT '$from', '$item', uid, ${target == null ? 'NULL' : "'$target'"}, "
    '$chosen, 1 FROM tracks WHERE id = ${version.value}',
  );

  LocalPlayableResolver inner() =>
      LocalPlayableResolver(db, remote: FakeRemotePlayback());

  ChosenVersionResolver resolver() => ChosenVersionResolver(
    inner(),
    db,
    sources: () async {
      asked++;
      return StartSources(
        sources: RemoteSources({
          for (final id in ['zing', 'yt'])
            id: RemoteSourceEntry(
              name: id,
              live: id != 'yt' || !removed,
              account: null,
              locked: false,
            ),
        }),
        locked: const {},
      );
    },
  );

  Future<Playable> playing(TrackId id) async =>
      (await resolver().resolve([id]))[id]!;

  Uri uriOf(Playable got) => (got as RemoteStream).uri;

  test('a chosen version plays, one step only', () async {
    final asked = await song(zing, 'a');
    final version = await song(yt, 'b');
    final further = await song(yt, 'c');
    await choose('a', version);
    await choose('b', further, from: 'yt');
    expect(uriOf(await playing(asked)), fakeRemoteUri('yt', 'b'));
  });

  test('a version the app found by itself is not followed', () async {
    final id = await song(zing, 'a');
    await choose('a', await song(yt, 'b'), chosen: 0);
    expect(uriOf(await playing(id)), fakeRemoteUri('zing', 'a'));
  });

  test('a removed source of the version keeps the song', () async {
    final id = await song(zing, 'a');
    await choose('a', await song(yt, 'b'));
    removed = true;
    expect(uriOf(await playing(id)), fakeRemoteUri('zing', 'a'));
  });

  test('a Library file plays; removed or missing keeps the song', () async {
    final id = await song(zing, 'a');
    final file = await song(local, 'x.mp3', status: TrackStatus.present);
    await choose('a', file, target: null);
    expect(await playing(id), isA<LocalFile>());

    // Excluded from the Library: no longer its version.
    await db.customStatement(
      'UPDATE tracks SET excluded_at = 1 WHERE id = ${file.value}',
    );
    expect(uriOf(await playing(id)), fakeRemoteUri('zing', 'a'));

    await db.customStatement(
      "UPDATE tracks SET status = 'missing', excluded_at = NULL, "
      'missing_since = 1 WHERE id = ${file.value}',
    );
    expect(uriOf(await playing(id)), fakeRemoteUri('zing', 'a'));
  });

  test('a failing read keeps the song', () async {
    final id = await song(zing, 'a');
    await db.customStatement('DROP TABLE play_matches');
    expect(uriOf(await playing(id)), fakeRemoteUri('zing', 'a'));
  });

  test(
    'songs without a chosen version cost one query and ask no lock',
    () async {
      final ids = [for (var i = 0; i < 50; i++) await song(zing, 's$i')];
      selects.count = 0;
      await inner().resolve(ids);
      final plain = selects.count;
      selects.count = 0;
      await resolver().resolve(ids);
      expect(selects.count - plain, 1);
      expect(asked, 0);
    },
  );
}
