import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/lyrics/data/reading/ai_reading_store.dart';
import 'package:hilody/src/lyrics/data/reading/cached_romanizer.dart';
import 'package:hilody/src/lyrics/data/reading/ruby_json_codec.dart';
import 'package:hilody/src/lyrics/data/translation/translation_cache_store.dart';
import 'package:hilody/src/text/domain/line_reading.dart';

import '../../../database/support/test_db.dart';

const _key = (contentHash: 'h', installId: 'p1', targetLang: 'ja');
final _good = encodeLineReading(const LineReading(text: 'sora'));

void main() {
  late AppDatabase db;
  late AiReadingStore store;

  setUp(() {
    db = openTestDb();
    store = AiReadingStore(db);
  });
  tearDown(() => db.close());

  Future<TranslationWrite> merge(Map<String, String> lines, String settings) =>
      store.mergeChunk(_key, lines, settingsJson: settings, now: 1);

  test('chunks merge, the first settings stay, completing marks it', () async {
    expect(await store.lookup(_key), isNull);
    await merge({'空': _good}, 's1');
    await merge({'海': ''}, 's2');
    var row = (await store.lookup(_key))!;
    expect(row.lines, {'空': _good, '海': ''});
    expect(row.settingsJson, 's1');
    expect(row.complete, isFalse);
    await store.markComplete(_key);
    row = (await store.lookup(_key))!;
    expect(row.complete, isTrue);
  });

  test('a broken value is dropped and the row reads as half done; the good '
      'line beside it stays', () async {
    await db
        .into(db.lyricsReadings)
        .insert(
          LyricsReadingsCompanion.insert(
            contentHash: 'h',
            source: 'p1',
            language: 'ja',
            linesJson: jsonEncode({'空': _good, '海': '{"ruby":1}'}),
            settingsJson: const Value('s1'),
            updatedAt: 1,
          ),
        );
    final row = (await store.lookup(_key))!;
    expect(row.lines, {'空': _good});
    expect(row.complete, isFalse);
  });

  test('the engine rows and the plugin rows of one hash stay apart', () async {
    await db
        .into(db.lyricsReadings)
        .insert(
          LyricsReadingsCompanion.insert(
            contentHash: 'h',
            source: engineReadingSource,
            language: 'ja',
            linesJson: jsonEncode({'空': _good}),
            updatedAt: 1,
          ),
        );
    expect(await store.lookup(_key), isNull);
    expect(await store.newestOther('h', 'ja', excluding: 'p1'), isNull);
    await merge({'海': ''}, 's1');
    final rows = await db.select(db.lyricsReadings).get();
    expect(rows, hasLength(2));
    expect(
      rows.singleWhere((r) => r.source == engineReadingSource).linesJson,
      jsonEncode({'空': _good}),
    );
  });
}
