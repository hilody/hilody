import 'package:drift/drift.dart';

import '../../../database/app_database.dart';
import '../../../database/tables.dart';
import '../../../foundation/domain/stored_data.dart';

/// Regenerable readings only. Kept lyrics own their copy independently.
class ReadingCache implements StoredData {
  ReadingCache(this._db, {required this.onCleared});

  final AppDatabase _db;
  final void Function() onCleared;

  @override
  String get id => 'lyrics.readings';

  @override
  Future<int> sizeBytes() async {
    final row = await _db
        .customSelect(
          'SELECT (SELECT COALESCE(SUM(LENGTH(CAST(lines_json AS BLOB))), 0) '
          'FROM lyrics_readings) + (SELECT COALESCE(SUM('
          'COALESCE(LENGTH(CAST(romanized_text AS BLOB)), 0) + '
          'COALESCE(LENGTH(CAST(romanized_language AS BLOB)), 0) + '
          'COALESCE(LENGTH(CAST(ruby_json AS BLOB)), 0)), 0) '
          'FROM online_lyrics) AS bytes',
          readsFrom: {_db.lyricsReadings, _db.onlineLyrics},
        )
        .getSingle();
    return row.read<int>('bytes');
  }

  @override
  Future<void> clear() async {
    await _db.transaction(() async {
      await _db.delete(_db.lyricsReadings).go();
      await (_db.update(_db.onlineLyrics)..where(
            (t) =>
                t.romanizedText.isNotNull() |
                t.romanizedLanguage.isNotNull() |
                t.rubyJson.isNotNull(),
          ))
          .write(
            const OnlineLyricsCompanion(
              romanizedText: Value(null),
              romanizedLanguage: Value(null),
              rubyJson: Value(null),
            ),
          );
    });
    onCleared();
  }
}
