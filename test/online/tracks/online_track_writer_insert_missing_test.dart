import 'dart:async';

import 'package:drift/drift.dart' show TableUpdate, Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/library/domain/scan/album_grouping.dart';
import 'package:hilody/src/library/domain/scan/read_rules.dart';
import 'package:hilody/src/library/domain/scan/title_language.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/data/tracks/online_track_writer.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/plugins/data/store/plugin_config_store.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';

import '../../database/support/test_db.dart';
import '../../plugins/data/store_test_support.dart';
import 'tracks_test_support.dart';

class _RacingConfig extends PluginConfigStore {
  _RacingConfig(super.db, super.rows);

  Future<void> Function()? before;

  @override
  Future<PluginConfigData> read(String installId) async {
    final run = before;
    before = null;
    await run?.call();
    return super.read(installId);
  }
}

class _CountingDetector implements TitleLanguageDetector {
  final calls = <List<String>>[];

  @override
  Future<List<String?>> detect(List<String> titles) async {
    calls.add(titles);
    return [for (final t in titles) t.contains('English') ? 'eng' : 'vie'];
  }
}

void main() {
  late _CountingDetector detector;
  late AppDatabase db;
  late PluginRows rows;
  late _RacingConfig config;
  late OnlineTrackWriter writer;
  var clock = 1000;
  final id = testInstallId();

  setUp(() {
    clock = 1000;
    detector = _CountingDetector();
    db = openTestDb();
    rows = PluginRows(db, clock: () => clock);
    config = _RacingConfig(db, rows);
    writer = OnlineTrackWriter(
      db,
      rows,
      config,
      storageOf(db),
      detector: detector,
      readRules: () => LibraryReadRules.defaults,
      albumGrouping: () => AlbumGrouping.defaults,
      now: () => clock,
    );
  });

  tearDown(() => db.close());

  Future<Map<String, Object?>> trackRow(int trackId) async =>
      (await db
              .customSelect(
                'SELECT * FROM tracks WHERE id = ?',
                variables: [Variable<int>(trackId)],
              )
              .getSingle())
          .data;

  test(
    'empty list returns [] without throwing, writing or notifying',
    () async {
      final updates = <Set<TableUpdate>>[];
      final sub = db.tableUpdates().listen(updates.add);
      addTearDown(sub.cancel);

      final ids = await writer.insertMissingCards(id, const []);
      await pumpEventQueue();
      expect(ids, isEmpty);
      expect(detector.calls, isEmpty);
      expect(updates, isEmpty);
      expect(await counts(db), (sources: 0, tracks: 0, playlists: 0));
    },
  );

  test('validates count cap, track kind and id shape before writing', () async {
    await installStreaming(rows);
    final existing = await writer.upsertCards(id, [track('ok-1')]);
    expect(existing, hasLength(1));

    expect(
      () => writer.insertMissingCards(id, [
        for (var i = 0; i < maxUpsertCards + 1; i++) track('t-$i'),
      ]),
      throwsArgumentError,
    );
    expect(
      () => writer.insertMissingCards(id, [
        track('ok-1'),
        track('a-1', kind: OnlineCardKind.album),
      ]),
      throwsArgumentError,
    );
    expect(
      () => writer.insertMissingCards(id, [
        track('ok-1'),
        track('https://evil.example.com/song'),
      ]),
      throwsArgumentError,
    );
    expect((await counts(db)).tracks, 1);
  });

  test('inserts missing hidden rows with names, refs and language', () async {
    await installStreaming(rows);
    final updates = <Set<TableUpdate>>[];
    final sub = db.tableUpdates().listen(updates.add);
    addTearDown(sub.cancel);

    final ids = await writer.insertMissingCards(id, [
      track(
        's1',
        title: 'English Song',
        artist: 'Artist One',
        artists: const [CardRef(id: 'ar1', name: 'Artist One')],
        album: const CardRef(id: 'al1', name: 'Album One'),
        duration: const Duration(seconds: 200),
      ),
      track('s2', title: 'Bai Hat'),
    ]);
    await pumpEventQueue();

    expect(ids, hasLength(2));
    final r1 = await trackRow(ids[0].value);
    expect(r1['rel_path'], 's1');
    expect(r1['status'], 'remote');
    expect(r1['in_library'], 0);
    expect(r1['title'], 'English Song');
    expect(r1['language'], 'eng');
    expect(r1['duration_ms'], 200000);
    expect(detector.calls, [
      ['English Song', 'Bai Hat'],
    ]);
    final artists = await db.select(db.trackArtists).get();
    expect(artists.map((a) => a.artistName), ['Artist One']);
    final details = await db.select(db.trackDetails).get();
    expect(details.single.extraTags, contains('al1'));
    expect(updates, isNotEmpty);
  });

  test('all existing: returns ids in card order, leaves rows untouched, skips language and notifyUpdates', () async {
    await installStreaming(rows);
    await writer.addToLibrary(id, [
      track(
        's1',
        title: 'Original One',
        artist: 'Original Artist',
        artists: const [CardRef(id: 'orig-ar', name: 'Original Artist')],
        album: const CardRef(id: 'orig-al', name: 'Original Album'),
      ),
      track('s2', title: 'Original Two'),
    ]);
    final originalIds = await writer.insertMissingCards(id, [
      track('s1'),
      track('s2'),
    ]);
    detector.calls.clear();
    clock = 9999;

    final updates = <Set<TableUpdate>>[];
    final sub = db.tableUpdates().listen(updates.add);
    addTearDown(sub.cancel);

    final returned = await writer.insertMissingCards(id, [
      track(
        's2',
        title: 'Changed Two',
        artist: 'New Artist 2',
        album: const CardRef(id: 'new-al2', name: 'New Album 2'),
      ),
      track(
        's1',
        title: 'Changed One',
        artist: 'New Artist 1',
        artists: const [CardRef(id: 'new-ar', name: 'New Artist 1')],
        album: const CardRef(id: 'new-al1', name: 'New Album 1'),
      ),
      track('s2', title: 'Duplicate Two'),
    ]);
    await pumpEventQueue();

    expect(returned, [originalIds[1], originalIds[0], originalIds[1]]);
    expect(detector.calls, isEmpty);
    expect(updates, isEmpty);

    final row1 = await trackRow(originalIds[0].value);
    expect(row1['title'], 'Original One');
    expect(row1['artist'], 'Original Artist');
    expect(row1['album'], 'Original Album');
    expect(row1['updated_at'], 1000);
    expect(row1['in_library'], 1);

    final artists = await db.select(db.trackArtists).get();
    expect(artists.map((a) => a.artistName), ['Original Artist']);
    final details = await db.select(db.trackDetails).get();
    expect(details.single.extraTags, contains('orig-al'));
    expect(details.single.extraTags, isNot(contains('new-al1')));
  });

  test('mixed existing and missing: inserts only missing, detects language only for missing, returns ids in order', () async {
    await installStreaming(rows);
    final seeded = await writer.upsertCards(id, [
      track(
        's1',
        title: 'Saved Title',
        artist: 'Saved Artist',
        album: const CardRef(id: 'al-saved', name: 'Saved Album'),
      ),
    ]);
    detector.calls.clear();
    clock = 5000;

    final ids = await writer.insertMissingCards(id, [
      track('new-1', title: 'English Fresh'),
      track('s1', title: 'Overwritten Title', artist: 'Other Artist'),
      track('new-1', title: 'Duplicate Fresh'),
      track('new-2', title: 'Second Fresh'),
    ]);

    expect(ids, hasLength(4));
    expect(ids[1], seeded.single);
    expect(ids[0], ids[2]);
    expect(ids[0], isNot(ids[3]));
    expect(detector.calls, [
      ['English Fresh', 'Second Fresh'],
    ]);

    final existingRow = await trackRow(seeded.single.value);
    expect(existingRow['title'], 'Saved Title');
    expect(existingRow['artist'], 'Saved Artist');
    expect(existingRow['album'], 'Saved Album');
    expect(existingRow['updated_at'], 1000);

    final freshRow = await trackRow(ids[0].value);
    expect(freshRow['title'], 'English Fresh');
    expect(freshRow['updated_at'], 5000);
    expect(freshRow['in_library'], 0);
  });

  test('live-plugin check: refuses missing, non-streaming, or changed plugin mid-write', () async {
    await expectLater(
      () => writer.insertMissingCards(id, [track('s1')]),
      throwsA(isA<OnlineWriteRefused>()),
    );

    final lyricsId = testInstallId(2);
    await rows.installOrRevive(
      lyricsId,
      draftOf(packageOf()),
      const PluginSource.file('lyrics.zip'),
    );
    await expectLater(
      () => writer.insertMissingCards(lyricsId, [track('s1')]),
      throwsA(isA<OnlineWriteRefused>()),
    );

    await installStreaming(rows);
    config.before = () => rows.remove(id);
    await expectLater(
      () => writer.insertMissingCards(id, [track('s1')]),
      throwsA(isA<OnlineWriteRefused>()),
    );
    expect((await counts(db)).tracks, 0);
  });

  test('audit 04-11: shared linkRuleOf strips user config and storage secrets on insertMissingCards and upsertCards', () async {
    await installStreaming(
      rows,
      manifest: streamingWith(
        hosts: const ['cdn.example.com'],
        config: const {
          'apiKey': {'title': 'API key', 'mode': 'input', 'format': 'text'},
        },
      ),
    );
    await config.setValue(id, 'apiKey', 'secret-user-key');
    await putStorage(db, id, '{"session":"stored-secret-val"}');

    final missingIds = await writer.insertMissingCards(id, [
      track(
        's1',
        artworkUrl: 'https://cdn.example.com/secret-user-key/art.jpg',
        webUrl: 'https://cdn.example.com/stored-secret-val/page',
      ),
    ]);
    final row1 = await trackRow(missingIds.single.value);
    expect(row1['cover_url'], isNull);
    expect(row1['web_url'], isNull);

    final upsertedIds = await writer.upsertCards(id, [
      track(
        's2',
        artworkUrl: 'https://cdn.example.com/stored-secret-val/art.jpg',
        webUrl: 'https://cdn.example.com/ok/page',
      ),
    ]);
    final row2 = await trackRow(upsertedIds.single.value);
    expect(row2['cover_url'], isNull);
    expect(row2['web_url'], 'https://cdn.example.com/ok/page');
  });

  test('race: concurrent save between outer and in-transaction read keeps saved row untouched and single', () async {
    await installStreaming(rows);
    late List<TrackId> racedIds;
    config.before = () async {
      racedIds = await writer.upsertCards(id, [
        track(
          's1',
          title: 'Racer Title',
          artist: 'Racer Artist',
          artists: const [CardRef(id: 'racer-ar', name: 'Racer Artist')],
          album: const CardRef(id: 'racer-al', name: 'Racer Album'),
        ),
      ]);
      clock = 5000;
    };

    final ids = await writer.insertMissingCards(id, [
      track(
        's1',
        title: 'AI Title',
        artist: 'AI Artist',
        artists: const [CardRef(id: 'ai-ar', name: 'AI Artist')],
        album: const CardRef(id: 'ai-al', name: 'AI Album'),
      ),
    ]);

    expect(ids, racedIds);
    expect((await counts(db)).tracks, 1);
    final row = await trackRow(racedIds.single.value);
    expect(row['title'], 'Racer Title');
    expect(row['artist'], 'Racer Artist');
    expect(row['album'], 'Racer Album');
    expect(row['updated_at'], 1000);
    final artists = await db.select(db.trackArtists).get();
    expect(artists.map((a) => a.artistName), ['Racer Artist']);
    final details = await db.select(db.trackDetails).get();
    expect(details.single.extraTags, contains('racer-al'));
    expect(details.single.extraTags, isNot(contains('ai-al')));
  });

  test(
    'cancel during preparation read rolls back and writes or notifies nothing',
    () async {
      await installStreaming(rows);
      final updates = <Set<TableUpdate>>[];
      final sub = db.tableUpdates().listen(updates.add);
      addTearDown(sub.cancel);

      final reachedConfig = Completer<void>();
      final releaseConfig = Completer<void>();
      config.before = () {
        reachedConfig.complete();
        return releaseConfig.future;
      };

      var cancelled = false;
      final writeFuture = writer.insertMissingCards(id, [
        track('s-cancel-1', title: 'Cancel Me'),
      ], cancelled: () => cancelled);

      await reachedConfig.future;
      cancelled = true;
      releaseConfig.complete();

      await expectLater(writeFuture, throwsA(isA<OnlineWriteCancelled>()));
      await pumpEventQueue();
      expect(await counts(db), (sources: 0, tracks: 0, playlists: 0));
      expect(updates, isEmpty);
    },
  );

  test(
    'cancel inside transaction after preparation rolls back and writes nothing',
    () async {
      await installStreaming(rows);
      final updates = <Set<TableUpdate>>[];
      final sub = db.tableUpdates().listen(updates.add);
      addTearDown(sub.cancel);

      // Flip cancelled on the 7th check (inside the transaction, after
      // preparation reads have all passed).
      var checks = 0;
      await expectLater(
        writer.insertMissingCards(id, [
          track('s-cancel-tx', title: 'Cancel Tx'),
        ], cancelled: () => ++checks >= 7),
        throwsA(isA<OnlineWriteCancelled>()),
      );
      await pumpEventQueue();
      expect(checks, greaterThanOrEqualTo(7));
      expect(await counts(db), (sources: 0, tracks: 0, playlists: 0));
      expect(updates, isEmpty);
    },
  );
}
