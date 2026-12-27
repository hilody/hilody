import 'dart:async';

import 'package:drift/drift.dart';

import '../../../database/app_database.dart';
import '../../../database/tables.dart';
import '../../domain/online/online_resolution.dart' show notFoundTtl;
import '../../domain/online/source_order.dart';
import '../lyrics_parse_jobs.dart';
import 'store_result.dart';

/// Rows and bytes of the cached lyrics of one plugin.
typedef CacheStats = ({int rows, int bytes});

/// The lookup cache: what each source answered for a song key. Safe to drop.
class OnlineCacheStore {
  OnlineCacheStore(this._db);

  final AppDatabase _db;

  /// Counting the whole table holds the only database connection too long.
  static const historyRows = 2000;

  /// Caches the result [remoteId] of [providerId] for [cacheKey], replacing
  /// an older answer (including clearing any prior romanized/ruby columns).
  /// [StoreResult.notStored] for a result with no text and not instrumental,
  /// or a text over 1 MiB (never cached).
  Future<StoreResult> putFound(
    String cacheKey,
    String providerId, {
    required String remoteId,
    String? syncedText,
    String? plainText,
    bool instrumental = false,
    int? remoteDurationMs,
    String? romanizedText,
    String? romanizedLanguage,
    String? rubyJson,
    required int now,
    IsolateRunner run = runInIsolate,
    PreparedLyricsPayload? prepared,
  }) async {
    final payload =
        prepared ??
        await prepareLyricsPayload(
          syncedText: syncedText,
          plainText: plainText,
          instrumental: instrumental,
          romanizedText: romanizedText,
          romanizedLanguage: romanizedLanguage,
          rubyJson: rubyJson,
          run: run,
        );
    if (payload == null || !payload.isUsable) {
      return StoreResult.notStored;
    }
    await _db
        .into(_db.onlineLyrics)
        .insertOnConflictUpdate(
          OnlineLyricsCompanion.insert(
            cacheKey: cacheKey,
            providerId: providerId,
            status: OnlineLyricsStatus.found,
            remoteId: Value(remoteId),
            syncedText: Value(payload.syncedText),
            plainText: Value(payload.plainText),
            instrumental: Value(payload.instrumental),
            remoteDurationMs: Value(remoteDurationMs),
            romanizedText: Value(payload.romanizedText),
            romanizedLanguage: Value(payload.romanizedLanguage),
            rubyJson: Value(payload.rubyJson),
            fetchedAt: now,
          ),
        );
    return StoreResult.stored;
  }

  /// Records that [providerId] has nothing for [cacheKey]; trusted for
  /// [notFoundTtl]. Only for a real "no match": a failure is never cached.
  /// Explicitly clears all body and reading columns so replacing an older
  /// `found` row satisfies the table CHECK constraint.
  Future<void> putNotFound(
    String cacheKey,
    String providerId, {
    required int now,
  }) => _db
      .into(_db.onlineLyrics)
      .insertOnConflictUpdate(
        OnlineLyricsCompanion.insert(
          cacheKey: cacheKey,
          providerId: providerId,
          status: OnlineLyricsStatus.notFound,
          remoteId: const Value(null),
          syncedText: const Value(null),
          plainText: const Value(null),
          instrumental: const Value(false),
          remoteDurationMs: const Value(null),
          romanizedText: const Value(null),
          romanizedLanguage: const Value(null),
          rubyJson: const Value(null),
          fetchedAt: now,
        ),
      );

  /// The rows of [cacheKey] that are still good at [now]: every result, and a
  /// "not found" younger than [notFoundTtl].
  Future<List<OnlineLyricsRow>> readFresh(
    String cacheKey, {
    required int now,
  }) => _freshSelect(cacheKey, now).get();

  /// Every row of [cacheKey], old "not found" ones too.
  Future<List<OnlineLyricsRow>> readAll(String cacheKey) =>
      _rowsOf(cacheKey).get();

  SimpleSelectStatement<$OnlineLyricsTable, OnlineLyricsRow> _rowsOf(
    String cacheKey,
  ) => _db.select(_db.onlineLyrics)
    ..where((t) => t.cacheKey.equals(cacheKey))
    ..orderBy([(t) => OrderingTerm.asc(t.providerId)]);

  /// Every row of [cacheKey], re-emitted on change; the resolver applies the
  /// TTL itself so an expiry needs no write.
  Stream<List<OnlineLyricsRow>> watch(String cacheKey) =>
      _rowsOf(cacheKey).watch();

  /// Like [watch], but built on the table-update signal instead of a drift
  /// query stream: a screen whose key changes with a tag edit swaps streams
  /// without leaving a drift stream closing behind it. Emits the rows of
  /// [cacheKey] once on listen and again after every write to the table.
  Stream<List<OnlineLyricsRow>> watchByKey(String cacheKey) {
    final controller = StreamController<List<OnlineLyricsRow>>();
    StreamSubscription<Set<TableUpdate>>? updates;
    var round = 0;
    Future<void> refresh() async {
      final mine = ++round;
      try {
        final rows = await readAll(cacheKey);
        // A newer read supersedes this one; a closed stream takes nothing.
        if (mine == round && !controller.isClosed) controller.add(rows);
      } on Object catch (e, st) {
        if (!controller.isClosed) controller.addError(e, st);
      }
    }

    controller.onListen = () {
      updates = _db
          .tableUpdates(TableUpdateQuery.onTable(_db.onlineLyrics))
          .listen((_) => unawaited(refresh()));
      unawaited(refresh());
    };
    controller.onCancel = () async {
      await updates?.cancel();
      await controller.close();
    };
    return controller.stream;
  }

  /// Drops one source's answer for [cacheKey] (a rejected result).
  Future<void> deleteRow(String cacheKey, String providerId) =>
      (_db.delete(_db.onlineLyrics)..where(
            (t) =>
                t.cacheKey.equals(cacheKey) & t.providerId.equals(providerId),
          ))
          .go();

  /// The plugins that already had no word times for [cacheKey], however long
  /// ago ([readFresh] drops old "not found" rows; these marks do not expire).
  Future<Set<String>> wordMarks(String cacheKey) async {
    final rows =
        await (_db.select(_db.onlineLyrics)..where(
              (t) =>
                  t.cacheKey.equals(cacheKey) &
                  t.providerId.like('$wordTimesMarkPrefix%'),
            ))
            .get();
    return {
      for (final r in rows) r.providerId.substring(wordTimesMarkPrefix.length),
    };
  }

  /// Records that [installId] has no word times for [cacheKey].
  Future<void> markWordsAsked(
    String cacheKey,
    String installId, {
    required int now,
  }) => putNotFound(cacheKey, '$wordTimesMarkPrefix$installId', now: now);

  /// "Xoá lời đã lưu": drops everything cached for [providerId], its word
  /// marks too; returns how many rows went.
  Future<int> deleteByProvider(String providerId) =>
      (_db.delete(_db.onlineLyrics)..where(
            (t) => t.providerId.isIn([
              providerId,
              '$wordTimesMarkPrefix$providerId',
            ]),
          ))
          .go();

  /// Rows holding a result and their text + reading size in UTF-8 bytes, per
  /// plugin. "Not found" rows are not counted: they hold no lyrics.
  Future<Map<String, CacheStats>> statsByProvider() async {
    final rows = await _db
        .customSelect(
          'SELECT provider_id, COUNT(*) AS n, '
          'SUM(COALESCE(LENGTH(CAST(synced_text AS BLOB)), 0) '
          '+ COALESCE(LENGTH(CAST(plain_text AS BLOB)), 0) '
          '+ COALESCE(LENGTH(CAST(romanized_text AS BLOB)), 0) '
          '+ COALESCE(LENGTH(CAST(romanized_language AS BLOB)), 0) '
          '+ COALESCE(LENGTH(CAST(ruby_json AS BLOB)), 0)) AS bytes '
          "FROM online_lyrics WHERE status = 'found' GROUP BY provider_id",
          readsFrom: {_db.onlineLyrics},
        )
        .get();
    return {
      for (final r in rows)
        r.read<String>('provider_id'): (
          rows: r.read<int>('n'),
          bytes: r.read<int>('bytes'),
        ),
    };
  }

  /// How each source answered in the [historyRows] rows first written last.
  /// `synced_text` is only written for text that parses as synced. Read it
  /// once, not on every change.
  Future<Map<String, SourceHistory>> historyByProvider() async {
    final rows = await _db
        .customSelect(
          'SELECT provider_id, COUNT(*) AS answered, '
          'COUNT(synced_text) AS synced, '
          'COUNT(CASE WHEN synced_text IS NOT NULL THEN remote_duration_ms END) '
          'AS timed FROM (SELECT provider_id, synced_text, remote_duration_ms '
          'FROM online_lyrics ORDER BY rowid DESC LIMIT $historyRows) '
          'GROUP BY provider_id',
          readsFrom: {_db.onlineLyrics},
        )
        .get();
    return {
      for (final r in rows)
        r.read<String>('provider_id'): (
          answered: r.read<int>('answered'),
          synced: r.read<int>('synced'),
          timed: r.read<int>('timed'),
        ),
    };
  }

  SimpleSelectStatement<$OnlineLyricsTable, OnlineLyricsRow> _freshSelect(
    String cacheKey,
    int now,
  ) {
    final oldest = now - notFoundTtl.inMilliseconds;
    return _db.select(_db.onlineLyrics)
      ..where(
        (t) =>
            t.cacheKey.equals(cacheKey) &
            (t.status.equals(OnlineLyricsStatus.found) |
                t.fetchedAt.isBiggerThanValue(oldest)),
      )
      ..orderBy([(t) => OrderingTerm.asc(t.providerId)]);
  }
}
