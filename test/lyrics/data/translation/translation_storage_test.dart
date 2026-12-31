import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/lyrics/data/translation/translation_storage.dart';

import '../../../database/support/test_db.dart';

void main() {
  late AppDatabase db;
  late TranslationStorage storage;

  setUp(() {
    db = openTestDb();
    storage = TranslationStorage(db);
  });
  tearDown(() => db.close());

  test('measures and clears translations, not transliterations', () async {
    expect(await storage.sizeBytes(), 0);
    await db
        .into(db.lyricsTranslations)
        .insert(
          LyricsTranslationsCompanion.insert(
            contentHash: 'h',
            installId: 'p1',
            targetLang: 'ja',
            linesJson: '{"a":"空"}',
            settingsJson: '{}',
            createdAt: 1,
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
    // h 1, p1 2, ja 2, lines 11, settings 2 bytes.
    expect(await storage.sizeBytes(), 18);
    await storage.clear();
    expect(await storage.sizeBytes(), 0);
    expect(await db.select(db.lyricsReadings).get(), hasLength(1));
  });
}
