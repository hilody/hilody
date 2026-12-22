import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:logging/logging.dart';

import '../../../database/app_database.dart';
import '../../../database/tables.dart';
import '../../../foundation/async/cancel_token.dart';
import '../../../text/domain/romanizer.dart';
import 'ruby_json_codec.dart';

final _log = Logger('hilody.lyrics.reading_cache');

/// `lyrics_readings.source` of the on-device engine.
const engineReadingSource = 'engine';

/// A [Romanizer] that keeps what [engine] read in `lyrics_readings`, keyed by
/// the texts and their language (not by a song: any text can be read).
///
/// A row of another engine or dictionary version is read again, except when
/// that cannot be done as well: its dictionary is gone or the read fails, and
/// then the row stays in use.
class CachedRomanizer implements Romanizer {
  CachedRomanizer({
    required this.engine,
    required this.db,
    required this.engineVersion,
    required this.dictVersion,
    required this.now,
  });

  final Romanizer engine;
  final AppDatabase db;
  final String engineVersion;

  /// Installed dictionary of a language, null without a usable one.
  final String? Function(ReadingLang) dictVersion;
  final int Function() now;

  @override
  Future<ReadingBatch> read(
    List<String> texts,
    ReadingLang lang, {
    CancelToken? cancel,
  }) async {
    // Encoded, not joined: a text may hold a newline itself.
    final hash = sha256.convert(utf8.encode(jsonEncode(texts))).toString();
    final dict = lang.needsDictionary ? dictVersion(lang) : null;
    final row = await _row(hash, lang);
    final lines = row == null ? null : decodeReadingLines(row.linesJson);
    final stored = lines == null
        ? null
        : ReadingBatch(lines: lines, usedDictionary: row!.dictVersion != null);
    if (stored != null &&
        ((row!.engineVersion == engineVersion && row.dictVersion == dict) ||
            (row.dictVersion != null && dict == null))) {
      return stored;
    }

    final ReadingBatch batch;
    try {
      batch = await engine.read(texts, lang, cancel: cancel);
    } on Object catch (e) {
      if (stored == null) rethrow;
      _log.warning('kept the stored reading: ${e.runtimeType}');
      return stored;
    }
    if (cancel?.isCancelled ?? false) return batch;
    // Read without its dictionary: worse than what may be stored.
    if (lang.needsDictionary && (!batch.usedDictionary || dict == null)) {
      return stored ?? batch;
    }
    await _put(hash, lang, batch, dict);
    return batch;
  }

  Future<LyricsReadingRow?> _row(String hash, ReadingLang lang) async {
    try {
      return await (db.select(db.lyricsReadings)..where(
            (t) =>
                t.contentHash.equals(hash) &
                t.source.equals(engineReadingSource) &
                t.language.equals(lang.bcp47),
          ))
          .getSingleOrNull();
    } on Object catch (e) {
      _log.warning('cache read failed: ${e.runtimeType}');
      return null;
    }
  }

  Future<void> _put(
    String hash,
    ReadingLang lang,
    ReadingBatch batch,
    String? dict,
  ) async {
    final json = encodeReadingLines(batch.lines);
    if (json == null) return;
    try {
      await db
          .into(db.lyricsReadings)
          .insertOnConflictUpdate(
            LyricsReadingsCompanion.insert(
              contentHash: hash,
              source: engineReadingSource,
              language: lang.bcp47,
              linesJson: json,
              engineVersion: Value(engineVersion),
              dictVersion: Value(dict),
              updatedAt: now(),
            ),
          );
    } on Object catch (e) {
      _log.warning('cache write failed: ${e.runtimeType}');
    }
  }
}
