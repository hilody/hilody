import '../../../database/app_database.dart';
import '../../../foundation/domain/stored_data.dart';

/// Lyrics found online, with the "no lyrics" answers. Kept lyrics are another
/// table and stay. The transliteration columns belong to `ReadingCache`.
class OnlineLyricsStorage implements StoredData {
  OnlineLyricsStorage(this._db);

  final AppDatabase _db;

  @override
  String get id => 'lyrics.online';

  @override
  Future<int> sizeBytes() async {
    final row = await _db
        .customSelect(
          'SELECT COALESCE(SUM('
          'LENGTH(CAST(cache_key AS BLOB)) + '
          'LENGTH(CAST(provider_id AS BLOB)) + '
          'LENGTH(CAST(status AS BLOB)) + '
          'COALESCE(LENGTH(CAST(remote_id AS BLOB)), 0) + '
          'COALESCE(LENGTH(CAST(romanized_text AS BLOB)), 0) + '
          'COALESCE(LENGTH(CAST(romanized_language AS BLOB)), 0) + '
          'COALESCE(LENGTH(CAST(ruby_json AS BLOB)), 0) + '
          'COALESCE(LENGTH(CAST(synced_text AS BLOB)), 0) + '
          'COALESCE(LENGTH(CAST(plain_text AS BLOB)), 0)), 0) AS bytes '
          'FROM online_lyrics',
          readsFrom: {_db.onlineLyrics},
        )
        .getSingle();
    return row.read<int>('bytes');
  }

  @override
  Future<void> clear() async {
    await _db.delete(_db.onlineLyrics).go();
    await _db.delete(_db.lyricsPins).go();
  }
}
