import 'package:drift/drift.dart'
    show DatabaseConnectionUser, TableUpdate, Variable;
import 'package:logging/logging.dart';

import '../../../database/tables/library_track_edits_tables.dart'
    show TrackEditSourceKind;
import '../../../foundation/result.dart';
import '../../domain/scan/tag_read.dart';
import '../../domain/tags/track_edits.dart';

final _log = Logger('library.edits');

const _sqlChunk = 500;

/// Decoded state of one `track_edits` row.
sealed class StoredTrackEdit {
  const StoredTrackEdit({required this.trackUid});
  final String trackUid;
}

/// A valid `track_edits` row whose version and JSON blobs are usable.
final class UsableTrackEdit extends StoredTrackEdit {
  const UsableTrackEdit({
    required super.trackUid,
    required this.edits,
    required this.source,
    required this.sourceKind,
    required this.version,
    required this.updatedAt,
  });

  final TrackEdits edits;

  bool get editsDescription => edits.contains(TrackEditField.description);

  bool get touchesDetails =>
      edits.contains(TrackEditField.comment) ||
      editsDescription ||
      edits.contains(TrackEditField.releaseDate);

  final TrackSource? source;
  final String sourceKind;
  final int version;
  final int updatedAt;
}

/// A `track_edits` row with corrupt JSON or an unsupported codec version.
///
/// Callers must leave the database row untouched and build the track as if it
/// had no edits.
final class UnusableTrackEdit extends StoredTrackEdit {
  const UnusableTrackEdit({required super.trackUid, required this.reason});
  final String reason;
}

/// Decodes raw columns of one `track_edits` row, logging a warning if corrupt
/// or from an unknown codec version.
StoredTrackEdit decodeTrackEditRow({
  required String trackUid,
  required String editsJson,
  required String? sourceJson,
  required String sourceKind,
  required int version,
  required int updatedAt,
}) {
  if (version != trackEditsCodecVersion) {
    final reason = 'unsupported row version $version';
    _log.warning('track_edits $trackUid unusable: $reason');
    return UnusableTrackEdit(trackUid: trackUid, reason: reason);
  }
  final editsDecoded = decodeTrackEdits(editsJson);
  if (editsDecoded is! TrackEditsDecoded) {
    final reason = (editsDecoded as TrackEditsUnusable).reason;
    _log.warning('track_edits $trackUid edits unusable: $reason');
    return UnusableTrackEdit(trackUid: trackUid, reason: reason);
  }
  TrackSource? source;
  if (sourceJson != null) {
    final sourceDecoded = decodeTrackSource(sourceJson);
    if (sourceDecoded is! TrackSourceDecoded) {
      final reason = (sourceDecoded as TrackSourceUnusable).reason;
      _log.warning('track_edits $trackUid source unusable: $reason');
      return UnusableTrackEdit(trackUid: trackUid, reason: reason);
    }
    source = sourceDecoded.source;
  }
  return UsableTrackEdit(
    trackUid: trackUid,
    edits: editsDecoded.edits,
    source: source,
    sourceKind: sourceKind,
    version: version,
    updatedAt: updatedAt,
  );
}

/// Reads `track_edits` rows for [trackUids] inside the caller's connection or
/// transaction, chunked safely below SQLite's variable limit.
Future<Map<String, StoredTrackEdit>> readTrackEditsByUids(
  DatabaseConnectionUser db,
  Iterable<String> trackUids,
) async {
  final unique = trackUids.toSet().toList(growable: false);
  if (unique.isEmpty) return const {};
  final out = <String, StoredTrackEdit>{};
  for (var from = 0; from < unique.length; from += _sqlChunk) {
    final end = from + _sqlChunk > unique.length
        ? unique.length
        : from + _sqlChunk;
    final part = unique.sublist(from, end);
    final rows = await db
        .customSelect(
          'SELECT track_uid, edits, source, source_kind, version, updated_at '
          'FROM track_edits '
          'WHERE track_uid IN (${List.filled(part.length, '?').join(', ')})',
          variables: [for (final uid in part) Variable.withString(uid)],
        )
        .get();
    for (final r in rows) {
      final uid = r.read<String>('track_uid');
      out[uid] = decodeTrackEditRow(
        trackUid: uid,
        editsJson: r.read<String>('edits'),
        sourceJson: r.readNullable<String>('source'),
        sourceKind: r.read<String>('source_kind'),
        version: r.read<int>('version'),
        updatedAt: r.read<int>('updated_at'),
      );
    }
  }
  return out;
}

/// Looks up authoritative `tracks.uid` values for existing rows of [sourceId]
/// matching [locators]. Locators with no existing row in `tracks` are omitted.
Future<Map<String, String>> readLiveTrackUidsByLocators(
  DatabaseConnectionUser db,
  int sourceId,
  Iterable<String> locators,
) async {
  final unique = locators.toSet().toList(growable: false);
  if (unique.isEmpty) return const {};
  final out = <String, String>{};
  for (var from = 0; from < unique.length; from += _sqlChunk) {
    final end = from + _sqlChunk > unique.length
        ? unique.length
        : from + _sqlChunk;
    final part = unique.sublist(from, end);
    final rows = await db
        .customSelect(
          'SELECT locator, uid FROM tracks '
          'WHERE source_id = ? '
          'AND locator IN (${List.filled(part.length, '?').join(', ')})',
          variables: [
            Variable.withInt(sourceId),
            for (final locator in part) Variable.withString(locator),
          ],
        )
        .get();
    for (final r in rows) {
      out[r.read<String>('locator')] = r.read<String>('uid');
    }
  }
  return out;
}

/// Updates only `source` and `updated_at` of an existing `track_edits` row
/// inside the caller's transaction, never rewriting `edits`.
///
/// Clear an oversized source so a later rename cannot replay stale tags.
Future<void> updateTrackEditSource(
  DatabaseConnectionUser db, {
  required String trackUid,
  required TrackSource source,
  required int now,
}) async {
  String? json;
  switch (encodeTrackSource(source)) {
    case Err(:final error):
      _log.warning('track_edits $trackUid clearing oversized source: $error');
    case Ok(:final value):
      json = value;
  }
  final changed = await db.customUpdate(
    'UPDATE track_edits SET source = ?, updated_at = ? WHERE track_uid = ?',
    variables: [
      Variable<String>(json),
      Variable.withInt(now),
      Variable.withString(trackUid),
    ],
  );
  if (changed > 0) db.notifyUpdates({const TableUpdate('track_edits')});
}

/// The encoded values of one `track_edits` row, ready for [writeTrackEdits].
typedef EncodedTrackEdit = ({
  String trackUid,
  String edits,
  String? source,
  String sourceKind,
  int updatedAt,
});

/// Checks and encodes one `track_edits` row; an error writes nothing.
Result<EncodedTrackEdit, TrackEditsEncodeError> encodeTrackEdit({
  required String trackUid,
  required TrackEdits edits,
  TrackSource? source,
  required String sourceKind,
  required int now,
  TagFields? sourceForCap,
  String? existingExtraTags,
}) {
  if (!TrackEditSourceKind.values.contains(sourceKind)) {
    throw ArgumentError.value(sourceKind, 'sourceKind', 'unknown source kind');
  }
  final encodedEdits = encodeTrackEdits(
    edits,
    source: sourceForCap ?? source?.toTagFields(),
    existingExtraTags: existingExtraTags,
  );
  if (encodedEdits case Err(:final error)) {
    return Err(error);
  }
  String? encodedSource;
  if (source != null) {
    final sourceRes = encodeTrackSource(source);
    if (sourceRes case Err(:final error)) {
      return Err(error);
    }
    encodedSource = (sourceRes as Ok<String, TrackEditsEncodeError>).value;
  }
  return Ok((
    trackUid: trackUid,
    edits: (encodedEdits as Ok<String, TrackEditsEncodeError>).value,
    source: encodedSource,
    sourceKind: sourceKind,
    updatedAt: now,
  ));
}

/// Inserts or updates [rows] in one call to the database, inside the caller's
/// transaction.
Future<void> writeTrackEdits(
  DatabaseConnectionUser db,
  List<EncodedTrackEdit> rows,
) => db.batch((batch) {
  for (final row in rows) {
    batch.customStatement(
      'INSERT INTO track_edits '
      '(track_uid, edits, source, source_kind, version, updated_at) '
      'VALUES (?, ?, ?, ?, ?, ?) '
      'ON CONFLICT (track_uid) DO UPDATE SET '
      'edits = excluded.edits, '
      'source = excluded.source, '
      'source_kind = excluded.source_kind, '
      'version = excluded.version, '
      'updated_at = excluded.updated_at',
      [
        row.trackUid,
        row.edits,
        row.source,
        row.sourceKind,
        trackEditsCodecVersion,
        row.updatedAt,
      ],
      const [TableUpdate('track_edits')],
    );
  }
});

/// Inserts or updates a `track_edits` row inside the caller's transaction.
Future<Result<void, TrackEditsEncodeError>> upsertTrackEdit(
  DatabaseConnectionUser db, {
  required String trackUid,
  required TrackEdits edits,
  TrackSource? source,
  required String sourceKind,
  required int now,
  TagFields? sourceForCap,
  String? existingExtraTags,
}) async {
  final row = encodeTrackEdit(
    trackUid: trackUid,
    edits: edits,
    source: source,
    sourceKind: sourceKind,
    now: now,
    sourceForCap: sourceForCap,
    existingExtraTags: existingExtraTags,
  );
  switch (row) {
    case Err(:final error):
      return Err(error);
    case Ok(:final value):
      await writeTrackEdits(db, [value]);
      return const Ok(null);
  }
}

/// Deletes a `track_edits` row by [trackUid], notifying listeners if removed.
Future<bool> deleteTrackEdit(DatabaseConnectionUser db, String trackUid) async {
  final deleted = await db.customUpdate(
    'DELETE FROM track_edits WHERE track_uid = ?',
    variables: [Variable.withString(trackUid)],
  );
  if (deleted > 0) {
    db.notifyUpdates({const TableUpdate('track_edits')});
  }
  return deleted > 0;
}

/// Merges [storedEdit] with [read] inside an active write transaction.
///
/// - When [storedEdit] is missing or unusable (corrupt JSON / unknown version),
///   leaves `track_edits` untouched and returns `(overrideFields: null, applied: false)`.
/// - When [read] is authoritative (`error == null && fields != null`), updates
///   `track_edits.source` ONLY when the typed [TrackSource] differs, then
///   applies `storedEdit.edits` onto `read.fields`.
/// - When [read] is a placeholder listing (`fields == null`) or an error,
///   never touches `track_edits.source`, and applies `storedEdit.edits` over
///   `storedEdit.source` (or empty fields) so user edits survive.
Future<({TagFields? overrideFields, bool applied})> mergeTrackEditInTx(
  DatabaseConnectionUser db, {
  required StoredTrackEdit? storedEdit,
  required TagRead read,
  required int now,
}) async {
  if (storedEdit is! UsableTrackEdit) {
    return (overrideFields: null, applied: false);
  }
  final isAuthoritative = read.error == null && read.fields != null;
  if (isAuthoritative) {
    final rawFields = read.fields!;
    final incomingSource = TrackSource.fromTagFields(rawFields);
    if (storedEdit.source != incomingSource) {
      await updateTrackEditSource(
        db,
        trackUid: storedEdit.trackUid,
        source: incomingSource,
        now: now,
      );
    }
    return (
      overrideFields: applyTrackEdits(rawFields, storedEdit.edits),
      applied: true,
    );
  }
  final baseFields = storedEdit.source?.toTagFields() ?? const TagFields();
  return (
    overrideFields: applyTrackEdits(baseFields, storedEdit.edits),
    applied: true,
  );
}
