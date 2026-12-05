import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/app_database.dart';
import 'package:kanaru/src/database/tables.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/playback/data/remote_duration_writer.dart';

import '../../database/support/test_db.dart';

void main() {
  late AppDatabase db;
  late RemoteDurationWriter writer;
  late TrackId remote;
  late TrackId local;

  setUp(() async {
    db = openTestDb();
    writer = RemoteDurationWriter(db);
    final plugin = await addSource(db, kind: SourceKind.plugin, root: 'inst');
    remote = TrackId(
      await addTrack(db, plugin, locator: 'r', status: TrackStatus.remote),
    );
    final src = await addSource(db, root: '/music');
    local = TrackId(await addTrack(db, src, locator: 'a.mp3'));
  });
  tearDown(() => db.close());

  Future<int?> durationOf(TrackId id) async =>
      (await db
              .customSelect(
                'SELECT duration_ms FROM tracks WHERE id = ?',
                variables: [Variable.withInt(id.value)],
              )
              .getSingle())
          .read<int?>('duration_ms');

  test('fills an empty remote row', () async {
    await writer.storeIfMissing(remote, 261000);
    expect(await durationOf(remote), 261000);
  });

  test('never overwrites a known value', () async {
    await writer.storeIfMissing(remote, 261000);
    await writer.storeIfMissing(remote, 999000);
    expect(await durationOf(remote), 261000);
  });

  test('never writes a local row', () async {
    await writer.storeIfMissing(local, 261000);
    expect(await durationOf(local), isNull);
  });

  test('ignores zero, negative and absurd lengths', () async {
    await writer.storeIfMissing(remote, 0);
    await writer.storeIfMissing(remote, -5);
    await writer.storeIfMissing(remote, maxStoredDurationMs + 1);
    expect(await durationOf(remote), isNull);
  });

  test('a watching query sees the new duration', () async {
    final seen = db
        .customSelect(
          'SELECT duration_ms FROM tracks WHERE id = ?',
          variables: [Variable.withInt(remote.value)],
          readsFrom: {db.tracks},
        )
        .watchSingle()
        .map((r) => r.read<int?>('duration_ms'));
    final expectation = expectLater(seen, emitsInOrder([null, 120000]));
    await pumpEventQueueOnce();
    await writer.storeIfMissing(remote, 120000);
    await expectation;
  });
}

Future<void> pumpEventQueueOnce() => Future<void>.delayed(Duration.zero);
