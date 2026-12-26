import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/lyrics/data/lyrics_choice_store.dart';
import 'package:hilody/src/lyrics/data/online/online_cache_store.dart';
import 'package:hilody/src/lyrics/data/online/online_lyrics_commands.dart';
import 'package:hilody/src/lyrics/data/online/pin_store.dart';
import 'package:hilody/src/lyrics/data/online/reject_store.dart';
import 'package:hilody/src/lyrics/data/online/store_result.dart';
import 'package:hilody/src/lyrics/domain/lyrics_content_hash.dart';
import 'package:hilody/src/lyrics/domain/online/lyrics_candidate.dart';
import 'package:hilody/src/lyrics/domain/online/online_lyrics_ref.dart';
import 'package:hilody/src/lyrics/domain/online/online_text.dart';
import 'package:hilody/src/media/domain/track_id.dart';

import '../../../database/support/test_db.dart';
import '../../support/online_lookup_rig.dart' show inlineLyrics;

void main() {
  late AppDatabase db;
  late TrackId track;
  late OnlineLyricsCommands commands;
  late PinStore pins;
  late OnlineCacheStore cache;
  late RejectStore rejects;
  OnlineLyricsRef? shown;
  final rejectedTracks = <TrackId>[];

  setUp(() async {
    db = openTestDb();
    track = TrackId(await addTrack(db, await addSource(db), locator: 'a.flac'));
    pins = PinStore(db);
    cache = OnlineCacheStore(db);
    rejects = RejectStore(db);
    shown = null;
    rejectedTracks.clear();
    commands = OnlineLyricsCommands(
      db: db,
      pins: pins,
      cache: cache,
      rejects: rejects,
      now: () => 5000,
      shownOnline: (_) => shown,
      cacheKeyOf: (_, provider) => provider == 'own' ? 'item-key' : 'key',
      onRejected: rejectedTracks.add,
      playingOf: (_) => null,
      run: <R>(f) async => await f(),
    );
  });
  tearDown(() => db.close());

  LyricsCandidate result({LyricsBody? body}) => LyricsCandidate(
    providerId: 'p',
    remoteId: 'r1',
    title: 'Song',
    artist: 'Artist',
    duration: const Duration(seconds: 200),
    body: body ?? const LyricsBody(syncedLrc: inlineLyrics),
  );

  OnlineLyricsRef ref(OnlineHow how) => OnlineLyricsRef(
    providerId: 'p',
    providerName: 'P',
    remoteId: 'r1',
    how: how,
  );

  Future<void> cached() => cache.putFound(
    'key',
    'p',
    remoteId: 'r1',
    syncedText: inlineLyrics,
    remoteDurationMs: 200000,
    now: 1000,
  );

  test('keep pins the fetched text and drops a file choice', () async {
    await setLyricsFile(db, track, now: 1);
    expect(
      await commands.keep(track, result(), providerName: 'P'),
      StoreResult.stored,
    );
    final pin = (await pins.read(track))!;
    expect(
      (pin.providerId, pin.providerName, pin.remoteId, pin.syncedText),
      ('p', 'P', 'r1', inlineLyrics),
    );
    expect(pin.remoteDurationMs, 200000);
    expect(await db.select(db.trackLyricsChoices).get(), isEmpty);
  });

  test(
    'keep leaves an off choice alone and refuses a result with no lyrics',
    () async {
      await setLyricsOff(db, track, now: 1);
      await commands.keep(track, result(), providerName: 'P');
      expect(await db.select(db.trackLyricsChoices).get(), hasLength(1));
      expect(
        await commands.keep(
          track,
          result(body: const LyricsBody()),
          providerName: 'P',
        ),
        StoreResult.notStored,
      );
      expect(
        await commands.keep(const TrackId(9999), result(), providerName: 'P'),
        StoreResult.notStored,
      );
    },
  );

  test(
    'keepAuto pins the cached copy with the source name it has now',
    () async {
      await cached();
      shown = ref(OnlineHow.auto);
      expect(await commands.keepAuto(track), StoreResult.stored);
      final pin = (await pins.read(track))!;
      expect((pin.providerName, pin.syncedText), ('P', inlineLyrics));
      // The kept copy cannot be kept again from the cache path.
      shown = ref(OnlineHow.kept);
      expect(await commands.keepAuto(track), StoreResult.notStored);
    },
  );

  test('keepAuto refuses when the cache row was replaced by another remote id or a miss', () async {
    await cached();
    // Shown points at r1, while the cache row under the same key/provider now
    // holds r2.
    await cache.putFound(
      'key',
      'p',
      remoteId: 'r2',
      plainText: 'different lyrics',
      now: 2000,
    );
    shown = ref(OnlineHow.auto);
    expect(await commands.keepAuto(track), StoreResult.notStored);
    expect(await pins.read(track), isNull);

    // Replacing with not_found also refuses.
    await cache.putNotFound('key', 'p', now: 3000);
    expect(await commands.keepAuto(track), StoreResult.notStored);
    expect(await pins.read(track), isNull);
  });

  test(
    'reject: reject row, cache row gone, the lookup told; pin untouched',
    () async {
      await cached();
      await commands.keep(track, result(), providerName: 'P');
      shown = ref(OnlineHow.auto);
      await commands.reject(track);
      final row = (await rejects.list(track)).single;
      expect((row.providerId, row.remoteId), ('p', 'r1'));
      expect(
        row.contentHash,
        lyricsContentHash(parseOnlineText(synced: inlineLyrics)!.lines),
      );
      expect(await cache.readFresh('key', now: 6000), isEmpty);
      expect(await pins.read(track), isNotNull);
      expect(rejectedTracks, [track]);
    },
  );

  test(
    'reject of the kept copy deletes the pin and the same cache row',
    () async {
      await cached();
      await commands.keep(track, result(), providerName: 'P');
      shown = ref(OnlineHow.kept);
      await commands.reject(track);
      expect(await pins.read(track), isNull);
      expect(await cache.readFresh('key', now: 6000), isEmpty);
      expect(await rejects.list(track), hasLength(1));
    },
  );

  test('reject keeps a cache row of another result of that source', () async {
    await cache.putFound(
      'key',
      'p',
      remoteId: 'other',
      syncedText: inlineLyrics,
      now: 1000,
    );
    await commands.keep(track, result(), providerName: 'P');
    shown = ref(OnlineHow.kept);
    await commands.reject(track);
    expect(await cache.readFresh('key', now: 6000), hasLength(1));
  });

  test('reject with nothing online shown does nothing', () async {
    await commands.reject(track);
    expect(await rejects.list(track), isEmpty);
    expect(rejectedTracks, isEmpty);
  });

  test('a copy kept while the refusal hashes stays', () async {
    final long = List.filled(1000, '[00:01.00]a long enough line').join('\n');
    var keepNewer = false;
    final racing = OnlineLyricsCommands(
      db: db,
      pins: pins,
      cache: cache,
      rejects: rejects,
      now: () => 5000,
      shownOnline: (_) => shown,
      cacheKeyOf: (_, _) => 'key',
      onRejected: rejectedTracks.add,
      playingOf: (_) => null,
      run: <R>(f) async {
        if (keepNewer) {
          keepNewer = false;
          await pins.put(
            track,
            providerId: 'p',
            providerName: 'P',
            remoteId: 'r2',
            plainText: 'newer',
            now: 6000,
          );
        }
        return f();
      },
    );
    await racing.keep(
      track,
      result(body: LyricsBody(syncedLrc: long)),
      providerName: 'P',
    );
    shown = ref(OnlineHow.kept);
    keepNewer = true;
    expect(await racing.reject(track), StoreResult.notStored);
    expect((await pins.read(track))!.remoteId, 'r2');
    expect(await rejects.list(track), isEmpty);
    expect(rejectedTracks, isEmpty);
  });

  test('reject refuses nothing when another copy is kept by now', () async {
    await pins.put(
      track,
      providerId: 'p',
      providerName: 'P',
      remoteId: 'r2',
      plainText: 'newer',
      now: 1000,
    );
    shown = ref(OnlineHow.kept);
    expect(await commands.reject(track), StoreResult.notStored);
    expect((await pins.read(track))!.remoteId, 'r2');
    expect(await rejects.list(track), isEmpty);
    expect(rejectedTracks, isEmpty);
  });

  test('reject takes no text from a cache row of another result', () async {
    await cache.putFound(
      'key',
      'p',
      remoteId: 'r2',
      syncedText: inlineLyrics,
      now: 1000,
    );
    shown = ref(OnlineHow.auto);
    expect(await commands.reject(track), StoreResult.stored);
    final row = (await rejects.list(track)).single;
    expect((row.remoteId, row.contentHash), ('r1', null));
    expect(await cache.readFresh('key', now: 6000), hasLength(1));
  });

  group('the track own source', () {
    OnlineLyricsRef ownRef(OnlineHow how) => OnlineLyricsRef(
      providerId: 'own',
      providerName: 'Own',
      remoteId: 'item1',
      how: how,
      fromPlaying: true,
    );

    Future<void> ownCached() => cache.putFound(
      'item-key',
      'own',
      remoteId: 'item1',
      syncedText: inlineLyrics,
      now: 1000,
    );

    test('keep stores the copy found under the item key', () async {
      await ownCached();
      shown = ownRef(OnlineHow.auto);
      expect(await commands.keepAuto(track), StoreResult.stored);
      final pin = (await pins.read(track))!;
      expect((pin.providerId, pin.remoteId), ('own', 'item1'));
    });

    test(
      'reject refuses the text and keeps the row, and tells the lookup',
      () async {
        await ownCached();
        shown = ownRef(OnlineHow.auto);
        await commands.reject(track);
        final row = (await rejects.list(track)).single;
        expect((row.providerId, row.remoteId), ('own', 'item1'));
        expect(
          row.contentHash,
          lyricsContentHash(parseOnlineText(synced: inlineLyrics)!.lines),
        );
        expect(await cache.readFresh('item-key', now: 6000), hasLength(1));
        expect(rejectedTracks, [track]);
      },
    );
  });

  test('useFile and useOnline write the choice', () async {
    await commands.useFile(track);
    expect((await db.select(db.trackLyricsChoices).get()).single.mode, 'file');
    await commands.useOnline(track);
    expect(await db.select(db.trackLyricsChoices).get(), isEmpty);
  });
}
