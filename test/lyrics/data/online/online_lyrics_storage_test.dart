import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/lyrics/data/online/online_lyrics_storage.dart';
import 'package:hilody/src/lyrics/data/reading/reading_cache.dart';

import '../../../database/support/test_db.dart';

void main() {
  late AppDatabase db;
  late OnlineLyricsStorage storage;

  setUp(() {
    db = openTestDb();
    storage = OnlineLyricsStorage(db);
  });
  tearDown(() => db.close());

  Future<void> addFound() => db
      .into(db.onlineLyrics)
      .insert(
        OnlineLyricsCompanion.insert(
          cacheKey: 'key',
          providerId: 'p1',
          status: OnlineLyricsStatus.found,
          remoteId: const Value('r1'),
          syncedText: const Value('[00:01]空'),
          plainText: const Value('空'),
          romanizedText: const Value('sora'),
          romanizedLanguage: const Value('ja'),
          rubyJson: const Value('{}'),
          fetchedAt: 1,
        ),
      );

  // key 3, p1 2, found 5, r1 2, synced 10, plain 3 bytes.
  const rowBytes = 25;

  test('measures without the transliteration columns', () async {
    expect(await storage.sizeBytes(), 0);
    await addFound();
    expect(await storage.sizeBytes(), rowBytes);
  });

  test('clearing keeps the kept lyrics and the other caches', () async {
    await addFound();
    final track = await addTrack(db, await addSource(db), locator: 'a.mp3');
    await db
        .into(db.lyricsPins)
        .insert(
          LyricsPinsCompanion.insert(
            trackId: Value(track),
            uid: 'pin:1',
            providerId: 'p1',
            providerName: 'P',
            remoteId: 'r1',
            plainText: const Value('kept'),
            pinnedAt: 1,
            updatedAt: 1,
          ),
        );
    await db
        .into(db.lyricsReadings)
        .insert(
          LyricsReadingsCompanion.insert(
            contentHash: 'h',
            source: 's',
            language: 'ja',
            linesJson: '{}',
            updatedAt: 1,
          ),
        );
    await storage.clear();
    expect(await storage.sizeBytes(), 0);
    expect(await db.select(db.lyricsPins).get(), hasLength(1));
    expect(await ReadingCache(db, onCleared: () {}).sizeBytes(), 2);
  });
}
