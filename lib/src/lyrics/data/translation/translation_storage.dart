import '../../../database/app_database.dart';
import '../../../foundation/domain/stored_data.dart';

/// Cached lyrics translations. Making one again may cost an AI call.
class TranslationStorage implements StoredData {
  TranslationStorage(this._db);

  final AppDatabase _db;

  @override
  String get id => 'lyrics.translations';

  @override
  Future<int> sizeBytes() async {
    final row = await _db
        .customSelect(
          'SELECT COALESCE(SUM('
          'LENGTH(CAST(content_hash AS BLOB)) + '
          'LENGTH(CAST(install_id AS BLOB)) + '
          'LENGTH(CAST(target_lang AS BLOB)) + '
          'COALESCE(LENGTH(CAST(source_lang AS BLOB)), 0) + '
          'LENGTH(CAST(lines_json AS BLOB)) + '
          'LENGTH(CAST(settings_json AS BLOB))), 0) AS bytes '
          'FROM lyrics_translations',
          readsFrom: {_db.lyricsTranslations},
        )
        .getSingle();
    return row.read<int>('bytes');
  }

  @override
  Future<void> clear() => _db.delete(_db.lyricsTranslations).go();
}
