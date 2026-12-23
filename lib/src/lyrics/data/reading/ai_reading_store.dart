import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:logging/logging.dart';

import '../../../database/app_database.dart';
import '../../../database/tables.dart';
import '../translation/translation_cache_store.dart';
import 'ruby_json_codec.dart';

final _log = Logger('ai_reading_store');

/// The AI plugin readings in `lyrics_readings`, in the shape the job engine
/// reads: `source` is the plugin's `install_id`, `language` the lyrics'. A
/// value of `lines_json` is one `encodeLineReading`, or `''` for a line the
/// plugin answered unusably (not asked again). Safe to drop.
class AiReadingStore implements TranslationCacheStore {
  AiReadingStore(this._db);

  final AppDatabase _db;

  $LyricsReadingsTable get _t => _db.lyricsReadings;

  Expression<bool> _isKey(TranslationKey key) =>
      _t.contentHash.equals(key.contentHash) &
      _t.source.equals(key.installId) &
      _t.language.equals(key.targetLang);

  Future<LyricsReadingRow?> _row(TranslationKey key) =>
      (_db.select(_t)..where((t) => _isKey(key))).getSingleOrNull();

  /// The values of [row] that still decode, and whether that is all of them.
  static ({Map<String, String> lines, bool whole}) _read(LyricsReadingRow row) {
    final raw = decodeCachedLines(row.linesJson);
    if (raw == null) return (lines: const {}, whole: false);
    final lines = {
      for (final MapEntry(:key, :value) in raw.entries)
        if (value.isEmpty || decodeLineReading(key, value) != null) key: value,
    };
    return (lines: lines, whole: lines.length == raw.length);
  }

  @override
  Future<TranslationCacheRow?> lookup(TranslationKey key) async {
    try {
      final row = await _row(key);
      if (row == null) return null;
      final (:lines, :whole) = _read(row);
      return TranslationCacheRow(
        key: key,
        sourceLang: null,
        lines: lines,
        settingsJson: row.settingsJson ?? '',
        complete: row.complete && whole,
        createdAt: row.updatedAt,
      );
    } on Object catch (e) {
      _log.warning('Reading cache read failed: ${e.runtimeType}');
      rethrow;
    }
  }

  /// Another plugin's reading is never shown for the chosen one.
  @override
  Future<TranslationCacheRow?> newestOther(
    String contentHash,
    String targetLang, {
    required String excluding,
  }) async => null;

  @override
  Future<TranslationWrite> mergeChunk(
    TranslationKey key,
    Map<String, String> lines, {
    required String settingsJson,
    required int now,
  }) async {
    try {
      return await _db.transaction(() async {
        final existing = await _row(key);
        final old = existing == null ? null : _read(existing).lines;
        return _write(
          key,
          {...?old, ...lines},
          // The first chunk's settings stay, as for a translation.
          settingsJson: old == null || old.isEmpty
              ? settingsJson
              : existing!.settingsJson ?? settingsJson,
          complete: false,
          now: now,
        );
      });
    } on Object catch (e) {
      _log.warning('Reading cache write failed: ${e.runtimeType}');
      return TranslationWrite.failed;
    }
  }

  @override
  Future<TranslationWrite> markComplete(
    TranslationKey key, {
    String? sourceLang,
  }) async {
    try {
      final n = await (_db.update(_t)..where((t) => _isKey(key))).write(
        const LyricsReadingsCompanion(complete: Value(true)),
      );
      return n == 0 ? TranslationWrite.missing : TranslationWrite.stored;
    } on Object catch (e) {
      _log.warning('Reading cache write failed: ${e.runtimeType}');
      return TranslationWrite.failed;
    }
  }

  @override
  Future<TranslationWrite> replace(TranslationCacheRow row) async {
    try {
      return await _write(
        row.key,
        row.lines,
        settingsJson: row.settingsJson,
        complete: row.complete,
        now: row.createdAt,
      );
    } on Object catch (e) {
      _log.warning('Reading cache write failed: ${e.runtimeType}');
      return TranslationWrite.failed;
    }
  }

  Future<TranslationWrite> _write(
    TranslationKey key,
    Map<String, String> lines, {
    required String settingsJson,
    required bool complete,
    required int now,
  }) async {
    final json = jsonEncode(lines);
    if (json.length > ReadingLimits.maxLinesJsonLength) {
      return TranslationWrite.tooLarge;
    }
    await _db
        .into(_t)
        .insertOnConflictUpdate(
          LyricsReadingsCompanion.insert(
            contentHash: key.contentHash,
            source: key.installId,
            language: key.targetLang,
            linesJson: json,
            settingsJson: Value(settingsJson),
            complete: Value(complete),
            updatedAt: now,
          ),
        );
    return TranslationWrite.stored;
  }
}
