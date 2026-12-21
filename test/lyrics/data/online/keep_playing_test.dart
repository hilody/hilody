import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/lyrics/data/lyrics_choice_store.dart';
import 'package:hilody/src/lyrics/data/online/online_cache_store.dart';
import 'package:hilody/src/lyrics/data/online/online_lyrics_commands.dart';
import 'package:hilody/src/lyrics/data/online/online_row_mapper.dart';
import 'package:hilody/src/lyrics/data/online/pin_store.dart';
import 'package:hilody/src/lyrics/data/online/reject_store.dart';
import 'package:hilody/src/lyrics/data/online/store_result.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/online/online_resolution.dart';
import 'package:hilody/src/lyrics/domain/online/source_item.dart';
import 'package:hilody/src/media/domain/track_id.dart';

import '../../../database/support/test_db.dart';
import '../../support/online_lookup_rig.dart'
    show fakeSource, inlineLyrics, ownItem, ownSource;

void main() {
  late AppDatabase db;
  late TrackId track;
  late OnlineLyricsCommands commands;
  late PinStore pins;
  late OnlineCacheStore cache;
  late RejectStore rejects;
  Future<void> Function()? duringPrepare;
  ({SourceItem item, String name})? own;

  setUp(() async {
    db = openTestDb();
    duringPrepare = null;
    track = TrackId(await addTrack(db, await addSource(db), locator: 'a.flac'));
    pins = PinStore(db);
    cache = OnlineCacheStore(db);
    rejects = RejectStore(db);
    own = (item: ownItem, name: 'Own');
    commands = OnlineLyricsCommands(
      db: db,
      pins: pins,
      cache: cache,
      rejects: rejects,
      now: () => 5000,
      shownOnline: (_) => null,
      cacheKeyOf: (_, _) => null,
      onRejected: (_) {},
      playingOf: (_) => own,
      run: <R>(f) async {
        await duringPrepare?.call();
        return await f();
      },
    );
  });
  tearDown(() => db.close());

  Future<void> cached() => cache.putFound(
    ownItem.cacheKey,
    ownItem.installId,
    remoteId: ownItem.itemId,
    syncedText: inlineLyrics,
    now: 1000,
  );

  Future<String?> choice() async {
    final row = await db
        .customSelect(
          'SELECT mode FROM track_lyrics_choices WHERE track_id = ?',
          variables: [Variable.withInt(track.value)],
        )
        .getSingleOrNull();
    return row?.read<String>('mode');
  }

  test('keeps the cached lyrics of the own source, no run', () async {
    await cached();
    expect(await commands.keepPlaying(track), StoreResult.stored);
    final pin = await pins.read(track);
    expect(pin!.providerId, 'own');
    expect(pin.providerName, 'Own');
    expect(pin.remoteId, 'item-1');
    expect(pin.syncedText, inlineLyrics);
  });

  for (final (name, set) in <(String, Future<void> Function())>[
    ('off', () => setLyricsOff(db, track, now: 1)),
    ('file', () => setLyricsFile(db, track, now: 1)),
  ]) {
    for (final change in ['deleted', 'miss']) {
      test(
        'S2: keeps "$name" when found becomes $change during prepare',
        () async {
          await cached();
          expect(await commands.keepPlaying(track), StoreResult.stored);
          await set();
          await cache.putFound(
            ownItem.cacheKey,
            ownItem.installId,
            remoteId: ownItem.itemId,
            plainText: 'x' * 20000,
            now: 2000,
          );
          duringPrepare = () async {
            if (change == 'deleted') {
              await cache.deleteRow(ownItem.cacheKey, ownItem.installId);
            } else {
              await cache.putNotFound(
                ownItem.cacheKey,
                ownItem.installId,
                now: 3000,
              );
            }
          };
          expect(await commands.keepPlaying(track), StoreResult.notStored);
          expect(await choice(), name);
          expect((await pins.read(track))!.syncedText, inlineLyrics);
        },
      );
    }

    test('drops the choice "$name" in the same step', () async {
      await cached();
      await set();
      expect(await choice(), isNotNull);
      expect(await commands.keepPlaying(track), StoreResult.stored);
      expect(await choice(), isNull);
    });
  }

  test('lyrics the track refused before are kept and shown', () async {
    await cached();
    await rejects.add(
      track,
      providerId: 'own',
      remoteId: 'item-1',
      contentHash: null,
      now: 1,
    );
    expect(await commands.keepPlaying(track), StoreResult.stored);
    final pin = await pickOfRow((await pins.read(track))!, <R>(f) async => f());
    final r = resolveTrackLyrics(
      choice: null,
      pin: pin,
      local: null,
      cache: const [],
      sources: [fakeSource('a'), ownSource()],
      autoOn: true,
      autoSearchable: true,
      now: DateTime.utc(2026),
    );
    expect(r.state, isA<LyricsShown>());
    expect(r.sourcesToAsk, isEmpty);
  });

  test(
    'cache row gone but the pin is the source copy: only the choice goes',
    () async {
      await cached();
      await commands.keepPlaying(track);
      await cache.deleteRow(ownItem.cacheKey, ownItem.installId);
      await setLyricsOff(db, track, now: 2);
      expect(await commands.keepPlaying(track), StoreResult.stored);
      expect(await choice(), isNull);
      expect((await pins.read(track))!.providerId, 'own');
    },
  );

  test('nothing to keep: not stored, the choice stays', () async {
    await setLyricsOff(db, track, now: 2);
    expect(await commands.keepPlaying(track), StoreResult.notStored);
    expect(await choice(), isNotNull);
    expect(await pins.read(track), isNull);
  });

  test('a pin of another source is not the source copy', () async {
    await pins.put(
      track,
      providerId: 'lrclib',
      providerName: 'L',
      remoteId: 'x',
      syncedText: inlineLyrics,
      now: 1,
    );
    expect(await commands.keepPlaying(track), StoreResult.notStored);
    expect((await pins.read(track))!.providerId, 'lrclib');
  });

  test('a miss row is nothing to keep', () async {
    await cache.putNotFound(ownItem.cacheKey, ownItem.installId, now: 1000);
    expect(await commands.keepPlaying(track), StoreResult.notStored);
  });

  test('no own source: not stored', () async {
    own = null;
    await cached();
    expect(await commands.keepPlaying(track), StoreResult.notStored);
  });

  test('the source is read at the call: the modal may close at once', () async {
    await cached();
    final call = commands.keepPlaying(track);
    own = null; // the modal closed in the same turn
    expect(await call, StoreResult.stored);
  });
}
